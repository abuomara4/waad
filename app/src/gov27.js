'use strict';
/* ===== 0327: governance «غير موجودة» — the members' register with a yearly independence review, every member's attendance rate, a notice to each
   member (WhatsApp / the company's own mail program, sent by the secretary and recorded), members' remuneration and attendance allowances
   (prepared by the secretariat, approved by an owner, posted by finance: #/boardpay), the call to each shareholder for a general assembly, the
   board's annual report and governance report compiled from the records, insiders and blackout periods, the strategic plan (#/strategy) and
   its initiatives, and on «#/myres» the initiatives I own and my insider notice.
   Waad states no legal figure here: amounts, caps, independence questions and blackout dates are the company's own («للتحقق»). ===== */
const G27_V = { whatsapp: 'واتساب', email: 'البريد', print: 'ورقيا', registered: 'بريد مسجل', other: 'طريقة أخرى' };
const G27_CAT = { executive: 'تنفيذي', non_executive: 'غير تنفيذي', independent: 'مستقل' };
const G27_RUN = { draft: ['مسودة', 'wait'], approved: ['معتمد', 'ok'], posted: ['مرحّل', 'ok'], cancelled: ['ملغى', ''] };
const G27_INS = { board: 'عضو مجلس أو لجنة', executive: 'تنفيذي', employee: 'موظف', advisor: 'مستشار أو جهة خارجية', other: 'أخرى' };
const SP_ST = { draft: ['مسودة', 'wait'], submitted: ['معروضة للاعتماد', 'wait'], approved: ['معتمدة', 'ok'], archived: ['إصدار سابق', ''] };
const INI_ST = { planned: 'مخطط لها', active: 'قيد التنفيذ', on_hold: 'متوقفة', done: 'منجزة', cancelled: 'ملغاة' };
const g27pct = v => v == null ? '—' : `<span class="num">${v}%</span>`;
const g27url = h => location.origin + location.pathname + h;
// a Saudi mobile for wa.me: 05xxxxxxxx / 5xxxxxxxx / 9665xxxxxxxx / 009665…
const g27wa = p => { let d = String(p || '').replace(/\D/g, ''); if (d.startsWith('00')) d = d.slice(2); if (/^05\d{8}$/.test(d)) d = '966' + d.slice(1); else if (/^5\d{8}$/.test(d)) d = '966' + d; return d.length >= 9 ? d : ''; };
const stratW = () => govW() || has('owner');
// the starting list of independence questions: the company edits them to match the official text («للتحقق»)
const INDEP_Q = ['هل يملك العضو أو أحد أقاربه نسبة مؤثرة من أسهم المنشأة أو من شركة في مجموعتها؟', 'هل يمثل جهة تملك نسبة مؤثرة من أسهم المنشأة أو من شركة في مجموعتها؟',
  'هل له قرابة بأحد أعضاء المجلس أو كبار التنفيذيين في المنشأة أو مجموعتها؟', 'هل عمل في المنشأة أو مجموعتها أو لدى مراجع حساباتها أو كبار مورديها خلال المدة التي تحددها اللائحة؟',
  'هل يتقاضى من المنشأة مبالغ غير مكافأة العضوية بما يتجاوز ما تسمح به اللائحة؟', 'هل له مصلحة مباشرة أو غير مباشرة في أعمال المنشأة أو عقودها؟',
  'هل يشترك في عمل ينافس المنشأة أو أحد فروع نشاطها؟', 'هل تجاوزت مدة عضويته في المجلس ما تسمح به اللائحة؟'];

/* ---------- a notice to each member, and the call to each shareholder ---------- */
function govNotifyBind(box) {
  $$('[data-gvn]', box).forEach(b => b.onclick = () => govNotifyDlg(null, b.dataset.gvn));
  $$('[data-gmn]', box).forEach(b => b.onclick = () => govNotifyDlg(b.dataset.gmn, null));
  $$('[data-gsc]', box).forEach(b => b.onclick = () => govShareCall(b.dataset.gsc));
}
async function govNotifyDlg(mt, rs) {
  let rows, head = ''; try { rows = await db.rpc('gov_invite_notices', { p_meeting: mt, p_res: rs }); } catch (e) { return toast(e.message); }
  if (!rows.length) return toast(tr('لم تُرسل دعوات بعد'));
  try {
    if (mt) { const [m] = await db.get('gov_meetings', { id: 'eq.' + mt, select: 'at,place,body_id' }), [b] = await db.get('gov_bodies', { id: 'eq.' + m.body_id, select: 'name' });
      head = tr('ندعوكم لحضور اجتماع') + ' ' + b.name + ' ' + tr('يوم') + ' ' + atLocal(m.at).replace('T', ' ') + (m.place ? ' ' + tr('في') + ' ' + m.place : '') + '.';
    } else { const [r] = await db.get('gov_resolutions', { id: 'eq.' + rs, select: 'no,text,vote_ends' });
      head = tr('قرار بانتظار تصويتك') + ': ' + r.no + ' — ' + r.text + (r.vote_ends ? '\n' + tr('يُغلق التصويت') + ' ' + atLocal(r.vote_ends).replace('T', ' ') : ''); }
  } catch (e) { return toast(e.message); }
  const msg = x => tr('السلام عليكم') + ' ' + x.name + '\n' + head + '\n' + (x.link ? tr('افتح رابطك الخاص') + ': ' + g27url(x.link) : x.account ? tr('افتح «بوابة المجلس» في وعد') + ': ' + g27url('#/board') : tr('تصلك المستندات من أمانة المجلس.'));
  const cell = x => x.notified_at ? bdg(G27_V[x.notified_via], 'ok') + ` <span class="small muted num">${dt16(x.notified_at)}</span>` : '—';
  const d = modal(tr('إشعار كل عضو'), `<p class="small muted" style="margin-top:0">${esc(tr('يُرسل الإشعار من جوالك أو من برنامج بريد المنشأة، ووعد يسجل من أُبلغ ومتى وبأي طريقة. العضو المرتبط بحساب يصله أيضا في الجرس وعلى الجوال.'))}</p>
    ${tbl([{ t: 'العضو', h: x => esc(uN(x.name)) + `<div class="small muted">${esc(tr(GM_ROLE[x.role] || ''))}${x.account ? ' · ' + esc(tr('له حساب')) : x.link ? ' · ' + esc(tr('رابط خاص')) : ''}</div>` },
      { t: 'الرد', h: x => x.rsvp ? bdg(GRSVP[x.rsvp], 'ok') : x.seen_at ? bdg('اطلع', 'wait') : '—' }, { t: 'أُبلغ', h: x => `<span data-nc="${x.id}">${cell(x)}</span>` },
      { t: '', h: x => `<span class="row" style="gap:4px;flex-wrap:wrap">${g27wa(x.phone) ? `<a class="btn sm" target="_blank" rel="noopener" data-nv="whatsapp" data-ni="${x.id}" href="https://wa.me/${g27wa(x.phone)}?text=${encodeURIComponent(msg(x))}">${esc(tr('واتساب'))}</a>` : ''}
          ${x.email ? `<a class="btn sm" data-nv="email" data-ni="${x.id}" href="mailto:${encodeURIComponent(x.email)}?subject=${encodeURIComponent(mt ? tr('دعوة اجتماع') : tr('قرار بانتظار تصويتك'))}&body=${encodeURIComponent(msg(x))}">${esc(tr('البريد'))}</a>` : ''}
          <button type="button" class="btn sm" data-nv="other" data-ni="${x.id}">${esc(tr('أُبلغ بطريقة أخرى'))}</button></span>` }], rows, { search: false })}
    <p class="small muted">${esc(tr('لا يظهر زر واتساب لعضو بلا رقم جوال في ملفه، ولا زر البريد لعضو بلا بريد.'))}</p>`, { wide: true });
  $$('[data-nv]', d).forEach(a => a.addEventListener('click', async () => { try { await db.rpc('gov_invite_notified', { p_invites: [a.dataset.ni], p_via: a.dataset.nv });
    const c = $(`[data-nc="${a.dataset.ni}"]`, d); if (c) c.innerHTML = bdg(G27_V[a.dataset.nv], 'ok'); } catch (e) { toast(e.message); } }));
}
async function govShareCall(mt) {
  let r; try { r = await db.rpc('gov_share_notice_list', { p_meeting: mt }); } catch (e) { return toast(e.message); }
  const [[m], items, co] = await Promise.all([db.get('gov_meetings', { id: 'eq.' + mt, select: 'no,at,place,body_id' }), db.get('gov_agenda_items', { meeting_id: 'eq.' + mt, order: 'seq', select: 'seq,title' }).catch(() => []), Promise.resolve(S.company || {})]);
  const text = h => `${tr('السادة')} ${h.name}\n${tr('يسر مجلس الإدارة دعوتكم لحضور اجتماع الجمعية العامة يوم')} ${atLocal(m.at).replace('T', ' ')}${m.place ? ' ' + tr('في') + ' ' + m.place : ''}.\n${tr('عدد أسهمكم في سجل المساهمين')}: ${h.shares}\n${items.length ? tr('جدول الأعمال') + ':\n' + items.map(i => i.seq + '. ' + i.title).join('\n') : ''}`;
  const last = h => h.notices.length ? h.notices.map(n => bdg(G27_V[n.via], 'ok') + ` <span class="small muted num">${fdate(n.at)}</span>`).join(' ') : '—';
  const d = modal(tr('دعوة المساهمين للجمعية'), `<p class="small muted" style="margin-top:0">${esc(tr('المساهمون في السجل بتاريخ الاجتماع وأسهمهم. طريقة الدعوة ومدتها من نظام المنشأة الأساس ونظام الشركات (للتحقق)، ووعد يسجل من دُعي ومتى وكيف.'))}</p>
    ${tbl([{ t: '', h: h => `<input type="checkbox" data-hc="${h.id}" style="width:auto" aria-label="${esc(tr('اختيار'))}">` }, { t: 'المساهم', h: h => esc(uN(h.name)) + `<div class="small muted num">${esc(h.no || '')}</div>` }, { t: 'الأسهم', r: 1, h: h => `${h.shares} <span class="small muted">(${+h.pct}%)</span>` },
      { t: 'دُعي', h: h => `<span data-hn="${h.id}">${last(h)}</span>` },
      { t: '', h: h => `<span class="row" style="gap:4px">${g27wa(h.phone) ? `<a class="btn sm" target="_blank" rel="noopener" data-sv="whatsapp" data-si="${h.id}" href="https://wa.me/${g27wa(h.phone)}?text=${encodeURIComponent(text(h))}">${esc(tr('واتساب'))}</a>` : ''}${h.email ? `<a class="btn sm" data-sv="email" data-si="${h.id}" href="mailto:${encodeURIComponent(h.email)}?subject=${encodeURIComponent(tr('دعوة لحضور الجمعية العامة'))}&body=${encodeURIComponent(text(h))}">${esc(tr('البريد'))}</a>` : ''}</span>` }], r.rows, { search: false, empty: 'لا يوجد مساهمون في السجل' })}
    <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:8px"><select id="scv" style="width:auto" aria-label="${esc(tr('طريقة الإشعار'))}">${['print', 'registered', 'other'].map(k => opt(k, tr(G27_V[k]), 'print')).join('')}</select>${grcBtn('scm', 'تسجيل الدعوة للمحددين')}${grcBtn('scp', 'طباعة الدعوات للمحددين', 1)}</div>`, { wide: true });
  const mark = async (ids, via) => { await db.rpc('gov_share_notice', { p_meeting: mt, p_holders: ids, p_via: via }); ids.forEach(i => { const c = $(`[data-hn="${i}"]`, d); if (c) c.innerHTML = bdg(G27_V[via], 'ok'); }); };
  const picked = () => $$('[data-hc]', d).filter(x => x.checked).map(x => x.dataset.hc);
  $$('[data-sv]', d).forEach(a => a.addEventListener('click', () => mark([a.dataset.si], a.dataset.sv).catch(e => toast(e.message))));
  $('#scm', d).onclick = () => { const ids = picked(); if (!ids.length) return toast(tr('اختر المساهمين')); busy($('#scm', d), () => mark(ids, $('#scv', d).value).catch(e => toast(e.message))); };
  $('#scp', d).onclick = () => { const ids = picked(); if (!ids.length) return toast(tr('اختر المساهمين'));
    const el = document.createElement('div'); el.innerHTML = r.rows.filter(h => ids.includes(h.id)).map(h => `<div style="page-break-after:always"><h2>${esc(uN(co.name) || '')}</h2><h3>${esc(tr('دعوة لحضور الجمعية العامة'))} <span class="num">${esc(m.no)}</span></h3>
      <p style="white-space:pre-wrap">${esc(text(h))}</p>${h.address ? `<p class="small">${esc(tr('العنوان'))}: ${esc(uT(h.address))}</p>` : ''}<p class="small">${esc(tr('أمانة المجلس'))}</p></div>`).join('');
    exportMenu(el, tr('دعوات الجمعية') + ' ' + m.no); };
}

