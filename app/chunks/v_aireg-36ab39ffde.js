void 'v';   // not strict, as inside the page
'use strict';
/* ===== 0377 the register of AI systems (loaded on first use, build.py LAZY_VIEWS; rules in airegpure.js). One address with four parts:
   'tab'   #/grc?t=ai        the register, and one system (&id=): facts, decision, the four stages, the layers' questions, its risks, its review
   'dash'  the dashboard     the systems that need attention
   'mine'  #/mygrc           the systems I answer for, the tools I reported, «أستخدم أداة ذكاء اصطناعي»
   Waad certifies nothing. Sources: the two news items of the Saudi Press Agency below. */
const AI_SRC = [['https://www.spa.gov.sa/N2762813', 'دراسة سدايا: الطبقات التقنية لأنظمة الذكاء الاصطناعي'], ['https://www.spa.gov.sa/N2633725', 'الإطار الوطني لإدارة مخاطر الذكاء الاصطناعي']];
const AI_ST = { study: ['قيد الدراسة', 'wait'], trial: ['تجربة', 'wait'], use: ['قيد الاستخدام', 'ok'], stopped: ['متوقف', ''] };
const AI_DO = { hiring: 'التوظيف', pay: 'الأجور', discipline: 'الجزاءات', appraisal: 'تقييم الأداء', termination: 'إنهاء الخدمة', customers: 'العملاء', other: 'أخرى' };
const AI_AN = { yes: ['نعم', 'ok'], partly: ['جزئيا', 'wait'], no: ['لا', 'bad'], na: ['لا ينطبق', ''] };
const AI_LR = { yes: ['مستوفاة', 'ok'], partly: ['مستوفاة جزئيا', 'wait'], no: ['فيها نقص', 'bad'], na: ['لا ينطبق', ''], open: ['لم تكتمل الإجابة', ''] };
const AI_FL = { owner: 'بلا مسؤول عنه', decision: 'يعمل بلا اعتماد', peer: 'يحتاج مراجعة شخص آخر', human: 'يقرر في شؤون الأشخاص دون مراجعة إنسان', ropa: 'بيانات شخصية بلا سجل معالجة', review: 'حان موعد مراجعته' };
const AI_MS = { purpose: 'الغرض', owner: 'المسؤول عن النظام', decides: 'هل يقرر في شؤون الأشخاص؟', human: 'هل يراجع إنسان القرار قبل نفاذه؟', personal: 'هل يعالج بيانات شخصية؟', leaves: 'هل تخرج بيانات المنشأة من المملكة؟' };
const AI_SG = ['السياق والنطاق', 'تحديد المخاطر وتقييمها', 'معالجة المخاطر', 'المتابعة والمراجعة المستمرة'];   // a flow, never numbered: the article gives them in one sentence
const AI_HK = { created: 'سُجّل النظام', reported: 'أبلغ عنه موظف', approved: 'اعتُمد', rejected: 'رُفض', cancelled: 'أُلغي الاعتماد لتغيّر ما بُني عليه', owner: 'تغيّر المسؤول', review: 'مراجعة' };
const aiW = () => has('owner', 'admin') || grcIs('risk') || grcIs('compliance');
const aiNt = v => `<span data-nt>${esc(v == null ? '' : v)}</span>`;
const aiYn = v => v == null ? `<span class="muted">${esc(tr('لم يُجب'))}</span>` : esc(tr(v ? 'نعم' : 'لا'));
const aiFl = (s, t) => AIREG.flags(s, t).map(k => bdg(AI_FL[k], 'bad')).join(' ');
const aiGet = (t, o) => db.get(t, Object.assign({ company_id: 'eq.' + S.cid }, o));
const AI_SAY = ['هذا السجل للاسترشاد ولا يعني اعتمادا أو شهادة التزام من وعد.', 'الإطار الوطني لإدارة مخاطر الذكاء الاصطناعي مرجع إرشادي للجهات الحكومية والخاصة، ودراسة الطبقات التقنية مرجع تقني يساعد الجهات.'], aiSay = () => AI_SAY.map(t => esc(tr(t))).join(' ');
// every way out of the screen carries the note: a line above, and the last line of each table (a spreadsheet takes the tables only)
function aiOut(n) {
  n.insertAdjacentHTML('afterbegin', `<p class="small">${aiSay()}</p>`);
  $$('table', n).forEach(t => { const c = ((t.tHead && t.tHead.rows[0]) || t.rows[0] || { cells: [1] }).cells.length; if (!t.tFoot) t.insertAdjacentHTML('beforeend', `<tfoot><tr><td colspan="${c}" class="small">${aiSay()}</td></tr></tfoot>`); });
  return n;
}
const aiOwner = s => aiNt(uName(s.owner_user) || (s.gone ? tr('لم يعد في المنشأة') : '—'));
const aiBy = v => v ? aiNt(v) : esc(tr('من خارج فروعك'));
const aiNote = () => `<div class="note small" style="margin-bottom:12px">${aiSay()} ${AI_SRC.map(([h, t]) => `<a href="${h}" target="_blank" rel="noopener noreferrer">${esc(tr(t))}</a>`).join(' · ')}</div>`;
const aiWho = s => s.in_house ? esc(tr('طُوّر داخليا')) : aiNt((s.sup || {}).name || s.supplier_name || '—');

