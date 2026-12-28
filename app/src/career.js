'use strict';
/* ===== 0394: internal vacancies and the career path — the screens, loaded on their first visit (build.py LAZY_VIEWS). Plain logic: careerpure.js.
   #/jobsin (the employee: openings offered to him and his applications), #/careerpaths (HR: the steps between jobs, the draft, who is ready),
   #/careerpaths/<step> (everybody in the first job of a step), #/mypath and #/mypath/<employee> (his path; HR and the direct manager open it).
   The opening's own fields and the candidate's card stay in talent.js. ===== */
const crNm = x => (LANG === 'en' && x.title_en) || uT(x.title) || '', crDp = x => (LANG === 'en' && x.dept_en) || uN(x.dept) || '', crWho = x => (LANG === 'en' && x.name_en) || uT(x.name) || '';
const crHead = (t, sub, btns = '', back = '') => `<div class="head"><div>${back}<h1>${t}</h1>${sub ? `<div class="muted">${sub}</div>` : ''}</div>${btns ? `<div class="row" style="gap:6px;flex-wrap:wrap">${btns}</div>` : ''}</div>`;
const crKpi = (t, v, cls = '') => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${cls}">${v}</div></div>`;
const CR_ST = { received: ['وصل طلبك للموارد البشرية', 'info'], review: ['طلبك قيد الدراسة', 'info'], interview: ['أنت في مرحلة المقابلة', 'info'], final: ['طلبك في مرحلته الأخيرة', 'wait'],
  accepted: ['قُبل طلبك', 'ok'], declined: ['لم يقع عليك الاختيار هذه المرة', ''], withdrawn: ['سحبت طلبك', ''] };