/* ---------- the independence review of a member ---------- */
async function govIndepDlg(id, name) {
  const y = new Date().getFullYear(), [rv, res] = await Promise.all([db.get('gov_indep_reviews', { member_id: 'eq.' + id, order: 'year.desc', limit: 1 }).catch(() => []),
    db.get('gov_resolutions', { company_id: 'eq.' + S.cid, select: 'id,no,text', order: 'created_at.desc', limit: 200 }).catch(() => [])]);
  const last = rv[0], qs = last && last.answers.length ? last.answers.map(a => a.q) : INDEP_Q;
  dlg(tr('تقييم الاستقلالية السنوي') + ' — ' + name, `<p class="small muted" style="margin-top:0">${esc(tr('أي إجابة بنعم تعني أن العضو غير مستقل. للشركات المدرجة: عوارض الاستقلال في لائحة حوكمة الشركات الصادرة عن هيئة السوق المالية؛ طابق الأسئلة مع النص الرسمي (للتحقق). العضو لا يقيّم نفسه.'))}</p>
    <div class="fg">${field('السنة', inp('y', y, 'type="number" min="2000" max="' + (y + 1) + '" required'))}${field('قرار المجلس (اختياري)', `<select name="res">${none(last ? last.resolution_id || '' : '')}${res.map(r => opt(r.id, r.no + ' ' + uT(r.text.slice(0, 60)), last ? last.resolution_id || '' : '')).join('')}</select>`)}</div>
    ${qs.map((q, i) => `<div class="row" style="justify-content:space-between;gap:8px;border-bottom:1px solid var(--line);padding:6px 0"><span class="small" style="flex:1">${esc(tr(q))}<input type="hidden" name="q_${i}" value="${esc(q)}"></span>
      <select name="a_${i}" style="width:auto" aria-label="${esc(tr('الإجابة'))}">${opt('no', tr('لا'), '')}${opt('yes', tr('نعم'), '')}</select><input name="n_${i}" maxlength="500" placeholder="${esc(tr('ملاحظة'))}" style="width:180px"></div>`).join('')}
    <div class="fg">${field('أسئلة إضافية (سؤال في كل سطر، تُجاب بلا)', '<textarea name="extra" rows="2" maxlength="2000"></textarea>', 'wide')}${field('ملاحظات', '<textarea name="notes" rows="2" maxlength="2000"></textarea>', 'wide')}</div>`,
  async f => { const ans = qs.map((q, i) => ({ q, yes: f['a_' + i] === 'yes', note: f['n_' + i] || null })).concat(String(f.extra || '').split('\n').map(x => x.trim()).filter(x => x.length >= 3).map(q => ({ q, yes: false })));
    const r = await db.rpc('gov_indep_save', { p_member: id, p_year: +f.y, p_answers: ans, p_notes: blank(f.notes), p_resolution: blank(f.res) });
    toast(tr(r.independent ? 'مستقل' : 'غير مستقل') + (r.mismatch ? ' · ' + tr('ملفه يصنفه مستقلا: عدّل التصنيف') : '')); }, { wide: true });
}