async function aiLoad() {
  const [ls, an, lk, rk, look, dep, us, lg] = await Promise.all([aiGet('ai_systems', { order: 'created_at.desc' }), aiGet('ai_answers', {}), aiGet('ai_system_risks', {}), aiGet('risks', { order: 'title' }),
    db.rpc('ai_lookups', { p_company: S.cid }), aiGet('departments', { select: 'id,name', order: 'name' }).catch(() => []), memberNames(), db.rpc('ai_log', { p_company: S.cid })]);
  GRC_US = lg.people ? us.filter(u => lg.people.includes(u.user_id)) : us;   // somebody limited to branches meets no names of the others
  ls.forEach(s => { s.gone = lg.gone.includes(s.id); s.last = lg.log.find(h => h.sys === s.id); s.ans = an.filter(a => a.system_id === s.id); s.risks = lk.filter(l => l.system_id === s.id).map(l => rk.find(r => r.id === l.risk_id)).filter(Boolean);
    s.sup = look.suppliers.find(p => p.id === s.party_id); s.dep = dep.find(d => d.id === s.department_id); s.its = look.systems.find(y => y.id === s.it_system_id); });
  return { ls, rk, look, dep };
}
const aiLayers = s => AIREG.LAYERS.map(([k]) => AIREG.layer(k, s.ans));
// the whole register on paper and in Excel: one line a system
function aiSheet(ls) {
  const n = document.createElement('div'), t = today();
  n.innerHTML = `<p class="small">${esc(tr('بتاريخ'))} <span class="num">${esc(t)}</span></p>` + tbl([{ t: 'الرقم', h: s => `<span class="num">${esc(s.no || '')}</span>` }, { t: 'النظام', h: s => aiNt(s.name) }, { t: 'الغرض', h: s => aiNt(s.purpose) }, { t: 'المورد', h: aiWho }, { t: 'القسم', h: s => aiNt((s.dep || {}).name || '—') },
    { t: 'المسؤول عن النظام', h: aiOwner }, { t: 'الحالة', h: s => esc(tr(AI_ST[s.status][0])) }, { t: 'المستخدمون', h: s => aiNt([s.used_by, s.users_count].filter(x => x != null && x !== '').join(' · ') || '—') },
    { t: 'يقرر في شؤون الأشخاص', h: s => aiYn(s.decides_people) + (s.decides_on.length ? ': ' + s.decides_on.map(k => lab(AI_DO, k)).join('، ') : '') }, { t: 'مراجعة إنسان', h: s => s.decides_people ? aiYn(s.human_review) : '—' },
    { t: 'بيانات شخصية', h: s => aiYn(s.personal_data) }, { t: 'مكان حفظ البيانات', h: s => aiNt(s.data_where || '—') }, { t: 'تخرج من المملكة', h: s => aiYn(s.leaves_ksa) }, { t: 'خطة الخروج', h: s => aiNt(s.exit_plan || '—') },
    { t: 'قرار الاعتماد', h: s => s.decision === 'approved' ? `${esc(tr(s.decided_for === 'trial' ? 'للتجربة' : 'للاستخدام'))} · ${aiBy((s.last || {}).by)} <span class="num">${fdate(s.decided_at)}</span>` : esc(tr(s.refused_on ? 'مرفوض' : 'لم يُعتمد')) }, { t: 'المراجعة القادمة', h: s => fdate(s.review_on) },
    { t: 'المخاطر', r: 1, h: s => String(s.risks.length) }, { t: 'يحتاج متابعة', h: s => AIREG.flags(s, t).map(k => esc(tr(AI_FL[k]))).join('، ') || '—' }], ls, { page: false, search: false, empty: 'لا توجد أنظمة مسجلة' });
  return aiOut(n);
}
const aiWatch = (ls, t) => { const w = ls.filter(s => AIREG.flags(s, t).length);
  return tbl([{ t: 'النظام', h: s => `<a href="#/grc?t=ai&id=${s.id}">${aiNt(s.name)}</a>` }, { t: 'السبب', h: s => aiFl(s, t) }], w, { search: false, empty: 'لا يوجد ما يحتاج متابعة' }); };