/* ---------- 1. internal vacancies, as the employee sees them ---------- */
VIEWS['#/jobsin'] = async (page, arg) => {
  if (!S.emp) { page.innerHTML = noEmpNote(); return; }
  const d = await db.rpc('internal_jobs', { p_company: S.cid }), jobs = d.jobs || [], mine = d.mine || [];
  const long = t => `<div class="small" data-nt style="white-space:pre-wrap;overflow-wrap:anywhere">${esc(t)}</div>`;
  page.innerHTML = crHead(esc(tr('الوظائف الداخلية')), esc(tr('وظائف مفتوحة لموظفي المنشأة. تصل طلباتك للموارد البشرية وحدها، ولا يُبلَّغ مديرك تلقائيا.')))
    + `<div id="crjobs" data-nofind>${jobs.length > 6 ? `<input type="search" id="crq" class="lsq" style="margin-bottom:10px" placeholder="${esc(tr('ابحث عن وظيفة أو قسم'))}" aria-label="${esc(tr('ابحث عن وظيفة أو قسم'))}">` : ''}
      ${jobs.map(o => `<section class="card" data-crj="${esc(o.id)}" data-k="${esc(arKey([o.title, o.title_en, o.dept, o.requirements].filter(Boolean).join(' ')))}"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap"><h2 style="margin:0" data-nt>${esc(crNm(o))}</h2>
          ${o.applied ? `<span class="badge ok">${esc(tr('تقدّمت لها'))}</span>` : `<button type="button" class="btn pri" data-cra="${esc(o.id)}">${esc(tr('تقدّم للوظيفة'))}</button>`}</div>
        <div class="muted small">${o.dept ? esc(crDp(o)) + ' · ' : ''}${esc(tr('عدد الشواغر'))} <span class="num">${+o.positions}</span>${o.until ? ` · <span style="white-space:nowrap">${esc(tr('آخر يوم للتقديم'))} ${fdate(o.until)}</span>` : ''}</div>
        ${o.description ? long(o.description) : ''}${o.requirements ? `<h3 style="margin:10px 0 4px">${esc(tr('المتطلبات'))}</h3>${long(o.requirements)}` : ''}</section>`).join('') || `<div class="note">${esc(tr('لا توجد وظائف داخلية مفتوحة الآن'))}</div>`}</div>
    <div class="card" id="crmine"><h2>${esc(tr('طلباتي على الوظائف'))}</h2>${tbl([{ t: 'الوظيفة', h: m => `<b data-nt>${esc(crNm(m))}</b>${m.dept ? `<div class="small muted">${esc(crDp(m))}</div>` : ''}` }, { t: 'تاريخ التقديم', h: m => fdate(m.at) },
      { t: 'الحالة', h: m => { const s = CR_ST[m.state] || [m.state, ''], iv = m.interview; return `<span class="badge ${s[1]}" style="white-space:normal">${esc(tr(s[0]))}</span>`
          + (m.closed && !['accepted', 'declined', 'withdrawn'].includes(m.state) ? `<div class="small muted">${esc(tr('أُغلق التقديم على الوظيفة'))}</div>` : '')
          + (iv ? `<div class="small">${esc(tr('موعد المقابلة'))} <span class="num">${esc(saT(iv.at))}</span>${iv.place ? ` · <span data-nt>${esc(iv.place)}</span>` : ''}${/^https:\/\//.test(iv.link || '') ? ` · <a href="${esc(iv.link)}" target="_blank" rel="noopener noreferrer">${esc(tr('رابط الاجتماع'))}</a>` : ''}</div>` : ''); } },
      { t: 'المرفقات', r: 1, h: m => `<span class="num">${+m.files}</span>` }, { t: '', h: m => m.can_withdraw ? `<button type="button" class="btn sm" data-crw="${esc(m.id)}">${esc(tr('سحب الطلب'))}</button>` : '' }], mine, { cards: true, empty: 'لم تتقدم لوظيفة بعد' })}</div>`;
  if ($('#crq', page)) $('#crq', page).oninput = ev => { const w = arWords(ev.target.value); $$('[data-crj]', page).forEach(c => c.hidden = !arHas(c.dataset.k, w)); };
  const apply = o => { const d1 = modal(tr('التقديم على') + ' ' + crNm(o), `<div class="fg">${field('لماذا تناسبك هذه الوظيفة؟', '<textarea name="n" rows="4" maxlength="1500"></textarea>', 'wide')}
      <div class="wide"><label class="btn sm">${esc(tr('إرفاق ملف'))}<input type="file" id="crf" accept=".pdf,.doc,.docx,image/*" hidden></label> <span class="small muted" id="crfn">${esc(tr('اختياري. PDF أو Word أو صورة، حتى 3 ميجابايت'))}</span></div>
      <p class="muted small wide" style="margin:0">${esc(tr('ترى الموارد البشرية اسمك وجوالك وبريدك من ملفك. لا يصل الطلب لمديرك تلقائيا.'))}</p></div>`,
    { ok: 'إرسال الطلب', onOk: async f => { const file = $('#crf', d1).files[0]; let a = null;
      if (file) { if (/\.docx?$/i.test(file.name)) { if (file.size > 3 * 1048576) throw new Error(tr('حجم الملف أكبر من 3 ميجابايت'));
          a = { name: file.name, mime: /\.docx$/i.test(file.name) ? 'application/vnd.openxmlformats-officedocument.wordprocessingml.document' : 'application/msword', data: await blobB64(file) }; } else a = await readAttachment(file); }
      await db.rpc('internal_apply', { p_company: S.cid, p_opening: o.id, p_note: f.n || null, p_file_name: a && a.name, p_mime: a && a.mime, p_data: a && a.data }); toast(tr('أُرسل طلبك')); route(); } });
    $('#crf', d1).onchange = ev => { const x = ev.target.files[0]; if (x) $('#crfn', d1).textContent = x.name; }; };
  $$('[data-cra]', page).forEach(b => b.onclick = () => apply(jobs.find(o => o.id === b.dataset.cra)));
  $$('[data-crw]', page).forEach(b => sureBtn(b, async () => { try { await db.rpc('internal_withdraw', { p_cand: b.dataset.crw }); toast(tr('سُحب طلبك')); route(); } catch (e) { toast(e.message); } }, tr('متأكد؟ اضغط مرة أخرى للسحب')));
  if (arg) { const o = jobs.find(x => x.id === arg), c = o && $(`[data-crj="${CSS.escape(arg)}"]`, page); if (c) c.scrollIntoView({ block: 'center' }); }
};

/* ---------- 2. HR: the steps between the jobs ---------- */
let CR_DRAFT = null;   // the assistant's draft while HR reviews it: { cid, rows }
const crMon = n => arCount(+n, 'شهر');
VIEWS['#/careerpaths'] = async (page, arg, q) => {
  if (!(isHR() || has('owner', 'admin'))) { location.replace('#/mypath'); return; }
  if (arg) return crReady(page, arg);
  const [ps, jds, rd, grades, deps] = await Promise.all([db.get('career_paths', { company_id: 'eq.' + S.cid }), db.get('job_descriptions', { company_id: 'eq.' + S.cid, order: 'title', select: 'id,title,title_en,department_id,grade_id,reports_to' }),
    db.rpc('career_ready', { p_company: S.cid }), db.get('job_grades', { company_id: 'eq.' + S.cid, select: 'id,code,name,min_basic' }), db.get('departments', { company_id: 'eq.' + S.cid, select: 'id,name' })]);
  const jm = Object.fromEntries(jds.map(j => [j.id, j])), jt = id => jm[id] ? crNm(jm[id]) : '', dn = Object.fromEntries(deps.map(d => [d.id, uN(d.name)])), need = p => p.min_months == null ? Math.round(+p.min_years * 12) : +p.min_months, noComp = new Set(rd.no_comp || []);
  // one step: a saved one, a new one, or a line of the draft (then `keep` takes it back and nothing is saved yet)
  const form = (p, keep) => { if (jds.length < 2) return toast(tr('أضف الأوصاف الوظيفية أولا من «مكتبة الوصف الوظيفي»'));
    const js = (n, v) => `<select name="${n}" required>${none(v || '')}${jds.map(j => opt(j.id, crNm(j) + (dn[j.department_id] ? ' · ' + dn[j.department_id] : ''), v || '')).join('')}</select>`;
    modal(tr(p ? 'تعديل خطوة' : 'خطوة جديدة'), `<div class="fg">${field('من وظيفة', js('f', p && p.from_jd))}${field('إلى وظيفة', js('t', p && p.to_jd))}${field('أقل مدة في الوظيفة الأولى (أشهر)', inp('m', p ? need(p) : 24, 'type="number" min="0" max="480" step="1" required'))}
        ${field('شروط أخرى يقرؤها الموظف', `<textarea name="r" rows="3" maxlength="1000">${esc((p && (p.requirements || p.note)) || '')}</textarea>`, 'wide')}</div><p class="muted small">${esc(tr('الجدارات والرخصة تُقرأ من الوصف الوظيفي للوظيفة الثانية.'))}</p>`,
      { ok: keep ? 'تم' : 'حفظ', onOk: async f => { if (!f.f || !f.t || f.f === f.t) throw new Error(tr('اختر وظيفتين مختلفتين')); const row = { from_jd: f.f, to_jd: f.t, min_months: +f.m, note: f.r || '' };
        if (keep) return keep(row); await db.rpc('career_save', { p_company: S.cid, p_rows: [Object.assign(row, p ? { id: p.id } : {})] }); toast(tr('تم الحفظ')); route(); } }); };
  if (q && q.get('draft')) return crDraft(page, { ps, jds, grades, jt, dn, form });
  ps.sort((a, b) => jt(a.from_jd).localeCompare(jt(b.from_jd), 'ar') || jt(a.to_jd).localeCompare(jt(b.to_jd), 'ar'));
  const st = id => (rd.steps || {})[id] || { n: 0, ready: 0 };
  page.innerHTML = crHead(esc(tr('المسارات الوظيفية')), esc(tr('من كل وظيفة إلى الوظيفة التالية وشروطها. يرى كل موظف مساره وما ينقصه في صفحة «مساري الوظيفي».')),
      `<button type="button" class="btn" id="cpd">${esc(tr('اقتراح المساعد'))}</button><button type="button" class="btn pri" id="cpn">+ ${esc(tr('خطوة'))}</button>`)
    + `<div class="grid" style="margin-bottom:14px">${crKpi('الخطوات', ps.length)}${crKpi('مستوفون لخطوتهم التالية', ps.reduce((a, p) => a + st(p.id).ready, 0), 'ok')}${crKpi('موظفون بلا وصف وظيفي', +rd.no_jd || 0, +rd.no_jd ? 'bad' : '')}</div>
    ${+rd.no_jd ? `<div class="note">${esc(tr('لا يظهر المسار لموظف حتى تربطه بوصف وظيفي.'))} <a href="#/competencies">${esc(tr('اربطه من مصفوفة الجدارات'))}</a></div>` : ''}
    ${jds.length ? '' : `<div class="note">${esc(tr('أضف الأوصاف الوظيفية أولا من «مكتبة الوصف الوظيفي»'))} <a href="#/jobdesc">${esc(tr('مكتبة الوصف الوظيفي'))}</a></div>`}
    <div class="card" id="cprows">${tbl([{ t: 'من وظيفة', h: p => `<b data-nt>${esc(jt(p.from_jd))}</b>` }, { t: 'إلى', h: p => `<span data-nt>${esc(jt(p.to_jd))}</span>${noComp.has(p.to_jd) ? `<div class="small muted">${esc(tr('بلا جدارات مطلوبة'))}</div>` : ''}` }, { t: 'أقل مدة', h: p => esc(crMon(need(p))) },
      { t: 'شروط أخرى', h: p => `<span class="small" data-nt>${esc(p.requirements || '')}</span>` }, { t: 'المستوفون', h: p => `<a href="#/careerpaths/${esc(p.id)}" data-stop><b class="num">${st(p.id).ready}</b> ${esc(tr('من'))} <span class="num">${st(p.id).n}</span></a>` },
      { t: '', h: p => `<button type="button" class="btn sm" data-cpd="${esc(p.id)}">${esc(tr('حذف'))}</button>` }], ps, { onRow: true, empty: 'لا توجد مسارات وظيفية' })}</div>
    <p class="muted small">${esc(tr('«المستوفون» من أكمل المدة والجدارات والرخصة. الشروط الأخرى تراجعها أنت، ولا يُرقّى أحد تلقائيا.'))}</p>`;
  bindRows($('#cprows', page), ps, p => form(p));
  $('#cpn', page).onclick = () => form(null);
  $('#cpd', page).onclick = () => { if (jds.length < 2) return toast(tr('أضف الأوصاف الوظيفية أولا من «مكتبة الوصف الوظيفي»')); CR_DRAFT = null; location.hash = '#/careerpaths?draft=1'; };
  $$('[data-cpd]', page).forEach(b => b.onclick = async ev => { ev.stopPropagation(); if (await confirmBox(tr('حذف'), tr('حذف هذا المسار؟'))) { await db.del('career_paths', { id: 'eq.' + b.dataset.cpd }); route(); } });
};
// the draft: rules over the job descriptions and the grades (CRP.propose); HR ticks, edits and saves
function crDraft(page, x) {
  if (!CR_DRAFT || CR_DRAFT.cid !== S.cid) CR_DRAFT = { cid: S.cid, rows: CRP.propose(x.jds, x.grades, x.ps, arKey, 24).map(r => Object.assign(r, { on: true })) };
  const rows = CR_DRAFT.rows, WHY = { reports: 'الوصف الوظيفي يقول إنها ترتبط بها', grade: 'الدرجة التالية في القسم نفسه', edited: 'عدّلتها أنت' };
  page.innerHTML = crHead(esc(tr('اقتراح المساعد')), esc(tr('خطوات مقترحة من خانة «يرتبط بـ» في الأوصاف الوظيفية ومن ترتيب الدرجات. راجعها وعدّلها، ولا يُحفظ شيء قبل ضغطك زر الحفظ.')),
      rows.length ? `<button type="button" class="btn pri" id="crs"></button>` : '', `<a href="#/careerpaths" class="small back">${esc(tr('المسارات الوظيفية'))}</a>`)
    + (rows.length ? `<div class="card" id="crd">${tbl([{ t: '', h: r => `<input type="checkbox" data-cro="${rows.indexOf(r)}"${r.on ? ' checked' : ''} aria-label="${esc(tr('اختيار'))} ${esc(x.jt(r.from_jd))}">` }, { t: 'من وظيفة', h: r => `<b data-nt>${esc(x.jt(r.from_jd))}</b>` }, { t: 'إلى', h: r => `<span data-nt>${esc(x.jt(r.to_jd))}</span>` },
        { t: 'أقل مدة (أشهر)', h: r => `<input type="number" min="0" max="480" step="1" style="width:84px" data-crm="${rows.indexOf(r)}" value="${esc(r.min_months)}" aria-label="${esc(tr('أقل مدة (أشهر)'))}">` }, { t: 'السبب', h: r => `<span class="small">${esc(tr(WHY[r.why]))}</span>` },
        { t: '', h: r => `<button type="button" class="btn sm" data-cre="${rows.indexOf(r)}">${esc(tr('تعديل'))}</button>` }], rows, { page: false })}</div><p class="muted small">${esc(tr('المدة 24 شهرا بداية للتعديل حسب سياسة منشأتك.'))}</p><div id="crerr"></div>`
      : `<div class="note">${esc(tr('لا يوجد ما يقترحه المساعد. اكتب «يرتبط بـ» في الأوصاف الوظيفية أو حدد درجاتها، أو أضف الخطوات بنفسك.'))} <a href="#/jobdesc">${esc(tr('مكتبة الوصف الوظيفي'))}</a></div>`);
  if (!rows.length) return;
  const count = () => { const n = rows.filter(r => r.on).length, b = $('#crs', page); b.textContent = tr('حفظ المحدد') + ' (' + n + ')'; b.disabled = !n; }; count();
  $$('[data-cro]', page).forEach(c => c.onchange = () => { rows[+c.dataset.cro].on = c.checked; count(); });
  $$('[data-crm]', page).forEach(c => c.oninput = () => { rows[+c.dataset.crm].min_months = c.value; });
  $$('[data-cre]', page).forEach(b => b.onclick = () => { const r = rows[+b.dataset.cre]; x.form(r, f => { Object.assign(r, f, { why: 'edited' }); setTimeout(() => crDraft(page, x), 0); }); });
  $('#crs', page).onclick = ev => busy(ev.currentTarget, async () => { try { const on = rows.filter(r => r.on), seen = new Set();
    for (const r of on) { const k = r.from_jd + r.to_jd; if (seen.has(k)) throw new Error(tr('خطوة مكررة') + ': ' + x.jt(r.from_jd) + ' ← ' + x.jt(r.to_jd)); seen.add(k); }
    const n = await db.rpc('career_save', { p_company: S.cid, p_rows: on.map(({ from_jd, to_jd, min_months, note }) => ({ from_jd, to_jd, min_months: String(min_months).trim(), note })) }); CR_DRAFT = null; toast(tr('حُفظت الخطوات') + ': ' + n); location.hash = '#/careerpaths'; }
    catch (e) { showErr($('#crerr', page), e); } });
}
// everybody in the first job of one step, the ready ones first
async function crReady(page, id) {
  const [rows, [p]] = await Promise.all([db.rpc('career_ready_list', { p_path: id }), db.get('career_paths', { id: 'eq.' + id })]); if (!p) throw new Error(tr('غير موجود'));
  const js = await db.get('job_descriptions', { id: `in.(${p.from_jd},${p.to_jd})`, select: 'id,title,title_en' }), jt = k => crNm(js.find(j => j.id === k) || {});
  page.innerHTML = crHead(`<span data-nt>${esc(jt(p.from_jd))}</span> ← <span data-nt>${esc(jt(p.to_jd))}</span>`, esc(tr('كل من يشغل الوظيفة الأولى الآن، والمستوفون أولا. استيفاء الشروط ليس وعدا بالترقية.')), '', `<a href="#/careerpaths" class="small back">${esc(tr('المسارات الوظيفية'))}</a>`)
    + `<div class="grid" style="margin-bottom:14px">${crKpi('المستوفون', rows.filter(r => r.ready).length, 'ok')}${crKpi('الموظفون في الوظيفة', rows.length)}</div>${p.requirements ? `<div class="note"><b>${esc(tr('شروط أخرى تراجعها أنت'))}:</b> <span data-nt>${esc(p.requirements)}</span></div>` : ''}
    <div class="card" id="crr">${tbl([{ t: 'الموظف', h: r => `<b data-nt>${esc(crWho(r))}</b> <span class="small muted num">${esc(r.no)}</span>${r.dept ? `<div class="small muted">${esc(crDp(r))}</div>` : ''}` },
      { t: 'الحالة', h: r => r.ready ? `<span class="badge ok">${esc(tr('مستوفٍ'))}</span>` : `<span class="badge">${esc(tr('لم يكمل'))}</span>` }, { t: 'مدته في الوظيفة', h: r => `<span class="${r.months >= r.need ? 'ok' : 'bad'}">${esc(crMon(r.months))}</span> <span class="small muted">${esc(tr('المطلوب'))} ${esc(crMon(r.need))}</span>` },
      { t: 'الجدارات', h: r => r.comp_n ? `<span class="num ${r.comp_ok >= r.comp_n ? 'ok' : 'bad'}">${r.comp_ok}/${r.comp_n}</span>` : '—' }, { t: 'الرخصة', h: r => !r.lic ? '—' : r.lic_ok ? `<span class="ok">${esc(tr('سارية'))}</span>` : `<span class="bad">${esc(tr('ناقصة'))}</span>` }], rows, { onRow: true, empty: 'لا يشغل أحد هذه الوظيفة الآن' })}</div>
    <p class="muted small">${esc(tr('اضغط الموظف لترى ما ينقصه. طلب النقل أو الترقية من ملفه.'))}</p>`;
  bindRows($('#crr', page), rows, r => location.hash = '#/mypath/' + r.id);
}

/* ---------- 3. «مساري الوظيفي» ---------- */
VIEWS['#/mypath'] = async (page, arg) => {
  if (!arg && !S.emp) { page.innerHTML = noEmpNote(); return; }
  const d = await db.rpc('career_mine', { p_company: S.cid, p_emp: arg || null }), e = d.emp, steps = d.steps || [], mine = d.mine;
  const line = (ok, h) => `<li class="row" style="gap:8px;flex-wrap:nowrap;align-items:flex-start;padding:6px 0;border-bottom:1px solid var(--line)"><span class="badge ${ok ? 'ok' : 'wait'}" style="flex:none">${esc(tr(ok ? 'مكتمل' : 'ناقص'))}</span><div style="min-width:0;overflow-wrap:anywhere">${h}</div></li>`;
  const learn = c => { const xs = c.courses.map(x => `<span data-nt>${esc(x.title)}</span>`).concat(c.trainings.map(x => `<span data-nt>${esc(x.title)}</span>${x.start ? ' ' + fdate(x.start) : ''}`)); return xs.length ? `<div class="small muted">${esc(tr('دورات تساعد عليها'))}: ${xs.join('، ')}</div>` : ''; };
  const chk = c => c.k === 'months' ? line(c.ok, `${esc(tr('المدة في الوظيفة الحالية'))}: ${esc(crMon(c.have))} <span class="muted small">${esc(tr('المطلوب'))} ${esc(crMon(c.need))}</span>`)
    : c.k === 'lic' ? line(c.ok, `${esc(tr('رخصة مهنية سارية'))}: <span data-nt>${esc(c.name)}</span>`)
    : line(c.ok, `${esc(tr('جدارة'))}: <span data-nt>${esc(c.name)}</span> <span class="muted small">${c.have ? `${esc(tr('المستوى'))} <span class="num">${c.have}</span>` : esc(tr('لم تُقيّم بعد'))} · ${esc(tr('المطلوب'))} <span class="num">${c.need}</span></span>${c.ok ? '' : learn(c)}`);
  const step = s => { const cs = CRP.checks(s), n = CRP.left(s);
    return `<section class="card" data-crstep="${esc(s.path)}"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap"><h2 style="margin:0" data-nt>${esc(crNm(s))}</h2>${n ? `<span class="badge wait">${esc(tr('الناقص'))} <span class="num">${n}</span> ${esc(tr('من'))} <span class="num">${cs.length}</span></span>` : `<span class="badge ok">${esc(tr('اكتملت الشروط المسجلة'))}</span>`}</div>
      <div class="muted small">${[s.dept && crDp(s), s.grade && ((LANG === 'en' && s.grade_en) || uN(s.grade))].filter(Boolean).map(esc).join(' · ')}</div>
      <ul style="list-style:none;margin:8px 0;padding:0" data-nofind>${cs.map(chk).join('')}</ul>${s.comp_n ? '' : `<p class="muted small">${esc(tr('لم تُسجّل جدارات مطلوبة لهذه الوظيفة بعد.'))}</p>`}
      ${s.note ? `<p class="small"><b>${esc(tr('شروط أخرى تراجعها الموارد البشرية'))}:</b> <span data-nt>${esc(s.note)}</span></p>` : ''}
      ${s.openings.length ? `<div class="note">${esc(tr('مفتوحة الآن للموظفين'))}: ${s.openings.map(o => mine ? `<a href="#/jobsin/${esc(o.id)}" data-nt>${esc(crNm(o))}</a>` : `<span data-nt>${esc(crNm(o))}</span>`).join('، ')}</div>` : ''}
      ${s.next.length ? `<p class="small muted">${esc(tr('وبعدها'))}: <span data-nt>${esc(s.next.map(crNm).join('، '))}</span></p>` : ''}</section>`; };
  page.innerHTML = crHead(mine ? esc(tr('مساري الوظيفي')) : `${esc(tr('المسار الوظيفي'))}: <span data-nt>${esc(crWho(e))}</span>`, `<span data-nt>${esc((e.jd && crNm({ title: e.jd_title, title_en: e.jd_title_en })) || (LANG === 'en' && e.job_en) || e.job || '')}</span> · ${esc(tr('منذ'))} ${fdate(e.since)}`, '',
      mine ? '' : isHR() ? `<a href="#/emp/${esc(e.id)}" class="small back">${esc(tr('ملف الموظف'))}</a>` : `<a href="#/myteam" class="small back">${esc(tr('فريقي كله'))}</a>`)
    + `<div class="note">${esc(tr('استيفاء الشروط ليس وعدا بالترقية. القرار للمنشأة حسب حاجتها والشواغر.'))}</div>
    ${steps.map(step).join('') || `<div class="card"><p class="muted" style="margin:0">${esc(tr(e.jd ? 'لم تُسجّل خطوة تالية لهذه الوظيفة بعد.' : 'لم تُربط الوظيفة بوصف وظيفي بعد، ولهذا لا يظهر المسار. تربطها الموارد البشرية.'))}</p></div>`}`;
};