/* ---------- the extra tabs of #/gov ---------- */
async function gov27Tab(tab, box) {
  const w = govW(), on = (s, f) => { const x = $(s, box); if (x) x.onclick = f; };
  if (tab === 'register') {
    const y = new Date().getFullYear(), from = y + '-01-01', to = today();
    const [reg, st] = await Promise.all([db.rpc('gov_member_register', { p_company: S.cid }), db.rpc('gov_attendance_stats', { p_company: S.cid, p_from: from, p_to: to })]);
    box.innerHTML = grcCard('g27r', 'سجل أعضاء المجالس واللجان', grcBtn('g27rp', 'تصدير وطباعة'), `<div id="g27rt">${tbl([{ t: 'العضو', h: x => `<b>${esc(uN(x.name))}</b><div class="small muted">${esc(uT(x.body))} · ${lab(GM_ROLE, x.role)}</div>` },
        { t: 'التصنيف', h: x => x.category ? lab(G27_CAT, x.category) : '—' }, { t: 'المؤهلات والخبرات', h: x => `<div class="small" style="max-width:260px;white-space:pre-wrap">${esc([x.qualifications, x.experience].filter(Boolean).join('\n'))}</div>` },
        { t: 'عضويات أخرى', h: x => `<div class="small" style="max-width:200px;white-space:pre-wrap">${esc(x.other_boards || '')}</div>` },
        { t: 'التعيين', h: x => `<div class="small">${esc(x.appointed_by || '')}${x.appointed_on ? ' · ' + fdate(x.appointed_on) : ''}${x.appointment_no ? ` · <span class="num">${esc(x.appointment_no)}</span>` : ''}</div>` },
        { t: 'الاستقلالية', h: x => x.review ? bdg(x.review.independent ? 'مستقل' : 'غير مستقل', x.review.independent ? 'ok' : 'bad') + ` <span class="small muted num">${x.review.year}</span>` + (x.category === 'independent' && !x.reviewed_this_year ? ' ' + bdg('لم يُقيّم هذه السنة', 'wait') : '') : x.category === 'independent' ? bdg('لم يُقيّم', 'wait') : '—' },
        { t: 'الحضور هذه السنة', h: x => x.att && x.att.meetings ? `<span class="num">${x.att.attended} / ${x.att.meetings}</span>` : '—' },
        { t: '', h: x => w ? `<button type="button" class="btn sm" data-gir="${x.id}" data-gin="${esc(x.name)}">${esc(tr('تقييم الاستقلالية'))}</button>` : '' }], reg.rows, { empty: 'لا يوجد أعضاء' })}</div>
        <p class="small muted">${esc(tr('التصنيف والمؤهلات والتعيين من ملف العضو في «المجالس واللجان».'))}</p>`)
      + grcCard('g27a', 'سجل الحضور ونسبته لكل عضو', `<div class="row" style="gap:6px;flex-wrap:wrap"><input type="date" id="g27f" value="${esc(from)}" style="width:auto" aria-label="${esc(tr('من'))}"><input type="date" id="g27t" value="${esc(to)}" style="width:auto" aria-label="${esc(tr('إلى'))}">${grcBtn('g27ag', 'عرض')}${grcBtn('g27ap', 'تصدير وطباعة')}</div>`, `<div id="g27at"></div>
        <p class="small muted">${esc(tr('النسبة = الحضور شخصيا أو عن بعد ÷ الاجتماعات المنعقدة أثناء عضويته. الحضور بالإنابة يظهر في عمود مستقل وفي «مع الإنابة».'))}</p>`);
    const drawA = s => { $('#g27at', box).innerHTML = tbl([{ t: 'العضو', h: x => `<b>${esc(uN(x.name))}</b><div class="small muted">${esc(uT(x.body))} · ${lab(GM_ROLE, x.role)}</div>` }, { t: 'الاجتماعات', r: 1, h: x => String(x.meetings) },
      { t: 'حاضر', r: 1, h: x => String(x.present) }, { t: 'عن بعد', r: 1, h: x => String(x.remote) }, { t: 'بالإنابة', r: 1, h: x => String(x.proxy) }, { t: 'معتذر', r: 1, h: x => String(x.excused) }, { t: 'غائب', r: 1, h: x => String(x.absent) },
      { t: 'لم يُسجل', r: 1, h: x => String(x.unrecorded) }, { t: 'النسبة', r: 1, h: x => g27pct(x.rate) }, { t: 'مع الإنابة', r: 1, h: x => g27pct(x.rep_rate) }], s.rows, { empty: 'لا توجد اجتماعات منعقدة في الفترة' }); };
    drawA(st);
    on('#g27ag', () => busy($('#g27ag', box), async () => { try { drawA(await db.rpc('gov_attendance_stats', { p_company: S.cid, p_from: $('#g27f', box).value, p_to: $('#g27t', box).value })); } catch (e) { toast(e.message); } }));
    on('#g27rp', () => exportMenu($('#g27rt', box).cloneNode(true), tr('سجل أعضاء المجالس واللجان')));
    on('#g27ap', () => exportMenu($('#g27at', box).cloneNode(true), tr('سجل الحضور') + ' ' + $('#g27f', box).value + ' – ' + $('#g27t', box).value));
    $$('[data-gir]', box).forEach(b => b.onclick = () => govIndepDlg(b.dataset.gir, b.dataset.gin));
    return;
  }
  if (tab === 'remun') return gov27Remun(box, w);
  if (tab === 'annual') return gov27Annual(box);
  if (tab === 'insiders') return gov27Insiders(box, w);
}