/* ---- the form ---- */
const aiTri = (n, t, v) => field(t, `<select name="${n}">${[['', '—'], ['yes', tr('نعم')], ['no', tr('لا')]].map(([k, x]) => opt(k, x, v == null ? '' : v ? 'yes' : 'no')).join('')}</select>`);
const aiArea = (n, t, v, mx = 2000) => field(t, `<textarea name="${n}" rows="2" maxlength="${mx}">${esc(v || '')}</textarea>`, 'wide');
async function aiForm(s, x) {
  const v = s || { decides_on: [], review_months: 12, status: 'study' }, ropa = await aiGet('pdpl_ropa', { select: 'id,activity', order: 'activity' });
  const pick = (n, t, rows, k, sel) => field(t, `<select name="${n}">${none(sel || '')}${rows.map(r => `<option value="${r.id}" data-nt ${r.id === sel ? 'selected' : ''}>${esc(r[k])}</option>`).join('')}</select>`);
  const tri = k => k === 'yes' ? true : k === 'no' ? false : null, ST = Object.entries(AI_ST).filter(([k]) => k !== 'use' || v.status === 'use' || (v.decision === 'approved' && v.decided_for === 'use' && v.status !== 'stopped'));
  const d = dlg(tr(s ? 'تعديل النظام' : 'نظام ذكاء اصطناعي'), `<div class="fg">${field('اسم النظام', inp('name', v.name, 'required minlength="2" maxlength="200"'), 'wide')}${aiArea('purpose', 'الغرض منه', v.purpose)}
      <label class="row wide" style="gap:8px"><input type="checkbox" name="in_house" style="width:auto" ${v.in_house ? 'checked' : ''}> ${esc(tr('طُوّر داخل المنشأة'))}</label>
      <div class="wide" data-sup><div class="fg">${pick('party_id', 'المورد', x.look.suppliers, 'name', v.party_id)}${field('أو اسم المورد إن لم يكن مسجلا', inp('supplier_name', v.supplier_name, 'maxlength="200"'))}</div></div>
      ${pick('department_id', 'القسم', x.dep, 'name', v.department_id)}${pick('owner_user', 'المسؤول عن النظام', GRC_US.map(u => ({ id: u.user_id, name: u.name })), 'name', v.owner_user)}
      ${pick('it_system_id', 'النظام في سجل التقنية', x.look.systems, 'name', v.it_system_id)}${field('الحالة', `<select name="status">${ST.map(([k, t]) => opt(k, tr(t[0]), v.status)).join('')}</select>`)}
      ${field('من يستخدمه', inp('used_by', v.used_by, 'maxlength="500"'))}${field('عدد المستخدمين', inp('users_count', v.users_count, 'type="number" min="0" max="1000000"'))}
      ${aiTri('decides_people', AI_MS.decides, v.decides_people)}<div data-dec>${aiTri('human_review', AI_MS.human, v.human_review)}</div>
      <div class="wide" data-dec><b class="small">${esc(tr('في ماذا يقرر؟'))}</b><div class="row" style="gap:10px;flex-wrap:wrap">${Object.entries(AI_DO).map(([k, t]) => `<label class="small"><input type="checkbox" name="on_${k}" style="width:auto" ${v.decides_on.includes(k) ? 'checked' : ''}> ${esc(tr(t))}</label>`).join('')}</div></div>
      ${aiTri('personal_data', AI_MS.personal, v.personal_data)}<div data-per>${pick('ropa_id', 'نشاط المعالجة المسجل', ropa, 'activity', v.ropa_id)}</div>
      ${field('أين تُحفظ البيانات؟', inp('data_where', v.data_where, 'maxlength="300"'))}${aiTri('leaves_ksa', AI_MS.leaves, v.leaves_ksa)}
      ${aiArea('exit_plan', 'خطة الخروج: ما البديل إذا توقف المورد؟', v.exit_plan)}${aiArea('risk_notes', 'أنواع المخاطر التي تراها المنشأة (نص حر)', v.risk_notes)}
      ${field('المراجعة كل (شهر)', inp('review_months', v.review_months, 'type="number" min="1" max="36" required'))}${field('المراجعة القادمة', inp('review_on', v.review_on, `type="date" max="${addDays(today(), 1095)}"`))}</div>
      ${v.decision === 'approved' ? `<div class="note small">${esc(tr('أي تغيير في الاسم، ولو تصحيحا إملائيا، أو في الغرض أو المورد أو إجابات القرار والبيانات يلغي الاعتماد ويحتاج قرارا جديدا.'))}</div>` : ''}`, async f => {
    const row = { name: f.name.trim(), in_house: !!f.in_house, status: f.status, users_count: f.users_count === '' ? null : +f.users_count, review_months: +f.review_months, decides_people: tri(f.decides_people), human_review: tri(f.human_review), personal_data: tri(f.personal_data), leaves_ksa: tri(f.leaves_ksa), decides_on: Object.keys(AI_DO).filter(k => f['on_' + k]) };
    for (const k of ['purpose', 'party_id', 'supplier_name', 'department_id', 'owner_user', 'it_system_id', 'used_by', 'ropa_id', 'data_where', 'exit_plan', 'risk_notes', 'review_on']) row[k] = blank((f[k] || '').trim());
    if (row.party_id) row.supplier_name = null;
    if (row.in_house) row.party_id = row.supplier_name = null; if (!row.decides_people) { row.decides_on = []; row.human_review = null; }
    if (s && s.decision === 'approved' && AIREG.keyChange(s, row).length && !confirm(tr('هذا التغيير يلغي اعتماد النظام ويحتاج قرارا جديدا. حفظ؟'))) throw new Error(tr('لم يُحفظ شيء'));
    if (s) await db.upd('ai_systems', { id: 'eq.' + s.id }, row); else await db.ins('ai_systems', Object.assign(row, { company_id: S.cid }));
    toast(tr('تم الحفظ')); }, { wide: true });
  const F = $('#mform', d), show = () => { $('[data-sup]', d).hidden = F.in_house.checked; $$('[data-dec]', d).forEach(e => { e.hidden = F.decides_people.value !== 'yes'; }); $('[data-per]', d).hidden = F.personal_data.value !== 'yes'; };
  F.addEventListener('change', show); show();
}

/* ---- one system ---- */
async function aiOne(box, s, x) {
  const w = aiW(), t = today(), me = S.session.user.id, [vr, pols, cds, ctl, ropa, lg] = await Promise.all([s.party_id ? aiGet('vendor_risk', { party_id: 'eq.' + s.party_id }) : [], aiGet('policies', { select: 'id,title', order: 'title' }).catch(() => []),
    aiGet('company_documents', { select: '*' }).catch(() => []), aiGet('grc_controls', { select: 'id,title', order: 'title' }).catch(() => []), s.ropa_id ? aiGet('pdpl_ropa', { id: 'eq.' + s.ropa_id, select: 'id,activity' }) : [], db.rpc('ai_log', { p_company: S.cid, p_id: s.id })]);
  const H = lg.log, last = H.find(h => ['approved', 'rejected'].includes(h.kind)) || {}, may = ['yes', 'alone'].includes(lg.may), selfRev = s.peer_due && s.owner_user === me && !has('owner'), forUse = s.decision === 'approved' && s.decided_for === 'use';
  const DOC = { policy: ['السياسات', pols.map(p => [p.id, p.title])], company_doc: ['مستندات المنشأة', cds.map(c => [c.id, coDocName(c) || c.doc_no || c.id.slice(0, 8)])], control: ['الضوابط', ctl.map(c => [c.id, c.title])] };
  const docN = a => a.doc_id ? ((DOC[a.doc_kind][1].find(d => d[0] === a.doc_id) || [])[1] || tr('مستند محفوظ')) : '', st = AIREG.stages(s, s.risks, t), ms = AIREG.missing(s), lr = aiLayers(s), fl = aiFl(s, t);
  const kv = (k, h) => `<div><div class="small muted">${esc(tr(k))}</div><div>${h}</div></div>`;
  box.innerHTML = `<div class="row" style="justify-content:space-between;gap:8px;margin-bottom:10px"><a class="btn sm" href="#/grc?t=ai">${esc(tr('رجوع إلى السجل'))}</a><div class="row" style="gap:6px">${grcBtn('aix', 'تصدير وطباعة')}${w ? grcBtn('aie', 'تعديل') : ''}</div></div>
    ${aiNote()}<div id="aip">
    ${grcCard('aif', '', '', `<h2 style="margin-top:0"><span class="num muted">${esc(s.no || '')}</span> ${aiNt(s.name)}</h2><p>${bdg(...AI_ST[s.status])} ${fl}</p>${s.purpose ? `<p style="white-space:pre-wrap" data-nt>${esc(s.purpose)}</p>` : ''}
      <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,190px),1fr));gap:12px">${kv('المورد', aiWho(s) + (vr[0] ? ` ${bdg(V_ST[vr[0].status], vr[0].status === 'approved' ? 'ok' : 'wait')} <a class="small" href="#/grc?t=vendors">${esc(tr('تقييم المورد'))}</a>` : s.party_id ? ` <a class="small" href="#/grc?t=vendors">${esc(tr('لم يُقيّم المورد'))}</a>` : ''))}
        ${kv('القسم', aiNt((s.dep || {}).name || '—'))}${kv('المسؤول عن النظام', aiOwner(s))}${kv('النظام في سجل التقنية', aiNt((s.its || {}).name || '—'))}${kv('من يستخدمه', aiNt([s.used_by, s.users_count].filter(z => z != null && z !== '').join(' · ') || '—'))}
        ${kv(AI_MS.decides, aiYn(s.decides_people) + (s.decides_on.length ? ': ' + s.decides_on.map(k => lab(AI_DO, k)).join('، ') : ''))}${s.decides_people ? kv(AI_MS.human, aiYn(s.human_review)) : ''}
        ${kv(AI_MS.personal, aiYn(s.personal_data) + (ropa[0] ? ` · <a href="#/grc?t=pdpl">${aiNt(ropa[0].activity)}</a>` : ''))}${kv('أين تُحفظ البيانات؟', aiNt(s.data_where || '—'))}${kv(AI_MS.leaves, aiYn(s.leaves_ksa))}${kv('خطة الخروج', aiNt(s.exit_plan || '—'))}
        ${s.reported_by ? kv('أبلغ عنه', aiBy((H.find(h => h.kind === 'reported') || {}).by)) : ''}</div>`)}
    ${grcCard('aid', 'الاعتماد قبل الاستخدام', may && s.status !== 'stopped' && !forUse ? `<div class="row" style="gap:6px;flex-wrap:wrap">${grcBtn('aiok', 'اعتماد للاستخدام', 1)}${s.decision !== 'approved' && s.status !== 'use' && AIREG.sensitive(s) ? grcBtn('aiot', 'اعتماد للتجربة') : ''}${grcBtn('aino', 'رفض')}</div>` : '',
      s.decision ? `<p>${bdg(s.decision === 'approved' ? 'معتمد' : 'مرفوض', s.decision === 'approved' ? 'ok' : 'bad')} ${s.decision === 'approved' ? esc(tr(s.decided_for === 'trial' ? 'للتجربة' : 'للاستخدام')) + ' · ' : ''}${aiBy(last.by)} <span class="small muted num">${fdate(s.decided_at)}</span></p>${s.decision_note ? `<p class="small" data-nt>${esc(s.decision_note)}</p>` : ''}`
        : `<p>${bdg('بانتظار القرار', 'wait')}${s.cancelled_at && s.status !== 'stopped' ? ` <span class="small">${esc(tr('أُلغي الاعتماد السابق لتغيّر ما بُني عليه'))} <span class="num">${fdate(s.cancelled_at)}</span></span>` : ''}</p>${s.refused_on ? `<p class="small">${bdg('رُفض من قبل', 'bad')} <span class="num">${fdate(s.refused_on)}</span> <span data-nt>${esc(s.refused_note || '')}</span></p>` : ''}${ms.length ? `<p class="small">${esc(tr('ينقصه قبل الاعتماد:'))} ${ms.map(k => esc(tr(AI_MS[k]))).join('، ')}</p>` : ''}${s.status === 'stopped' || forUse ? '' : lg.may === 'alone' ? `<div class="note small">${esc(tr('لا يوجد شخص آخر يستطيع القرار، فلك أن تقرر بصفتك مالك المنشأة ويُسجّل ذلك. والأفضل أن تضيف شخصا إلى فريق المخاطر.'))} <a href="#/grc?t=team">${esc(tr('الفرق والإعدادات'))}</a></div>` : lg.may === 'none' ? `<div class="note small">${esc(tr('كل من يستطيع القرار مرتبط بهذا النظام. أضف شخصا آخر إلى فريق المخاطر، أو يقرر مالك المنشأة ويُسجّل ذلك.'))}${has('owner', 'admin') ? ` <a href="#/grc?t=team">${esc(tr('الفرق والإعدادات'))}</a>` : ''}</div>` : lg.may === 'other' ? `<div class="note small">${esc(tr('أنت مرتبط بهذا النظام أو غيّرت إجاباته، فيقرر فيه شخص آخر من فريق المخاطر أو الالتزام.'))}</div>` : ''}<p class="small muted">${esc(tr('يقرر فريق المخاطر أو الالتزام، لا من سجّل النظام أو أبلغ عنه أو كان مسؤولا عنه أو غيّر إجاباته الأساسية. وتحتاج التجربة القرار نفسه إذا عالج النظام بيانات شخصية أو أخرج بيانات من المملكة أو قرر في شؤون الأشخاص.'))}</p>`)}
    ${grcCard('ais', 'مراحل إدارة المخاطر', '', `<p class="small">${esc(tr('في الإطار الوطني أربع مراحل مترابطة، تبدأ بتحديد السياق والنطاق، ثم تحديد المخاطر وتقييمها ومعالجتها، وصولا إلى المتابعة والمراجعة المستمرة.'))}</p><p class="small muted">${esc(tr('ما سُجّل منها لهذا النظام:'))}</p><ul style="display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,190px),1fr));gap:10px;list-style:none;padding:0;margin:0">${AI_SG.map((n, i) => `<li class="note" style="margin:0"><b>${esc(tr(n))}</b><div style="margin-top:4px">${bdg(st[i] ? 'مدوّن' : 'لم يُدوّن بعد', st[i] ? 'ok' : 'wait')}</div></li>`).join('')}</ul>
      <p class="small muted">${esc(tr('مبادئ الإطار السبعة: النزاهة والإنصاف، الخصوصية والأمن، الإنسانية، الموثوقية والسلامة، الشفافية وقابلية التفسير، المساءلة والمسؤولية، المنافع الاجتماعية والبيئية.'))}</p>`)}
    ${grcCard('air', 'مخاطر النظام', w ? `<div class="row" style="gap:6px">${grcBtn('airl', 'ربط خطر مسجل')}${has('owner', 'admin') || grcIs('risk') ? grcBtn('airn', '+ خطر للنظام', 1) : ''}</div>` : '', tbl([{ t: 'الخطر', h: r => aiNt(r.title) }, { t: 'الدرجة', r: 1, h: r => { const z = r.res_likelihood && r.res_impact ? r.res_likelihood * r.res_impact : r.likelihood * r.impact; return `<span class="num">${z}</span> ${bdg(...riskLevel(z))}`; } },
        { t: 'المعالجة', h: r => lab(RISK_TRT, r.treatment) + (r.action ? `<div class="small muted" data-nt>${esc(r.action)}</div>` : '') }, ...(w ? [{ t: '', h: r => `<button type="button" class="btn sm" data-aiu="${r.id}">${esc(tr('إلغاء الربط'))}</button>` }] : [])], s.risks, { search: false, empty: 'لا توجد مخاطر مرتبطة' })
      + `${s.risk_notes ? `<p class="small" data-nt>${esc(s.risk_notes)}</p>` : ''}<p class="small muted">${esc(tr('المخاطر من سجل مخاطر المنشأة نفسه، والدرجة = الاحتمال × الأثر.'))} <a href="#/grc?t=risk">${esc(tr('سجل المخاطر'))}</a></p>`)}
    ${grcCard('aiq', 'أسئلة وعد الاسترشادية', '', `<p class="small muted">${esc(tr('كتبها وعد بلغة بسيطة على الطبقات الست والطبقتين العابرتين لها، وليست نص الوثيقة الرسمية.'))}</p>` + AIREG.LAYERS.map(([k, n, qs], i) => `<div style="border-top:1px solid var(--line);padding:10px 0"><div class="row" style="justify-content:space-between;gap:8px"><div><b>${esc(tr(n))}</b> ${AIREG.CROSS.has(k) ? `<span class="small muted">${esc(tr('عابرة للطبقات'))}</span> ` : ''}${bdg(...AI_LR[lr[i]])}</div>${w ? `<button type="button" class="btn sm" data-aiq="${i}" aria-label="${esc(tr('الإجابة'))}: ${esc(tr(n))}">${esc(tr('الإجابة'))}</button>` : ''}</div>
        ${qs.map((qq, j) => { const a = s.ans.find(z => z.q === k + (j + 1)); return `<div class="small" style="margin-top:6px">${esc(tr(qq))} ${a ? bdg(...AI_AN[a.answer]) : `<span class="muted">${esc(tr('لم يُجب'))}</span>`}${a && (a.note || a.doc_id) ? `<div class="muted" data-nt>${esc([a.note, docN(a)].filter(Boolean).join(' · '))}</div>` : ''}</div>`; }).join('')}</div>`).join(''))}
    ${grcCard('aiv', 'المراجعة الدورية', (w || s.owner_user === me) && s.status !== 'stopped' && !selfRev ? grcBtn('aivb', 'تسجيل المراجعة') : '', `${s.peer_due ? `<div class="note small">${esc(tr('من اعتمد النظام صار مسؤولا عنه، فيراجعه هذه المرة شخص آخر من فريق المخاطر.'))}</div>` : ''}<p>${esc(tr('المراجعة القادمة'))}: <b class="num">${fdate(s.review_on)}</b></p>${s.reviewed_on ? `<p class="small">${esc(tr('آخر مراجعة'))}: <span class="num">${fdate(s.reviewed_on)}</span> · ${aiBy((H.find(h => h.kind === 'review') || {}).by)}</p><p class="small" data-nt>${esc(s.review_note || '')}</p>` : `<p class="small muted">${esc(tr('لم يُراجع بعد'))}</p>`}`)}
    ${grcCard('aih', 'سجل القرارات والتغييرات', '', tbl([{ t: 'التاريخ', h: h => `<span class="num">${esc(dt16(h.at))}</span>` }, { t: 'الحدث', h: h => esc(tr(AI_HK[h.kind])) + (h.alone ? `<div class="small muted">${esc(tr('قرر مالك المنشأة وحده لعدم وجود شخص آخر'))}</div>` : '') + (h.kind === 'owner' ? `<div class="small muted">${h.from || h.hid ? aiBy(h.from) : '—'} ← ${h.to || h.hid ? aiBy(h.to) : '—'}</div>` : '') + (h.note ? `<div class="small muted" data-nt>${esc(h.note)}</div>` : '') }, { t: 'بواسطة', h: h => aiBy(h.by) }], H, { search: false }))}</div>`;
  on7(box, '#aix', () => { const n = $('#aip', box).cloneNode(true); $$('button', n).forEach(b => b.remove()); exportMenu(aiOut(n), tr('نظام ذكاء اصطناعي') + ' ' + (s.no || '')); });
  on7(box, '#aie', () => aiForm(s, x)); on7(box, '#aivb', () => aiReview(s));
  const okay = (k, title, say) => on7(box, k, () => dlg(tr(title), `<p class="small">${esc(tr(say))}</p><div class="fg">${aiArea('n', 'ملاحظة', '')}</div>`, async f => { await db.rpc('ai_decide', { p_id: s.id, p_ok: true, p_note: blank(f.n), p_for: k === '#aiok' ? 'use' : 'trial' }); toast(tr('اعتُمد النظام')); }, { ok: tr('اعتماد') }));
  okay('#aiok', 'اعتماد للاستخدام', 'يبدأ استخدام النظام، ويصل المسؤول عنه تنبيه عند موعد المراجعة.'); okay('#aiot', 'اعتماد للتجربة', 'تبدأ التجربة وحدها، ويحتاج الاستخدام بعدها قرارا آخر.');
  on7(box, '#aino', () => dlg(tr('رفض'), `<div class="fg">${field('السبب', '<textarea name="n" rows="3" maxlength="2000" required></textarea>', 'wide')}</div>`, async f => { await db.rpc('ai_decide', { p_id: s.id, p_ok: false, p_note: f.n }); toast(tr('تم الحفظ')); }, { ok: tr('رفض') }));
  on7(box, '#airl', () => { const free = x.rk.filter(r => r.status === 'open' && !s.risks.some(z => z.id === r.id)); if (!free.length) return toast(tr('لا توجد مخاطر مفتوحة غير مرتبطة'));
    dlg(tr('ربط خطر مسجل'), field('الخطر', `<select name="r" required>${free.map(r => `<option value="${r.id}" data-nt>${esc(r.title)}</option>`).join('')}</select>`), async f => { await db.rpc('ai_risk_link', { p_id: s.id, p_risk: f.r, p_on: true }); }); });
  on7(box, '#airn', () => { const n5 = (n, L) => `<select name="${n}" required>${[1, 2, 3, 4, 5].map(i => opt(i, i + ' · ' + tr(L[i - 1]), 3)).join('')}</select>`;
    dlg(tr('خطر جديد'), `<div class="fg">${field('الخطر', inp('title', '', 'required minlength="2" maxlength="200"'), 'wide')}${field('التصنيف', `<select name="cat">${Object.entries(RISK_CAT).map(([k, v]) => opt(k, tr(v), 'it')).join('')}</select>`)}
      ${field('المعالجة', `<select name="trt">${Object.entries(RISK_TRT).map(([k, v]) => opt(k, tr(v), 'reduce')).join('')}</select>`)}${field('الاحتمال', n5('lik', ['نادر', 'غير مرجح', 'ممكن', 'مرجح', 'شبه مؤكد']))}${field('الأثر', n5('imp', ['ضئيل', 'محدود', 'متوسط', 'كبير', 'جسيم']))}
      ${aiArea('act', 'الإجراء المطلوب', '')}${field('موعد الإجراء', '<input type="date" name="due">')}</div><p class="small muted">${esc(tr('يُضاف إلى سجل مخاطر المنشأة ويُربط بهذا النظام.'))}</p>`,
      async f => { const r = await db.ins('risks', { company_id: S.cid, title: f.title.trim(), category: f.cat, likelihood: +f.lik, impact: +f.imp, treatment: f.trt, action: blank(f.act), due: blank(f.due), owner_user: s.owner_user });
        await db.rpc('ai_risk_link', { p_id: s.id, p_risk: (Array.isArray(r) ? r[0] : r).id, p_on: true }); toast(tr('تم الحفظ')); }); });
  $$('[data-aiu]', box).forEach(b => b.onclick = () => try7(b, async () => { await db.rpc('ai_risk_link', { p_id: s.id, p_risk: b.dataset.aiu, p_on: false }); route(); }));
  $$('[data-aiq]', box).forEach(b => b.onclick = () => { const [k, n, qs] = AIREG.LAYERS[+b.dataset.aiq];
    dlg(tr(n), qs.map((qq, j) => { const a = s.ans.find(z => z.q === k + (j + 1)) || {}, cur = a.doc_id ? a.doc_kind + '|' + a.doc_id : '';
      return `<fieldset style="border:0;padding:0;margin:0 0 14px"><legend><b>${esc(tr(qq))}</b></legend><div class="fg">${field('الإجابة', `<select name="a${j}">${[['', ['—']], ...Object.entries(AI_AN)].map(([c, z]) => opt(c, tr(z[0]), a.answer || '')).join('')}</select>`)}
        ${field('الدليل من المستندات', `<select name="d${j}"><option value="">—</option>${cur && !DOC[a.doc_kind][1].some(d => d[0] === a.doc_id) ? `<option value="${cur}" selected>${esc(tr('مستند محفوظ'))}</option>` : ''}${Object.entries(DOC).map(([c, [g, l]]) => l.length ? `<optgroup label="${esc(tr(g))}">${l.map(d => `<option value="${c}|${d[0]}" data-nt ${cur === c + '|' + d[0] ? 'selected' : ''}>${esc(d[1])}</option>`).join('')}</optgroup>` : '').join('')}</select>`)}
        ${field('ملاحظة', `<textarea name="n${j}" rows="2" maxlength="1000">${esc(a.note || '')}</textarea>`, 'wide')}</div></fieldset>`; }).join(''),
      async f => { await db.rpc('ai_answers_save', { p_id: s.id, p: qs.map((qq, j) => { const [dk, di] = (f['d' + j] || '').split('|'); return { q: k + (j + 1), a: f['a' + j], note: f['n' + j], dk: dk || '', di: di || '' }; }) }); toast(tr('تم الحفظ')); }, { wide: true }); });
}
const aiReview = s => dlg(tr('تسجيل المراجعة'), `<p class="small">${aiNt(s.name)}</p><div class="fg">${field('نتيجة المراجعة', '<textarea name="n" rows="3" maxlength="2000" required></textarea>', 'wide')}${field('المراجعة القادمة', inp('d', '', `type="date" min="${addDays(today(), 1)}" max="${addDays(today(), 1095)}"`))}</div><p class="small muted">${esc(tr('اترك التاريخ فارغا لتُحسب من مدة المراجعة المحددة للنظام.'))}</p>`,
  async f => { await db.rpc('ai_review_done', { p_id: s.id, p_note: f.n, p_next: blank(f.d) }); toast(tr('سُجّلت المراجعة')); });