async function gov27Remun(box, w) {
  const [bodies, rules, runs, rsl] = await Promise.all([db.get('gov_bodies', { company_id: 'eq.' + S.cid, active: 'is.true', order: 'kind,name' }), db.get('gov_remun_rules', { company_id: 'eq.' + S.cid }).catch(() => []),
    db.rpc('gov_remun_list', { p_company: S.cid }), db.get('gov_resolutions', { company_id: 'eq.' + S.cid, select: 'id,no,text,outcome', order: 'created_at.desc', limit: 200 }).catch(() => [])]);
  const ru = id => rules.find(r => r.body_id === id);
  box.innerHTML = grcCard('g27m', 'المكافآت والبدلات لكل مجلس أو لجنة', '', tbl([{ t: 'المجلس أو اللجنة', h: b => `<b>${esc(uN(b.name))}</b>` }, { t: 'المكافأة السنوية للعضو', r: 1, h: b => ru(b.id) ? money(ru(b.id).annual_fee) : '—' },
      { t: 'بدل حضور الاجتماع', r: 1, h: b => ru(b.id) ? money(ru(b.id).meeting_fee) : '—' }, { t: 'يُحتسب', h: b => ru(b.id) ? esc([tr('حضوري'), ru(b.id).count_remote ? tr('عن بعد') : '', ru(b.id).count_proxy ? tr('بالإنابة') : ''].filter(Boolean).join('، ')) : '—' },
      { t: 'الحد الأعلى للعضو في المسير', r: 1, h: b => ru(b.id) && ru(b.id).member_cap ? money(ru(b.id).member_cap) : '—' }, { t: 'المرجع', h: b => esc((ru(b.id) || {}).basis || '') }], bodies, { onRow: w, empty: 'أضف المجالس واللجان أولا' })
      + `<p class="small muted">${esc(tr('المبالغ وحدودها من نظام المنشأة الأساس وقرار الجمعية العامة، وللشركات المدرجة لائحة حوكمة الشركات (للتحقق). وعد لا يفترض مبلغا. أمين السر والمراقب لا تُحتسب لهما مكافأة، ومن عُلّم في ملفه «لا يُصرف له» يُستثنى.'))}</p>`)
    + grcCard('g27n', 'مسيرات مكافآت الأعضاء', w ? grcBtn('g27nn', '+ مسير', 1) : '', tbl([{ t: 'المسير', h: r => `<span class="num">${esc(r.no)}</span><div class="small muted num">${esc(r.from)} – ${esc(r.to)}</div>` }, { t: 'الإجمالي', r: 1, h: r => money(r.total) },
      { t: 'الحالة', h: r => bdg(...G27_RUN[r.status]) + (r.res ? ` <span class="small muted num">${esc(r.res)}</span>` : '') }, { t: 'أعده', h: r => esc(r.prepared || '') }, { t: 'اعتمده', h: r => esc(r.approved || '—') }, { t: 'رحّله', h: r => esc(r.posted || '—') }], runs, { onRow: true, empty: 'لا توجد مسيرات' })
      + `<p class="small muted">${esc(tr('يعد أمين السر المسير من سجل الحضور، ويعتمده مالك المنشأة (غير من أعده)، ثم ترحّله المالية قيدا: مدين مكافآت وبدلات أعضاء المجالس واللجان، دائن مكافآت مستحقة، ويُصرف بسند صرف.'))}</p>`);
  if (w) bindRows($('#g27m', box), bodies, b => { const x = ru(b.id) || {}; dlg(uN(b.name), `<div class="fg">${field('المكافأة السنوية للعضو', inp('af', x.annual_fee != null ? +x.annual_fee : 0, 'type="number" min="0" step="0.01"'))}${field('بدل حضور الاجتماع', inp('mf', x.meeting_fee != null ? +x.meeting_fee : 0, 'type="number" min="0" step="0.01"'))}
      ${field('الحد الأعلى للعضو في المسير', inp('cap', x.member_cap != null ? +x.member_cap : '', 'type="number" min="0.01" step="0.01"'))}${field('المرجع (قرار الجمعية أو المادة من النظام الأساس)', inp('bs', x.basis || '', 'maxlength="500"'), 'wide')}
      <label class="row small" style="gap:8px"><input type="checkbox" name="cr" style="width:auto" ${x.count_remote !== false ? 'checked' : ''}> ${esc(tr('يُحتسب الحضور عن بعد'))}</label><label class="row small" style="gap:8px"><input type="checkbox" name="cp" style="width:auto" ${x.count_proxy ? 'checked' : ''}> ${esc(tr('يُحتسب الحضور بالإنابة'))}</label></div>
      <p class="small muted">${esc(tr('المكافأة السنوية تُحسب بنسبة أيام العضوية في فترة المسير.'))}</p>`,
    async f => { await db.rpc('gov_remun_rule_set', { p_body: b.id, p: { annual_fee: f.af, meeting_fee: f.mf, member_cap: f.cap, basis: f.bs, count_remote: !!f.cr, count_proxy: !!f.cp } }); }); });
  on27(box, '#g27nn', () => dlg(tr('مسير مكافآت جديد'), `<div class="fg">${field('من', inp('f', new Date().getFullYear() + '-01-01', 'type="date" required'))}${field('إلى', inp('t', today(), 'type="date" required'))}${field('ملاحظة', inp('n', '', 'maxlength="1000"'), 'wide')}</div>`,
    async f => { await db.rpc('gov_remun_prepare', { p_company: S.cid, p_from: f.f, p_to: f.t, p_note: blank(f.n) }); }, { ok: tr('إعداد المسير') }));
  bindRows($('#g27n', box), runs, r => remunRunDlg(r, w, rsl.filter(x => (x.outcome || 'approved') === 'approved')));
}
const on27 = (box, s, f) => { const x = $(s, box); if (x) x.onclick = f; };
function remunRunDlg(r, w, rsl) {
  const own = has('owner'), d = modal(r.no, `<div id="rrd"><h2>${esc(tr('مسير مكافآت أعضاء المجالس واللجان'))} <span class="num">${esc(r.no)}</span></h2><p class="small">${esc(tr('الفترة'))} <span class="num">${esc(r.from)} – ${esc(r.to)}</span> · ${bdg(...G27_RUN[r.status])}${r.note ? ' · ' + esc(uN(r.note)) : ''}</p>
    ${tbl([{ t: 'العضو', h: l => `<b>${esc(l.member)}</b><div class="small muted">${esc(uT(l.body))}</div>` }, { t: 'اجتماعات', r: 1, h: l => String(l.meetings) }, { t: 'البدلات', r: 1, h: l => money(l.meeting_amt) }, { t: 'أيام العضوية', r: 1, h: l => String(l.days) },
      { t: 'المكافأة', r: 1, h: l => money(l.fixed_amt) }, { t: 'تجاوز الحد', r: 1, h: l => +l.capped ? money(-l.capped) : '—' }, { t: 'تعديل', r: 1, h: l => +l.adjust ? money(l.adjust) + (l.note ? `<div class="small muted">${esc(uN(l.note))}</div>` : '') : '—' }, { t: 'المستحق', r: 1, h: l => `<b>${money(l.total)}</b>` }], r.lines, { onRow: w && r.status === 'draft', search: false, empty: 'لا يوجد مستحق' })}
    <p><b>${esc(tr('الإجمالي'))}: ${money(r.total)}</b></p><p class="small">${esc(tr('أعده'))}: ${esc(r.prepared || '')}${r.approved ? ' · ' + esc(tr('اعتمده')) + ': ' + esc(r.approved) : ''}${r.res ? ` · ${esc(tr('القرار'))} <span class="num">${esc(r.res)}</span>` : ''}${r.posted ? ' · ' + esc(tr('رحّله')) + ': ' + esc(r.posted) + ' <span class="num">' + esc(r.posted_on || '') + '</span>' : ''}</p>${r.cancel_reason ? `<p class="small">${bdg('ملغى')} ${esc(r.cancel_reason)}</p>` : ''}</div>
    <div class="row" style="gap:6px;flex-wrap:wrap">${r.status === 'draft' && own && !r.mine ? `<select id="rrr" style="width:auto" aria-label="${esc(tr('القرار'))}"><option value="">${esc(tr('قرار المجلس أو الجمعية (اختياري)'))}</option>${rsl.map(x => opt(x.id, x.no + ' ' + uT(x.text.slice(0, 50)))).join('')}</select>${grcBtn('rra', 'اعتماد المسير', 1)}` : ''}
      ${r.status === 'draft' && own && r.mine ? `<select id="rrr" style="width:auto" aria-label="${esc(tr('القرار'))}"><option value="">${esc(tr('اختر قرار المجلس أو الجمعية'))}</option>${rsl.map(x => opt(x.id, x.no + ' ' + uT(x.text.slice(0, 50)))).join('')}</select>${grcBtn('rra', 'اعتماد بقرار المجلس', 1)}` : ''}
      ${(r.status === 'draft' && w) || (r.status === 'approved' && own) ? grcBtn('rrx', 'إلغاء المسير') : ''}${grcBtn('rrp', 'طباعة وتصدير')}</div>`, { wide: true });
  $('#rrp', d).onclick = () => exportMenu($('#rrd', d).cloneNode(true), tr('مسير مكافآت') + ' ' + r.no);
  if ($('#rra', d)) $('#rra', d).onclick = () => busy($('#rra', d), async () => { try { await db.rpc('gov_remun_approve', { p_run: r.id, p_resolution: blank($('#rrr', d).value) }); toast(tr('اعتُمد المسير')); d.close(); route(); } catch (e) { toast(e.message); } });
  if ($('#rrx', d)) $('#rrx', d).onclick = () => { const why = prompt(tr('سبب الإلغاء')); if (!why) return; busy($('#rrx', d), async () => { try { await db.rpc('gov_remun_cancel', { p_run: r.id, p_reason: why }); d.close(); route(); } catch (e) { toast(e.message); } }); };
  if (w && r.status === 'draft') bindRows(d, r.lines, l => { d.close(); dlg(l.member, `<div class="fg">${field('تعديل بالزيادة أو النقص', inp('a', +l.adjust || 0, 'type="number" step="0.01"'))}${field('السبب', inp('n', l.note || '', 'maxlength="500"'), 'wide')}</div>`,
    async f => { await db.rpc('gov_remun_line_set', { p_line: l.id, p_adjust: +f.a || 0, p_note: blank(f.n) }); }); });
}
// finance: the approved runs to post (Dr expense / Cr payable)
VIEWS['#/boardpay'] = async page => {
  let runs; try { runs = await db.rpc('gov_remun_list', { p_company: S.cid }); } catch (e) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة للمالية: ترحيل مكافآت أعضاء المجالس المعتمدة.'))}</div>`; return; }
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مكافآت أعضاء المجالس واللجان'))}</h1><div class="muted">${esc(tr('المسيرات التي اعتمدها المالك، للترحيل ثم الصرف بسند صرف.'))}</div></div></div>
    <div class="card" id="bpl">${tbl([{ t: 'المسير', h: r => `<span class="num">${esc(r.no)}</span><div class="small muted num">${esc(r.from)} – ${esc(r.to)}</div>` }, { t: 'الإجمالي', r: 1, h: r => money(r.total) }, { t: 'الحالة', h: r => bdg(...G27_RUN[r.status]) },
      { t: 'اعتمده', h: r => esc(r.approved || '') }, { t: '', h: r => r.status === 'approved' && can('jepost') ? `<button type="button" class="btn sm pri" data-bpp="${r.id}">${esc(tr('ترحيل'))}</button>` : r.posted_on ? `<span class="small num">${esc(r.posted_on)}</span>` : '' }], runs, { onRow: true, empty: 'لا توجد مسيرات معتمدة' })}</div>`;
  bindRows($('#bpl', page), runs, r => remunRunDlg(r, false, []));
  $$('[data-bpp]', page).forEach(b => b.onclick = ev => { ev.stopPropagation(); dlg(tr('ترحيل المسير'), `<div class="fg">${field('تاريخ القيد', inp('d', today(), 'type="date" required'))}${field('حساب المصروف', inp('e', '5580', 'maxlength="20" dir="ltr"'))}${field('حساب الالتزام', inp('p', '2340', 'maxlength="20" dir="ltr"'))}</div>
      <p class="small muted">${esc(tr('يُنشأ الحسابان 5580 و2340 تلقائيا إن لم يكونا في دليل الحسابات. يرحّله شخص غير من أعده أو اعتمده.'))}</p>`, async f => { await db.rpc('gov_remun_post', { p_run: b.dataset.bpp, p: { date: f.d, exp: f.e.trim(), pay: f.p.trim() } }); toast(tr('رُحّل القيد')); }, { ok: tr('ترحيل') }); });
};

/* ---------- the board's annual report and governance report ---------- */
async function gov27Annual(box) {
  const y0 = new Date().getFullYear(), sel = `<select id="g27y" style="width:auto" aria-label="${esc(tr('السنة'))}">${[0, 1, 2, 3].map(i => opt(y0 - i, String(y0 - i), y0 - (new Date().getMonth() < 3 ? 1 : 0))).join('')}</select>`;
  box.innerHTML = grcCard('g27y0', 'التقرير السنوي لمجلس الإدارة وتقرير الحوكمة', `<div class="row" style="gap:6px">${sel}${grcBtn('g27yp', 'تصدير وطباعة', 1)}</div>`, `<p class="small muted" style="margin-top:0">${esc(tr('يُجمع من سجلات وعد: التشكيل والتصنيف، الاجتماعات وحضور كل عضو، القرارات، المكافآت، الإفصاحات والأطراف ذات العلاقة، التقييم والاستقلالية، والخطة الاستراتيجية. أضف ما ينقص (مثل نتائج الأعمال والمخاطر) في ملف Word بعد التصدير. للشركات المدرجة: محتوى تقرير المجلس في لائحة حوكمة الشركات (للتحقق).'))}</p><div id="g27yr"></div>`);
  const draw = async () => { const yv = +$('#g27y', box).value, el = $('#g27yr', box); el.innerHTML = `<div class="muted">${esc(tr('جاري التحميل…'))}</div>`;
    let r; try { r = await db.rpc('gov_annual_report', { p_company: S.cid, p_year: yv }); } catch (e) { el.innerHTML = `<div class="err">${esc(e.message)}</div>`; return; }
    const st = { present: 'ح', remote: 'ب', proxy: 'ن', excused: 'ع', absent: 'غ' }, rs = r.resolutions || {}, rm = r.remuneration || {}, ds = r.disclosures || {}, ix = r.independence || {};
    let no = 0; const top = tierOn('enterprise'), sec = (t, b) => `<h3>${++no}. ${esc(tr(t))}</h3>${b}`;   // 0359: numbered as printed; pay and strategy only on «مؤسسات»
    el.innerHTML = `<h2>${esc(r.company)} — ${esc(tr('تقرير مجلس الإدارة وتقرير الحوكمة'))} <span class="num">${r.year}</span></h2>`
      + sec('تشكيل المجالس واللجان وتصنيف الأعضاء', r.bodies.map(b => `<h4>${esc(uN(b.name))} <span class="small muted">${lab(GB_KIND, b.kind)}${b.term_from ? ` · <span class="num">${esc(b.term_from)} – ${esc(b.term_to || '')}</span>` : ''}</span></h4>
          ${tbl([{ t: 'العضو', h: m => esc(uN(m.name)) }, { t: 'الصفة', h: m => lab(GM_ROLE, m.role) }, { t: 'التصنيف', h: m => m.category ? lab(G27_CAT, m.category) : '—' }, { t: 'الاستقلالية', h: m => m.independent == null ? '—' : esc(tr(m.independent ? 'مستقل' : 'غير مستقل')) }, { t: 'عضويات أخرى', h: m => `<span class="small">${esc(m.other_boards || '')}</span>` }], b.members, { search: false, page: false, empty: 'لا يوجد أعضاء' })}`).join(''))
      + sec('الاجتماعات وسجل حضور كل عضو', r.bodies.filter(b => b.meetings.length).map(b => `<h4>${esc(uN(b.name))} — <span class="num">${b.meetings.length}</span> ${esc(tr('اجتماعات'))}</h4><div class="tw"><table><thead><tr><th>${esc(tr('العضو'))}</th>${b.meetings.map(m => `<th class="num">${esc(saT(m.at).slice(0, 10))}</th>`).join('')}<th>${esc(tr('النسبة'))}</th></tr></thead><tbody>
          ${b.members.filter(m => m.meetings).map(m => `<tr><td>${esc(uN(m.name))}</td>${b.meetings.map(x => `<td class="num">${m.cells[x.id] ? esc(tr(st[m.cells[x.id]])) : '—'}</td>`).join('')}<td>${g27pct(m.rate)}</td></tr>`).join('')}</tbody></table></div>`).join('')
          + `<p class="small muted">${esc(tr('ح حاضر · ب عن بعد · ن بالإنابة · ع معتذر · غ غائب'))}</p>` || `<p class="muted">${esc(tr('لا توجد اجتماعات منعقدة'))}</p>`)
      + sec('القرارات', `<p>${esc(tr('مجموع القرارات'))} <b class="num">${rs.total || 0}</b> · ${esc(tr('مُقرّ'))} <b class="num">${rs.approved || 0}</b> · ${esc(tr('مرفوض'))} <b class="num">${rs.rejected || 0}</b> · ${esc(tr('مؤجل'))} <b class="num">${rs.postponed || 0}</b> · ${esc(tr('بالتمرير'))} <b class="num">${rs.circular || 0}</b> · ${esc(tr('منفّذ'))} <b class="num">${rs.done || 0}</b> · ${esc(tr('قيد التنفيذ'))} <b class="num">${rs.open || 0}</b> · ${esc(tr('متأخر'))} <b class="num">${rs.late || 0}</b></p>`)
      + (!top ? '' : sec('مكافآت الأعضاء وبدلات الحضور', `<p>${esc(tr('الإجمالي المعتمد'))} <b>${money(rm.total || 0)}</b></p>` + tbl([{ t: 'العضو', h: m => esc(uN(m.name)) }, { t: 'المجلس أو اللجنة', h: m => esc(uT(m.body)) }, { t: 'المبلغ', r: 1, h: m => money(m.remun) }], [].concat(...r.bodies.map(b => b.members.filter(m => +m.remun).map(m => Object.assign({ body: b.name }, m)))), { search: false, page: false, empty: 'لا توجد مكافآت معتمدة' })))
      + sec('الإفصاحات وتعارض المصالح والأطراف ذات العلاقة', `<p>${esc(tr('قدّم الإفصاح'))} <b class="num">${ds.filed || 0}</b> ${esc(tr('من'))} <b class="num">${ds.members || 0}</b> · ${esc(tr('أفصح عن مصلحة'))} <b class="num">${ds.conflicts || 0}</b> · ${esc(tr('معاملات مع أطراف ذات علاقة'))} <b class="num">${(r.rpt || {}).count || 0}</b> (${money((r.rpt || {}).amount || 0)}) · ${esc(tr('بانتظار الموافقة'))} <b class="num">${(r.rpt || {}).pending || 0}</b></p>`)
      + sec('تقييم المجلس واستقلالية الأعضاء', `<p>${r.evaluations.map(e => esc(uT(e.body)) + ': ' + esc(tr(e.status === 'closed' ? 'اكتمل التقييم' : 'التقييم مفتوح'))).join(' · ') || esc(tr('لم يُجر تقييم هذه السنة'))}</p><p>${esc(tr('قُيّمت استقلالية'))} <b class="num">${ix.reviewed || 0}</b> ${esc(tr('أعضاء'))}، ${esc(tr('منهم مستقلون'))} <b class="num">${ix.independent || 0}</b></p>`)
      + (r.listed ? sec('المطلعون وفترات الحظر', `<p>${esc(tr('المطلعون'))} <b class="num">${(r.insiders || {}).count || 0}</b> · ${esc(tr('أقروا بالإشعار'))} <b class="num">${(r.insiders || {}).acknowledged || 0}</b></p>${(r.blackouts || []).map(b => `<div class="small">${esc(uT(b.title))} <span class="num">${esc(b.from)} – ${esc(b.to)}</span></div>`).join('')}`) : '')
      + (!top ? '' : sec('الخطة الاستراتيجية', r.strategy.map(p => `<p><b>${esc(uT(p.title))}</b> <span class="num">${esc(p.from)} – ${esc(p.to)}</span>${p.res ? ` · ${esc(tr('القرار'))} <span class="num">${esc(p.res)}</span>` : ''}<br>${esc(tr('المبادرات'))} <b class="num">${p.initiatives}</b> · ${esc(tr('منجزة'))} <b class="num">${p.done}</b> · ${esc(tr('متأخرة'))} <b class="num">${p.late}</b> · ${esc(tr('الميزانية'))} ${money(p.budget)}</p>`).join('') || `<p class="muted">${esc(tr('لا توجد خطة معتمدة تغطي السنة'))}</p>`)); };
  $('#g27y', box).onchange = draw; on27(box, '#g27yp', () => exportMenu($('#g27yr', box).cloneNode(true), tr('تقرير مجلس الإدارة') + ' ' + $('#g27y', box).value)); draw();
}

/* ---------- insiders and blackout periods ---------- */
async function gov27Insiders(box, w) {
  const [ins, bl, gs, em, mem] = await Promise.all([db.get('gov_insiders', { company_id: 'eq.' + S.cid, order: 'removed_on.nullsfirst,name' }), db.get('gov_blackouts', { company_id: 'eq.' + S.cid, order: 'from_on.desc' }),
    db.get('grc_settings', { company_id: 'eq.' + S.cid, select: 'listed' }).catch(() => []), namesMap(), db.get('gov_members', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => [])]);
  const listed = gs[0] && gs[0].listed, td = today(), act = Object.values(em).filter(e => onJob(e));
  box.innerHTML = (listed ? '' : `<div class="note" style="margin-bottom:12px">${esc(tr('قائمة المطلعين وفترات الحظر للشركات المدرجة. فعّل «شركة مدرجة» من إعدادات الحوكمة والمخاطر إن كانت منشأتك مدرجة؛ يمكنك استعمالها اختياريا.'))}</div>`)
    + grcCard('g27i', 'قائمة المطلعين', `<div class="row" style="gap:6px">${w ? grcBtn('g27in', '+ مطلع', 1) : ''}${grcBtn('g27ip', 'تصدير وطباعة')}</div>`, `<div id="g27it">${tbl([{ t: 'الاسم', h: x => `<b>${esc(uN(x.name))}</b><div class="small muted">${lab(G27_INS, x.kind)}${x.id_no ? ' · <span class="num">' + esc(x.id_no) + '</span>' : ''}</div>` },
        { t: 'سبب الاطلاع', h: x => esc(uN(x.reason) || '') }, { t: 'من', h: x => fdate(x.added_on) }, { t: 'إلى', h: x => x.removed_on ? fdate(x.removed_on) : '—' }, { t: 'أُبلغ', h: x => x.informed_on ? fdate(x.informed_on) : '—' },
        { t: 'إقراره', h: x => x.ack_at ? bdg('أقر', 'ok') + ` <span class="small muted num">${fdate(x.ack_at)}</span>` : x.employee_id || x.member_id ? bdg('لم يقر', 'wait') : '—' }], ins, { onRow: w, empty: 'لا يوجد مطلعون' })}</div>
      <p class="small muted">${esc(tr('الموظف أو العضو المرتبط بحساب يرى إدراجه وفترات الحظر ويقر بها من «القرارات المكلّف بها»، ولا يرى القائمة. الإزالة بتاريخ «إلى» ولا يُحذف أحد. الالتزامات النظامية من لوائح هيئة السوق المالية (للتحقق).'))}</p>`)
    + grcCard('g27b', 'فترات الحظر', w ? grcBtn('g27bn', '+ فترة', 1) : '', tbl([{ t: 'الفترة', h: x => esc(uT(x.title)) + (x.note ? `<div class="small muted">${esc(uN(x.note))}</div>` : '') }, { t: 'من', h: x => fdate(x.from_on) }, { t: 'إلى', h: x => fdate(x.to_on) },
        { t: 'الحالة', h: x => !x.active ? bdg('ملغاة') : td >= x.from_on && td <= x.to_on ? bdg('سارية', 'bad') : td < x.from_on ? bdg('قادمة', 'wait') : bdg('انتهت') }], bl, { onRow: w, empty: 'لا توجد فترات حظر' }));
  const iF = x => grcForm('gov_insiders', 'مطلع', [['name', 'الاسم', 'text', { req: 1, max: 150 }], ['kind', 'الصفة', 'sel', { m: G27_INS, def: 'employee' }], ['employee_id', 'الموظف (إن كان موظفا)', 'opt', { m: () => Object.fromEntries(act.map(e => [e.id, e.full_name + ' (' + e.emp_no + ')'])) }],
      ['member_id', 'عضو المجلس أو اللجنة', 'opt', { m: () => Object.fromEntries(mem.map(g => [g.id, g.name])) }], ['id_no', 'رقم الهوية', 'text', { max: 40 }], ['phone', 'الجوال', 'text', { max: 40 }], ['reason', 'سبب الاطلاع (المعلومة أو المشروع)', 'text', { max: 500, wide: 1 }],
      ['added_on', 'تاريخ الإدراج', 'date', { req: 1, def: td }], ['informed_on', 'تاريخ إبلاغه', 'date'], ['removed_on', 'تاريخ الإزالة', 'date']], x);
  const bF = x => grcForm('gov_blackouts', 'فترة حظر', [['title', 'الوصف (مثل: قبل إعلان النتائج المالية)', 'text', { req: 1, wide: 1 }], ['from_on', 'من', 'date', { req: 1 }], ['to_on', 'إلى', 'date', { req: 1 }], ['note', 'ملاحظة', 'area', { max: 1000 }], ['active', 'سارية', 'chk', { def: true }]], x, { note: 'التواريخ من سياسة المنشأة ولوائح هيئة السوق المالية (للتحقق).' });
  on27(box, '#g27in', () => iF(null)); on27(box, '#g27bn', () => bF(null)); on27(box, '#g27ip', () => exportMenu($('#g27it', box).cloneNode(true), tr('قائمة المطلعين') + ' ' + td));
  if (w) { bindRows($('#g27i', box), ins, iF); bindRows($('#g27b', box), bl, bF); }
}

/* ---------- #/myres: the initiatives I own, my insider notice ---------- */
async function myInitCard(el) {
  if (!el || !S.cid) return;
  const [mi, ins] = await Promise.all([tierOn('enterprise') ? db.rpc('strat_my_initiatives', { p_company: S.cid }).catch(() => []) : [], db.rpc('gov_insider_mine', { p_company: S.cid }).catch(() => null)]);
  let h = '';
  if (ins && ins.entries.length) h += grcCard('mins', 'إدراجك في قائمة المطلعين', '', ins.entries.map(x => `<div class="row" style="justify-content:space-between;gap:8px;border-bottom:1px solid var(--line);padding:6px 0"><span>${lab(G27_INS, x.kind)}${x.reason ? ' · ' + esc(uN(x.reason)) : ''} · ${esc(tr('منذ'))} ${fdate(x.added_on)}</span>${x.ack_at ? bdg('أقررت', 'ok') : `<button type="button" class="btn sm pri" data-iak="${x.id}">${esc(tr('أقر بالعلم'))}</button>`}</div>`).join('')
    + (ins.blackouts.length ? `<h3>${esc(tr('فترات الحظر'))}</h3>` + ins.blackouts.map(b => `<div class="small">${b.now ? bdg('سارية', 'bad') : bdg('قادمة', 'wait')} ${esc(uT(b.title))} <span class="num">${esc(b.from)} – ${esc(b.to)}</span></div>`).join('') : '')
    + `<p class="small muted">${esc(tr('أثناء فترة الحظر لا تتداول أسهم المنشأة، ولا تفصح عن المعلومات الداخلية لأحد. راجع سياسة المنشأة وأمانة المجلس.'))}</p>`);
  if (mi.length) h += grcCard('mini', 'المبادرات الاستراتيجية المسندة إليك', '', tbl([{ t: 'المبادرة', h: x => `<span class="num">${esc(x.no)}</span> ${esc(uT(x.title))}<div class="small muted">${esc(x.objective || '')}</div>` }, { t: 'الموعد', h: x => fdate(x.end_on) + (x.late ? ' ' + bdg('متأخرة', 'bad') : '') },
      { t: 'الإنجاز', r: 1, h: x => `<span class="num">${x.progress}%</span>` }, { t: 'الحالة', h: x => lab(INI_ST, x.status) }, { t: '', h: x => x.status !== 'done' ? `<button type="button" class="btn sm" data-ipr="${x.id}">${esc(tr('تحديث الإنجاز'))}</button>` : '' }], mi, { search: false }));
  el.innerHTML = h;
  $$('[data-iak]', el).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('gov_insider_ack', { p_id: b.dataset.iak }); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } }));
  $$('[data-ipr]', el).forEach(b => b.onclick = () => { const x = mi.find(i => i.id === b.dataset.ipr); dlg(uT(x.title), `<div class="fg">${field('نسبة الإنجاز', inp('p', x.progress, 'type="number" min="0" max="100" required'))}${field('الحالة', `<select name="s">${['planned', 'active', 'on_hold', 'done'].map(k => opt(k, tr(INI_ST[k]), x.status)).join('')}</select>`)}${field('ما تم', `<textarea name="n" rows="3" maxlength="1000">${esc(x.progress_note || '')}</textarea>`, 'wide')}</div>`,
    async f => { await db.rpc('strat_init_progress', { p_id: x.id, p_progress: +f.p, p_note: blank(f.n), p_status: f.s }); }); });
}

/* ---------- the strategic plan (#/strategy) ---------- */
VIEWS['#/strategy'] = async (page, arg, q) => {
  if (!govR() && !has('owner')) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة للمالك وأمانة المجلس.'))}</div>`; return; }
  const plans = await db.get('strat_plans', { company_id: 'eq.' + S.cid, order: 'period_from.desc,version.desc' }).catch(() => []), w = stratW();
  const id = (q && q.get && q.get('id')) || ((plans.find(p => p.status !== 'archived') || plans[0]) || {}).id;
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الخطة الاستراتيجية'))}</h1><div class="muted">${esc(tr('الرؤية والرسالة والمحاور والأهداف الاستراتيجية، واعتمادها بقرار المجلس، والمبادرات بمالكها وميزانيتها ومشاريعها.'))}</div></div>
    <div class="row" style="gap:6px">${plans.length ? `<select id="spsel" style="width:auto" aria-label="${esc(tr('الخطة'))}">${plans.map(p => opt(p.id, uT(p.title) + ' · ' + tr(SP_ST[p.status][0]) + (p.version > 1 ? ' · ' + tr('الإصدار') + ' ' + p.version : ''), id)).join('')}</select>` : ''}${w ? grcBtn('spn', '+ خطة', 1) : ''}</div></div><div id="spb"></div>`;
  const planF = p => grcForm('strat_plans', 'خطة استراتيجية', [['title', 'اسم الخطة', 'text', { req: 1, wide: 1 }], ['period_from', 'من', 'date', { req: 1 }], ['period_to', 'إلى', 'date', { req: 1 }], ['vision', 'الرؤية', 'area', { max: 2000 }], ['mission', 'الرسالة', 'area', { max: 2000 }], ['values_text', 'القيم', 'area', { max: 3000 }]], p);
  if ($('#spn', page)) $('#spn', page).onclick = () => planF(null);
  if ($('#spsel', page)) $('#spsel', page).onchange = e => { location.hash = '#/strategy?id=' + e.target.value; };
  if (!id) { $('#spb', page).innerHTML = `<div class="note">${esc(tr('لا توجد خطة بعد. ابدأ بالرؤية والرسالة ثم المحاور والأهداف.'))}</div>`; return; }
  const [v, em, kp, ok, rs] = await Promise.all([db.rpc('strat_view', { p_plan: id }), namesMap().catch(() => ({})), db.get('kpi_lib', { company_id: 'eq.' + S.cid, active: 'is.true', select: 'id,name' }).catch(() => []),
    db.get('okr_objectives', { company_id: 'eq.' + S.cid, scope: 'eq.company', select: 'id,title,period' }).catch(() => []), db.get('gov_resolutions', { company_id: 'eq.' + S.cid, select: 'id,no,text,outcome', order: 'created_at.desc', limit: 200 }).catch(() => [])]);
  const p = v.plan, dr = w && p.status === 'draft', act = Object.values(em).filter(e => onJob(e)), box = $('#spb', page), ob = v.objectives, ini = v.initiatives;
  const iniCost = i => i.projects.reduce((s, x) => s + (+x.cost || 0), 0), budget = ini.filter(i => i.status !== 'cancelled').reduce((s, i) => s + (+i.budget || 0), 0), spent = ini.reduce((s, i) => s + iniCost(i), 0);
  const empO = () => Object.fromEntries(act.map(e => [e.id, e.full_name + ' (' + e.emp_no + ')']));
  box.innerHTML = `<div id="spdoc">` + grcCard('spp', p.title, `<div class="row" style="gap:6px;flex-wrap:wrap">${bdg(...SP_ST[p.status])}${p.version > 1 ? ` <span class="small muted">${esc(tr('الإصدار'))} <span class="num">${p.version}</span></span>` : ''}
      ${dr ? grcBtn('spe', 'تعديل') + grcBtn('sps', 'عرض للاعتماد', 1) : ''}${w && p.status === 'submitted' ? grcBtn('spr', 'إعادة للمسودة') + grcBtn('spa', 'تسجيل اعتماد المجلس', 1) : ''}${w && p.status === 'approved' ? grcBtn('spv', 'إصدار جديد') : ''}${grcBtn('spx', 'تصدير وطباعة')}</div>`,
      `<p class="small"><span class="num">${esc(p.no || '')}</span> · <span class="num">${esc(p.period_from)} – ${esc(p.period_to)}</span>${p.res ? ` · ${esc(tr('اعتُمدت بقرار'))} <span class="num">${esc(p.res)}</span> (${esc(uT(p.approved_name) || '')})` : ''}${p.submitted_name && p.status === 'submitted' ? ` · ${esc(tr('عرضها'))} ${esc(p.submitted_name)}` : ''}</p>
      ${p.return_note ? `<p class="small">${bdg('أُعيدت')} ${esc(p.return_note)}</p>` : ''}
      <div class="grid"><div><h3>${esc(tr('الرؤية'))}</h3><p style="white-space:pre-wrap">${esc(p.vision || '—')}</p></div><div><h3>${esc(tr('الرسالة'))}</h3><p style="white-space:pre-wrap">${esc(p.mission || '—')}</p></div>${p.values_text ? `<div><h3>${esc(tr('القيم'))}</h3><p style="white-space:pre-wrap">${esc(p.values_text)}</p></div>` : ''}</div>`)
    + grcCard('spo', 'المحاور والأهداف الاستراتيجية', dr ? grcBtn('sppn', '+ محور') + ' ' + (v.pillars.length ? grcBtn('spon', '+ هدف', 1) : '') : '', v.pillars.map(x => `<h3><span class="num">${x.seq}</span>. ${esc(uT(x.title))} ${dr ? `<button type="button" class="btn sm" data-ppe="${x.id}">${esc(tr('تعديل'))}</button>` : ''}</h3>${x.description ? `<p class="small muted">${esc(uT(x.description))}</p>` : ''}
      <div id="spo_${x.id}">${tbl([{ t: 'الهدف', h: o => `<span class="num">${x.seq}.${o.seq}</span> <b>${esc(uT(o.title))}</b>${o.target ? `<div class="small muted">${esc(tr('المستهدف'))}: ${esc(o.target)}</div>` : ''}` }, { t: 'المسؤول', h: o => esc(o.owner || '—') + (o.due ? `<div class="small num">${esc(o.due)}</div>` : '') },
        { t: 'المؤشر', h: o => o.kpi ? `${esc(uN(o.kpi.name))} <span class="num small">${o.kpi.value == null ? '—' : +o.kpi.value} / ${+o.kpi.target}</span> ${o.kpi.met == null ? '' : bdg(o.kpi.met ? 'محقق' : 'دون المستهدف', o.kpi.met ? 'ok' : 'bad')}` : o.okr ? `${esc(uT(o.okr.title))} ${o.okr.progress == null ? '' : `<span class="num small">${o.okr.progress}%</span>`}` : '—' },
        { t: 'المبادرات', r: 1, h: o => String(ini.filter(i => i.objective_id === o.id && i.status !== 'cancelled').length) }], ob.filter(o => o.pillar_id === x.id), { onRow: dr, search: false, page: false, empty: 'لا توجد أهداف' })}</div>`).join('') || `<p class="muted">${esc(tr('أضف المحاور ثم الأهداف'))}</p>`)
    + grcCard('spi', 'المبادرات الاستراتيجية', w && p.status !== 'archived' ? grcBtn('spin', '+ مبادرة', 1) : '', `<p class="small">${esc(tr('ميزانية المبادرات'))} <b>${money(budget)}</b>${v.cost_ok ? ` · ${esc(tr('المصروف على مشاريعها'))} <b>${money(spent)}</b>` : ''}</p>`
      + tbl([{ t: 'المبادرة', h: i => `<span class="num">${esc(i.no)}</span> <b>${esc(uT(i.title))}</b><div class="small muted">${esc(uT((ob.find(o => o.id === i.objective_id) || {}).title) || '')}</div>` }, { t: 'المالك', h: i => esc(i.owner || '—') },
        { t: 'الميزانية', r: 1, h: i => i.budget != null ? money(i.budget) : '—' }, { t: 'المصروف', r: 1, h: i => v.cost_ok && i.projects.length ? money(iniCost(i)) : '—' }, { t: 'المشاريع', h: i => i.projects.map(x => `<div class="small"><span class="num">${esc(x.no)}</span> ${esc(uN(x.name))}${x.progress != null ? ` <span class="num">${+x.progress}%</span>` : ''}</div>`).join('') || '—' },
        { t: 'الفترة', h: i => `<span class="small num">${esc(i.start_on || '')} – ${esc(i.end_on || '')}</span>${i.late ? ' ' + bdg('متأخرة', 'bad') : ''}` }, { t: 'الإنجاز', r: 1, h: i => `<span class="num">${i.progress}%</span>` + (i.progress_note ? `<div class="small muted">${esc(i.progress_note)}</div>` : '') },
        { t: 'الحالة', h: i => lab(INI_ST, i.status) }], ini, { onRow: w && p.status !== 'archived', empty: 'لا توجد مبادرات' })
      + `<p class="small muted">${esc(tr('المبادرة حلقة الوصل بين الهدف والمشروع: يحدّث مالكها نسبة الإنجاز من «القرارات المكلّف بها»، والمصروف من قيود مراكز تكلفة مشاريعها.'))}</p>`) + `</div>`;
  const on = (s, f) => { const x = $(s, box); if (x) x.onclick = f; }, call = (fn, a, msg) => async () => { try { await db.rpc(fn, a); if (msg) toast(tr(msg)); route(); } catch (e) { toast(e.message); } };
  on('#spe', () => planF(p)); on('#spx', () => exportMenu($('#spdoc', box).cloneNode(true), p.title));
  on('#sps', () => busy($('#sps', box), call('strat_submit', { p_plan: p.id }, 'عُرضت الخطة للاعتماد')));
  on('#spr', () => { const n = prompt(tr('سبب الإعادة')); if (n != null) call('strat_return', { p_plan: p.id, p_note: n })(); });
  on('#spv', () => busy($('#spv', box), async () => { try { const n = await db.rpc('strat_revise', { p_plan: p.id }); location.hash = '#/strategy?id=' + n; } catch (e) { toast(e.message); } }));
  on('#spa', () => { const d = modal(tr('تسجيل اعتماد المجلس'), `<p class="small">${esc(tr('اختر قرار مجلس الإدارة أو الجمعية الذي أقر الخطة. لا يسجل الاعتماد من عرضها.'))}</p><select id="sparr">${rs.filter(x => (x.outcome || 'approved') === 'approved').map(x => opt(x.id, x.no + ' ' + uT(x.text.slice(0, 70)))).join('')}</select><div class="row" style="margin-top:8px">${grcBtn('spaok', 'اعتماد', 1)}</div>`);
    $('#spaok', d).onclick = () => busy($('#spaok', d), async () => { try { await db.rpc('strat_approve', { p_plan: p.id, p_resolution: $('#sparr', d).value }); d.close(); toast(tr('اعتُمدت الخطة')); route(); } catch (e) { toast(e.message); } }); });
  const pilF = x => grcForm('strat_pillars', 'محور', [['seq', 'الترتيب', 'num', { min: 1, mx: 50, def: v.pillars.length + 1, req: 1 }], ['title', 'المحور', 'text', { req: 1, wide: 1 }], ['description', 'الوصف', 'area', { max: 2000 }]], x, { add: { plan_id: p.id } });
  const objF = o => grcForm('strat_objectives', 'هدف استراتيجي', [['pillar_id', 'المحور', 'sel', { m: () => Object.fromEntries(v.pillars.map(x => [x.id, x.seq + '. ' + x.title])), req: 1 }], ['seq', 'الترتيب', 'num', { min: 1, mx: 100, def: 1, req: 1 }], ['title', 'الهدف', 'text', { req: 1, max: 300, wide: 1 }],
      ['description', 'الوصف', 'area', { max: 2000 }], ['target', 'المستهدف', 'text'], ['due', 'الموعد', 'date'], ['owner_emp', 'المسؤول', 'opt', { m: empO }], ['kpi_id', 'مؤشر الأداء', 'opt', { m: () => Object.fromEntries(kp.map(k => [k.id, k.name])) }], ['okr_id', 'هدف المنشأة (OKR)', 'opt', { m: () => Object.fromEntries(ok.map(k => [k.id, k.title + ' · ' + k.period])) }]], o, { add: { plan_id: p.id } });
  on('#sppn', () => pilF(null)); on('#spon', () => objF(null));
  $$('[data-ppe]', box).forEach(b => b.onclick = () => pilF(v.pillars.find(x => x.id === b.dataset.ppe)));
  if (dr) v.pillars.forEach(x => { const t = $('#spo_' + x.id, box); if (t) bindRows(t, ob.filter(o => o.pillar_id === x.id), objF); });
  const iniF = i => { const d = grcForm('strat_initiatives', 'مبادرة استراتيجية', [['title', 'المبادرة', 'text', { req: 1, max: 300, wide: 1 }], ['objective_id', 'الهدف الاستراتيجي', 'opt', { m: () => Object.fromEntries(ob.map(o => [o.id, o.title])) }], ['owner_emp', 'المالك', 'opt', { m: empO }],
      ['budget', 'الميزانية', 'num', { min: 0 }], ['start_on', 'البداية', 'date'], ['end_on', 'النهاية', 'date'], ['status', 'الحالة', 'sel', { m: INI_ST, def: 'planned' }], ['progress', 'الإنجاز %', 'num', { min: 0, mx: 100, def: 0 }], ['description', 'الوصف', 'area', { max: 3000 }]], i, { add: { plan_id: p.id } });
    if (i) setTimeout(async () => { const pk = await db.rpc('strat_project_pick', { p_company: S.cid }).catch(() => []), fm = $('#mform', d); if (!fm) return; const div = document.createElement('div'); div.className = 'wide';
      div.innerHTML = `<h3>${esc(tr('المشاريع المرتبطة'))}</h3>${pk.filter(x => !x.taken || i.projects.some(y => y.id === x.id)).map(x => `<label class="row small" style="gap:6px"><input type="checkbox" style="width:auto" data-spj="${x.id}" ${i.projects.some(y => y.id === x.id) ? 'checked' : ''}> <span class="num">${esc(x.no)}</span> ${esc(uN(x.name))}</label>`).join('') || `<p class="small muted">${esc(tr('لا توجد مشاريع متاحة'))}</p>`}`;
      ($('.fg', fm) || fm).appendChild(div);
      $$('[data-spj]', div).forEach(c => c.onchange = async () => { try { await db.rpc('strat_link_project', { p_init: i.id, p_project: c.dataset.spj, p_on: c.checked }); } catch (e) { c.checked = !c.checked; toast(e.message); } }); }, 60);
    return d; };
  on('#spin', () => iniF(null)); if (w && p.status !== 'archived') bindRows($('#spi', box), ini, iniF);
};

/* ---------- the bell ---------- */
async function gov27Notifs(add, safe) {
  if (!S.cid || !S.session) return;
  const r = await safe(db.rpc('gov27_bell', { p_company: S.cid })); if (!r) return;
  const n = +r.my_inits || 0; if (n !== (S.myInit || 0)) { S.myInit = n; if (typeof drawNav === 'function' && $('#nav')) drawNav(); }
  const a = (k, t, h, hot) => { if (r[k]) add(r[k] + ' ' + tr(t), h, hot ? { hot: 1 } : undefined); };
  a('my_inits_late', 'مبادرات استراتيجية متأخرة مسندة إليك', '#/myres', 1); a('insider_ack', 'إدراج في قائمة المطلعين بانتظار إقرارك', '#/myres', 1);
  if (r.blackout_now) add(tr('فترة حظر سارية: لا تتداول أسهم المنشأة'), '#/myres', { hot: 1 });
  a('remun_approve', 'مسيرات مكافآت المجلس بانتظار اعتمادك', '#/gov?t=remun', 1); a('remun_post', 'مكافآت المجلس المعتمدة بانتظار الترحيل', '#/boardpay', 1);
  a('indep_due', 'أعضاء مستقلون لم تُقيّم استقلاليتهم هذه السنة', '#/gov?t=register'); a('plans_submitted', 'خطة استراتيجية بانتظار تسجيل الاعتماد', '#/strategy', 1);
}