/* ---- the parts ---- */
async function aiTab(box, q) {
  const x = await aiLoad(), w = aiW(), t = today(), id = q && q.get && q.get('id');
  if (id) { const s = x.ls.find(z => z.id === id); if (s) return aiOne(box, s, x); box.innerHTML = `<div class="note">${esc(tr('النظام غير موجود أو خارج صلاحيتك.'))} <a href="#/grc?t=ai">${esc(tr('رجوع إلى السجل'))}</a></div>`; return; }
  const n = f => x.ls.filter(f).length;
  box.innerHTML = aiNote() + `<div class="grid" style="margin-bottom:14px">${[['أنظمة قيد الاستخدام', n(s => s.status === 'use')], ['قيد الدراسة أو التجربة', n(s => ['study', 'trial'].includes(s.status))], ['بانتظار القرار', n(s => s.status !== 'stopped' && !s.decision && (s.status !== 'trial' || AIREG.sensitive(s)))], ['يحتاج متابعة', n(s => AIREG.flags(s, t).length)]]
      .map(([a, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(a))}</div><div class="v num">${v}</div></div>`).join('')}</div>
    ${grcCard('ail', 'سجل أنظمة الذكاء الاصطناعي', `<div class="row" style="gap:6px;flex-wrap:wrap">${polWriter() ? grcBtn('aipo', 'قالب سياسة الاستخدام') : ''}${x.ls.length ? grcBtn('aixl', 'تصدير وطباعة') : ''}${w ? grcBtn('ain', '+ نظام', 1) : ''}</div>`,
      tbl([{ t: 'النظام', h: s => `<span class="num small muted">${esc(s.no || '')}</span> <a href="#/grc?t=ai&id=${s.id}">${aiNt(s.name)}</a><div class="small muted">${aiWho(s)}</div>` }, { t: 'المسؤول عن النظام', h: s => aiOwner(s) + (s.dep ? `<div class="small muted">${aiNt(s.dep.name)}</div>` : '') },
        { t: 'الحالة', h: s => bdg(...AI_ST[s.status]) + (s.refused_on ? ' ' + bdg('مرفوض', 'bad') : '') }, { t: 'الأسئلة', h: s => { const l = aiLayers(s), k = l.filter(z => z !== 'open').length; return `<span class="num">${k} / ${l.length}</span>${l.includes('no') ? ' ' + bdg('فيها نقص', 'bad') : ''}`; } },
        { t: 'المخاطر', r: 1, h: s => String(s.risks.length) }, { t: 'المراجعة', h: s => fdate(s.review_on) }, { t: 'يحتاج متابعة', h: s => aiFl(s, t) || '—' }], x.ls, { onRow: true, empty: 'لا توجد أنظمة مسجلة. ابدأ بالأدوات التي يستخدمها الموظفون فعلا.' })
      + `<p class="small muted">${esc(tr('يبلغ الموظف عن الأداة التي يستخدمها من «مهامي في الحوكمة والالتزام»، فتظهر هنا قيد الدراسة.'))}</p>`)}`;
  on7(box, '#ain', () => aiForm(null, x)); on7(box, '#aixl', () => exportMenu(aiSheet(x.ls), tr('سجل أنظمة الذكاء الاصطناعي')));
  on7(box, '#aipo', async () => { const ps = await aiGet('policies', { order: 'title' }); policyDraftsDlg(ps, AI_POLICY); });
  bindRows($('#ail', box), x.ls, s => { location.hash = '#/grc?t=ai&id=' + s.id; });
}
async function aiDash(box) {
  const [ls, lg] = await Promise.all([aiGet('ai_systems', { select: 'id,name,status,owner_user,decision,decides_people,human_review,personal_data,leaves_ksa,refused_on,ropa_id,review_on,peer_due', order: 'name' }), db.rpc('ai_log', { p_company: S.cid })]), t = today(); if (!ls.length) return;
  ls.forEach(s => { s.gone = lg.gone.includes(s.id); });
  const F = ls.flatMap(s => AIREG.flags(s, t)), c = k => F.filter(z => z === k).length;
  box.innerHTML = grcCard('gdai', 'أنظمة الذكاء الاصطناعي', '', `<p class="small">${esc(tr('أنظمة قيد الاستخدام'))} <b class="num">${ls.filter(s => s.status === 'use').length}</b> · ${Object.entries(AI_FL).map(([k, v]) => `${esc(tr(v))} <b class="num ${c(k) ? 'bad' : ''}">${c(k)}</b>`).join(' · ')}</p>${aiWatch(ls, t)}<p class="small"><a href="#/grc?t=ai">${esc(tr('سجل أنظمة الذكاء الاصطناعي'))}</a></p>`);
}
async function aiMine(box) {
  const m = await db.rpc('ai_mine', { p_company: S.cid });
  box.innerHTML = grcCard('mai', 'أدوات الذكاء الاصطناعي', grcBtn('maib', 'أستخدم أداة ذكاء اصطناعي', 1), `<p class="small muted">${esc(tr('أبلغ عن أي أداة تستخدمها في العمل ليدرسها فريق الالتزام. لا تُدخل فيها بيانات المنشأة أو بيانات شخصية قبل الموافقة.'))}</p>
    ${m.owned.length ? `<h3 style="font-size:15px">${esc(tr('أنظمة أنت مسؤول عنها'))}</h3>` + tbl([{ t: 'النظام', h: s => `<span class="num small muted">${esc(s.no)}</span> ${aiNt(s.name)}${s.cancelled ? ` ${bdg('أُلغي اعتماده وينتظر قرارا جديدا', 'bad')}` : ''}${s.peer ? ` ${bdg(AI_FL.peer, 'bad')}` : ''}` }, { t: 'المراجعة القادمة', h: s => fdate(s.review_on) + (s.due ? ' ' + bdg('حان', 'bad') : '') }, { t: '', h: s => s.peer && !has('owner') ? '' : `<button type="button" class="btn sm ${s.due ? 'pri' : ''}" data-air="${s.id}">${esc(tr('تسجيل المراجعة'))}</button>` }], m.owned, { search: false }) : ''}
    ${m.reported.length ? `<h3 style="font-size:15px">${esc(tr('ما أبلغت عنه'))}</h3>` + tbl([{ t: 'الأداة', h: s => `<span class="num small muted">${esc(s.no)}</span> ${aiNt(s.name)}` }, { t: 'الحالة', h: s => bdg(...(s.decision === 'rejected' ? ['مرفوض', 'bad'] : AI_ST[s.status])) + (s.note ? `<div class="small muted" data-nt>${esc(s.note)}</div>` : '') }, { t: 'التاريخ', h: s => fdate(s.at) }], m.reported, { search: false }) : ''}`);
  if (m.owned.some(s => s.cancelled)) db.rpc('ai_cancel_seen', { p_company: S.cid }).catch(() => {});   // told once
  on7(box, '#maib', () => dlg(tr('أستخدم أداة ذكاء اصطناعي'), `<div class="fg">${field('اسم الأداة', inp('name', '', 'required minlength="2" maxlength="200"'), 'wide')}${field('فيم تستخدمها؟', '<textarea name="purpose" rows="3" minlength="3" maxlength="2000" required></textarea>', 'wide')}
    ${field('هل تُدخل فيها بيانات شخصية؟', `<select name="personal"><option value="">${esc(tr('لا أعرف'))}</option>${opt('yes', tr('نعم'), '')}${opt('no', tr('لا'), '')}</select>`)}</div>`, async f => { const no = await db.rpc('ai_tool_report', { p_company: S.cid, p: { name: f.name, purpose: f.purpose, personal: f.personal } }); toast(tr('وصل بلاغك إلى فريق الالتزام') + ' ' + no); }, { ok: tr('إرسال') }));
  $$('[data-air]', box).forEach(b => b.onclick = () => aiReview(m.owned.find(s => s.id === b.dataset.air)));
}
VIEWS['#/aireg'] = async (page, part, q) => part === 'tab' ? aiTab(page, q) : part === 'dash' ? aiDash(page) : part === 'mine' ? aiMine(page) : location.replace('#/grc?t=ai');
