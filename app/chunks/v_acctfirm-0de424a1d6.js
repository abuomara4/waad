void 'v';   // not strict, as inside the page
'use strict';
/* 0380: accounting and audit offices. #/acctfirm = the company's page (its offices, the room it shares with each, «does my company need an
   auditor?»); #/acctportal = the clients of an office, drawn inside firmPortal (lawfirm.js) for an office signed in with its A code.
   The office reads only through acct_read; every opening is written for the company. Rules and articles: acctpure.js (ACP). */
const AC_ROLE = { books: 'مسك الدفاتر', audit: 'مراجعة الحسابات' };
const AC_ST = { owner_wait: ['بانتظار موافقة المالك', 'wait'], sent: ['بانتظار قبول المكتب', 'wait'], active: ['نشط', 'ok'], declined: ['اعتذر المكتب', 'bad'], ended: ['انتهى', ''] };
const AC_BY = { partners: 'الشركاء', assembly: 'الجمعية العامة', shareholders: 'المساهمون' };
const AC_RQ = { open: ['مطلوب', 'wait'], sent: ['أُرسل، بانتظار المكتب', 'wait'], accepted: ['مقبول', 'ok'], returned: ['أُعيد مع السبب', 'bad'] };
const AC_WHAT = { room: 'فتح ملف المنشأة', tb: 'ميزان المراجعة', journal: 'دفتر اليومية', sales: 'فواتير المبيعات', purchases: 'فواتير المشتريات', payments: 'سندات القبض والصرف', assets: 'الأصول الثابتة', lead: 'القوائم والجداول', payroll: 'إجمالي الرواتب', coa: 'دليل الحسابات', file: 'فتح مستند', request: 'طلب جديد', propose: 'قيد مقترح', delete: 'حذف مستند' };
const AC_SEE = ['ميزان المراجعة ودفتر اليومية وفواتير البيع والشراء وسندات القبض والصرف والأصول والقوائم، للسنوات المالية المحددة هنا فقط.',
  'أسماء عملائكم ومورديكم ومبالغهم كما في دفاتركم.',
  'الرواتب ومستحقات الموظفين مبالغ مجمعة لأشهر كاملة في كل حساب. والشهر الذي فيه موظف واحد أو صرف واحد، كمخالصة نهائية، يظهر فيه مبلغ ذلك الشخص. ومن يقارن الدفاتر قبل الصرف وبعده قد يستنتج مبلغه.',
  'بيان القيود كما كتبه محاسبكم. يخفي وعد البيان الذي يتعرف فيه على اسم موظف أو رقم هوية أو آيبان، ولا يضمن ذلك: قد يمر اسم كُتب ناقصا أو بخطأ. فلا تكتبوا أسماء الموظفين في البيان.',
  'ما ترسلونه للمكتب من مستندات وأجوبة ورسائل.'];
const AC_SURE = ['لا يعدل المكتب شيئا في دفاتركم: يقترح قيودا، وأنتم ترحلونها أو ترفضونها.', 'كل ما يفتحه يُسجل باسم من فتحه ووقته، وترونه في هذه الصفحة.', 'تنهون الاطلاع متى شئتم فيتوقف فورا، ويبقى السجل عندكم.'];
const AC_DEC = { independent: 'مكتبنا مستقل عن هذه المنشأة (المادة 20 فقرة 1).', no_role: 'لسنا مؤسسين فيها ولا مديرين ولا أعضاء مجلس إدارة، ولا شركاء لأحدهم أو عاملين لديه أو من أقاربه (المادة 20 فقرة 2).', no_shares: 'لا نملك حصصا ولا أسهما فيها (المادة 20 فقرة 2).',
  no_work: 'لا نقدم لها عملا فنيا أو إداريا أو استشاريا، ومنه مسك دفاترها (المادة 20 فقرة 3).', secrecy: 'لا نفشي ما نطلع عليه من أسرار المنشأة.' };
const acBadge = (m, k) => `<span class="badge ${(m[k] || [])[1] || ''}">${esc(tr((m[k] || [k])[0]))}</span>`;
const acYears = e => e.fy_from === e.fy_to ? `<span class="num">${e.fy_from}</span>` : `<span class="num">${e.fy_from} → ${e.fy_to}</span>`;
const acList = xs => `<ul class="small" style="margin:6px 0;padding-inline-start:20px">${xs.map(x => `<li style="margin:3px 0">${esc(tr(x))}</li>`).join('')}</ul>`;
const acFyEnd = (y, m) => { const d = new Date(Date.UTC(y, m || 12, 0)); return d.toISOString().slice(0, 10); };
const acFail = (box, e) => { box.innerHTML = `<div class="err" role="alert">${esc(e.message)}</div>`; };
const acTry = (b, fn) => busy(b, async () => { try { await fn(); } catch (e) { toast(e.message); } });
const acD = d => `<span class="num" style="white-space:nowrap">${fdate(d)}</span>`;   // a date never breaks over two lines
const acDate = (n, v, x = '') => `<input type="date" name="${n}" value="${esc(v || '')}" ${x}>`;

/* ---------- the room: requests, proposed entries, messages, files, and the log (company) or the books (office) ---------- */
async function acRoom(box, id, back, tab) {
  box.innerHTML = `<p class="muted">${esc(tr('جاري التحميل…'))}</p>`;
  let x; try { x = await db.rpc('acct_room', { p_eng: id }); } catch (e) { return acFail(box, e); }
  const firm = x.side === 'firm', live = x.status === 'active' && !x.over, again = t => acRoom(box, id, back, t || tab);
  const open = x.requests.filter(r => firm ? r.status === 'sent' : ['open', 'returned'].includes(r.status)).length, prop = x.entries.filter(j => j.status === 'proposed').length;
  const T = [...(firm ? [['books', 'الدفاتر']] : []), ['req', 'المستندات والأسئلة', open], ['adj', 'القيود المقترحة', firm ? 0 : prop], ['msg', 'الرسائل'], ['files', x.role === 'audit' ? 'الملفات والتقرير' : 'الملفات'], ...(firm ? [] : [['log', 'سجل الاطلاع']])];
  tab = T.some(t => t[0] === tab) ? tab : T[0][0];
  box.innerHTML = `<div class="row" style="justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap"><div><h2 style="margin:0" data-nt>${esc(firm ? x.company : x.firm)}</h2>
        <div class="small muted">${esc(tr(AC_ROLE[x.role]))} · ${esc(tr('السنة المالية'))} ${acYears(x)} · ${esc(tr('ينتهي الاطلاع'))} ${acD(x.ends_on)} ${x.over ? `<span class="badge bad">${esc(tr('انتهت المدة'))}</span>` : acBadge(AC_ST, x.status)}</div></div>
      <div class="row" style="gap:6px"><button type="button" class="btn sm" id="acbk">${esc(tr('رجوع'))}</button>${x.status === 'active' && (!firm || (S.acMe || {}).role === 'manager') ? `<button type="button" class="btn sm danger" id="acend">${esc(tr('إنهاء الارتباط'))}</button>` : ''}</div></div>
    ${x.scope ? `<p class="small" style="white-space:pre-wrap"><b>${esc(tr('نطاق العمل'))}:</b> <span data-nt>${esc(x.scope)}</span></p>` : ''}
    <nav class="tabs ctabs" style="margin:10px 0">${T.map(([k, t, n]) => `<a href="#" data-act="${k}" class="${k === tab ? 'on' : ''}">${esc(tr(t))}${n ? ` <span class="badge wait num">${n}</span>` : ''}</a>`).join('')}</nav><div id="acb"></div>`;
  $('#acbk', box).onclick = () => back();
  if ($('#acend', box)) $('#acend', box).onclick = () => acEnd({ id, role: x.role }, firm, back);
  $$('[data-act]', box).forEach(a => a.onclick = e => { e.preventDefault(); acRoom(box, id, back, a.dataset.act); });
  const on = $('.ctabs .on', box); if (on && on.scrollIntoView) on.scrollIntoView({ block: 'nearest', inline: 'center' });   // on a phone the chosen tab stays in sight
  const b = $('#acb', box);
  const files = f => x.files.filter(f).map(d => `<button type="button" class="btn sm" data-acf="${d.id}" data-n="${esc(d.name)}" style="margin:2px">📎 <span data-nt>${esc(d.name)}</span></button>`).join('');
  const bindF = () => $$('[data-acf]', b).forEach(z => z.onclick = () => acTry(z, async () => { await db.rpc('acct_file_open', { p_file: z.dataset.acf }); const f = await fileBytes('acct_files', z.dataset.acf); anSave(new Blob([f.u], { type: f.mime || 'application/octet-stream' }), f.name || z.dataset.n); }));
  const upload = async (fl, extra) => { if (fl.size > 15 * 1048576) throw new Error(tr('المستند أكبر من 15 ميجابايت')); toast(tr('جاري رفع المستند…'));
    await db.ins('acct_files', Object.assign({ engagement_id: id, company_id: S.cid || '00000000-0000-0000-0000-000000000000', side: x.side, file_name: fl.name.slice(0, 200), mime: fl.type || null, data: await blobB64(fl) }, extra)); };
  const pick = (key, label, cls = '') => `<label class="btn sm ${cls}" style="cursor:pointer">📎 ${esc(tr(label))}<input type="file" data-acu="${key}" style="display:none" accept=".pdf,.doc,.docx,.xls,.xlsx,.csv,.png,.jpg,.jpeg,.heic,.txt,.zip"></label>`;
  const bindU = extra => $$('[data-acu]', b).forEach(i => i.onchange = async e => { const fl = e.target.files[0]; e.target.value = ''; if (!fl) return; try { await upload(fl, extra(i.dataset.acu)); toast(tr('أُرسل المستند')); again(tab); } catch (er) { toast(er.message); } });
  if (tab === 'books') return acBooks(b, x, live);
  if (tab === 'req') {
    b.innerHTML = `${firm && live ? `<button type="button" class="btn pri" id="acrn">${esc(tr('+ طلب'))}</button>` : ''}
      ${x.requests.slice().reverse().map(r => `<div class="card" style="margin:8px 0"><div class="row" style="justify-content:space-between;align-items:flex-start;gap:8px;flex-wrap:wrap"><div><b data-nt>${esc(uT(r.title))}</b> <span class="small muted">${esc(tr(r.kind === 'question' ? 'سؤال' : 'مستند'))}</span>
            ${r.detail ? `<div class="small" style="white-space:pre-wrap" data-nt>${esc(uT(r.detail))}</div>` : ''}<div class="small muted">${r.due ? esc(tr('الموعد')) + ' ' + acD(r.due) + (['open', 'returned'].includes(r.status) && r.due < today() ? ` <span class="badge bad">${esc(tr('متأخر'))}</span>` : '') : ''}</div></div>${acBadge(AC_RQ, r.status)}</div>
          ${r.firm_note ? `<div class="note small"><b>${esc(tr('ملاحظة المكتب'))}:</b> <span data-nt>${esc(uT(r.firm_note))}</span></div>` : ''}${r.answer ? `<div class="small" style="white-space:pre-wrap"><b>${esc(tr('جواب المنشأة'))}:</b> <span data-nt>${esc(uT(r.answer))}</span></div>` : ''}
          <div>${files(d => d.request === r.id)}</div>
          ${live && !firm && ['open', 'returned'].includes(r.status) ? `<div class="row" style="gap:6px;flex-wrap:wrap;margin-top:6px">${pick(r.id, 'إرفاق مستند')}<button type="button" class="btn sm pri" data-acs="${r.id}">${esc(tr('إرسال للمكتب'))}</button></div>` : ''}
          ${live && firm && r.status === 'sent' ? `<div class="row" style="gap:6px;margin-top:6px"><button type="button" class="btn sm pri" data-acy="${r.id}">${esc(tr('قبول'))}</button><button type="button" class="btn sm" data-acn="${r.id}">${esc(tr('إعادة مع السبب'))}</button></div>` : ''}</div>`).join('') || `<p class="muted">${esc(tr('لا توجد طلبات'))}</p>`}`;
    bindF(); bindU(k => ({ request_id: k }));
    if ($('#acrn', b)) $('#acrn', b).onclick = () => modal(tr('طلب من المنشأة'), `<div class="fg">${field('النوع', `<select name="k">${opt('doc', tr('مستند'))}${opt('question', tr('سؤال'))}</select>`)}${field('الموعد', acDate('due', '', `min="${today()}"`))}${field('المطلوب', inp('t', '', 'maxlength="200" required'), 'wide')}${field('التفاصيل', '<textarea name="d" rows="3" maxlength="2000"></textarea>', 'wide')}</div>`,
      { ok: 'إرسال', onOk: async f => { await db.rpc('acct_req_add', { p_eng: id, p_kind: f.k, p_title: f.t, p_detail: f.d, p_due: blank(f.due) }); again('req'); } });
    $$('[data-acs]', b).forEach(z => z.onclick = () => modal(tr('إرسال للمكتب'), field('الجواب أو الملاحظة', '<textarea name="a" rows="4" maxlength="3000"></textarea>', 'wide') + `<p class="small muted">${esc(tr('يكفي المستند المرفق، أو اكتب الجواب.'))}</p>`, { ok: 'إرسال', onOk: async f => { await db.rpc('acct_req_send', { p_req: z.dataset.acs, p_answer: f.a }); again('req'); } }));
    $$('[data-acy]', b).forEach(z => z.onclick = () => acTry(z, async () => { await db.rpc('acct_req_decide', { p_req: z.dataset.acy, p_ok: true, p_note: null }); again('req'); }));
    $$('[data-acn]', b).forEach(z => z.onclick = () => modal(tr('إعادة الطلب للمنشأة'), field('السبب', '<textarea name="r" rows="3" maxlength="1000" required></textarea>', 'wide'), { ok: 'إعادة', onOk: async f => { await db.rpc('acct_req_decide', { p_req: z.dataset.acn, p_ok: false, p_note: f.r }); again('req'); } }));
  }
  if (tab === 'adj') {
    const post = !firm && has('owner', 'admin', 'finance') && can('jepost'), ST = { proposed: ['مقترح', 'wait'], accepted: ['رُحّل', 'ok'], rejected: ['مرفوض', 'bad'] };
    b.innerHTML = `<p class="small muted">${esc(tr(firm ? 'تقترح القيد، والمنشأة ترحله أو ترفضه. لا يدخل الدفاتر شيء قبل ذلك.' : 'قيود اقترحها المكتب. لا يدخل دفاتركم منها شيء قبل أن ترحلوه.'))}</p>${firm && live ? `<button type="button" class="btn pri" id="acjn">${esc(tr('+ قيد مقترح'))}</button>` : ''}
      ${x.entries.slice().reverse().map(j => `<div class="card" style="margin:8px 0"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap"><div><b data-nt>${esc(uN(j.memo))}</b><div class="small muted">${acD(j.date)}${j.by ? ` · <span data-nt>${esc(j.by)}</span>` : ''}${j.entry ? ` · <span class="num">${esc(j.entry)}</span>` : ''}</div></div>${acBadge(ST, j.status)}</div>
          ${tbl([{ t: 'الحساب', h: l => `<span class="num">${esc(l.a)}</span>${l.m ? ` <span data-nt>${esc(l.m)}</span>` : ''}` }, { t: 'مدين', r: 1, h: l => n0(l.d) ? money(l.d) : '' }, { t: 'دائن', r: 1, h: l => n0(l.c) ? money(l.c) : '' }], j.lines, { page: false })}
          <div>${files(d => d.entry === j.id)}</div>${j.reason ? `<div class="small">${esc(tr('السبب'))}: <span data-nt>${esc(uN(j.reason))}</span></div>` : ''}
          ${j.status === 'proposed' && post ? `<div class="row" style="gap:6px;margin-top:6px"><button type="button" class="btn sm pri" data-acp="${j.id}">${esc(tr('قبول وترحيل'))}</button><button type="button" class="btn sm" data-acr="${j.id}">${esc(tr('رفض'))}</button></div>` : ''}
          ${j.status === 'proposed' && firm && live ? `<div style="margin-top:6px">${pick(j.id, 'إرفاق مستند')}</div>` : ''}</div>`).join('') || `<p class="muted">${esc(tr('لا توجد قيود مقترحة'))}</p>`}`;
    bindF(); bindU(k => ({ adj_id: k }));
    if ($('#acjn', b)) $('#acjn', b).onclick = ev => acTry(ev.target, () => acEntry(x, () => again('adj')));
    $$('[data-acp]', b).forEach(z => z.onclick = () => acTry(z, async () => { await db.rpc('audit_adj_decide', { p_id: z.dataset.acp, p_accept: true }); toast(tr('رُحّل القيد')); again('adj'); }));
    $$('[data-acr]', b).forEach(z => z.onclick = () => modal(tr('رفض القيد المقترح'), field('السبب', '<textarea name="r" rows="2" required></textarea>', 'wide'), { ok: 'رفض', onOk: async f => { await db.rpc('audit_adj_decide', { p_id: z.dataset.acr, p_accept: false, p_reason: f.r }); again('adj'); } }));
  }
  if (tab === 'msg') {
    b.innerHTML = `${x.messages.map(m => `<div style="max-width:82%;padding:8px 12px;border-radius:12px;margin:6px 0;${m.side === x.side ? 'margin-inline-start:auto;background:color-mix(in srgb,var(--pri) 16%,transparent)' : 'background:rgba(127,127,127,.12)'}">${m.kind === 'difficulty' ? `<span class="badge bad">${esc(tr('صعوبة في المراجعة'))}</span> ` : ''}<span class="small muted"><b data-nt>${esc(m.author || '')}</b> · <span class="num" style="white-space:nowrap">${esc(saT(m.at))}</span></span><div style="white-space:pre-wrap" data-nt>${esc(m.body)}</div></div>`).join('') || `<p class="muted">${esc(tr('لا توجد رسائل بعد'))}</p>`}
      ${live ? `<div class="row" style="gap:6px;margin-top:8px;align-items:flex-end;flex-wrap:wrap"><textarea id="acm" rows="2" maxlength="5000" style="flex:1;min-width:200px" aria-label="${esc(tr('اكتب رسالة…'))}" placeholder="${esc(tr('اكتب رسالة…'))}"></textarea><button type="button" class="btn pri" id="acms">${esc(tr('إرسال'))}</button>${firm && x.role === 'audit' ? `<button type="button" class="btn" id="acmd">${esc(tr('تسجيل صعوبة'))}</button>` : ''}</div>
        ${firm && x.role === 'audit' ? `<p class="small muted">${esc(tr('إذا لم تمكنكم المنشأة من أداء عملكم فسجلوا الصعوبة هنا، ليبقى لها أثر مؤرخ (المادة 20 فقرة 4 من نظام الشركات).'))}</p>` : ''}` : ''}`;
    const say = k => async () => { const v = $('#acm', b).value.trim(); if (!v) throw new Error(tr('اكتب الرسالة')); await db.rpc('acct_say', { p_eng: id, p_body: v, p_kind: k }); again('msg'); };
    if ($('#acms', b)) $('#acms', b).onclick = e => acTry(e.target, say('msg')); if ($('#acmd', b)) $('#acmd', b).onclick = e => acTry(e.target, say('difficulty'));
  }
  if (tab === 'files') {
    const rep = x.files.filter(d => d.kind === 'report'), oth = x.files.filter(d => d.kind !== 'report');
    const cols = [{ t: 'الملف', h: d => `<button type="button" class="btn sm" data-acf="${d.id}" data-n="${esc(d.name)}">📎 <span data-nt>${esc(d.name)}</span></button>` }, { t: 'من', h: d => `<span data-nt>${esc(d.author || '')}</span>` }, { t: 'التاريخ', h: d => acD(d.at) }], del = !firm && has('owner', 'admin') ? [{ t: '', h: d => `<button type="button" class="btn sm danger" data-acdl="${d.id}" data-n="${esc(d.name)}">${esc(tr('حذف'))}</button>` }] : [];
    b.innerHTML = `${x.role === 'audit' ? `<div class="card"><div class="row" style="justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap"><h3 style="margin:0">${esc(tr('تقرير مراجع الحسابات'))}</h3>${firm && live ? pick('report', 'رفع التقرير الموقع', 'pri') : ''}</div>${rep.length ? tbl(cols, rep, { page: false }) : `<p class="small muted">${esc(tr('لم يُرفع التقرير بعد.'))}</p>`}</div>` : ''}
      <div class="card"><div class="row" style="justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap"><h3 style="margin:0">${esc(tr('مستندات'))}</h3>${live ? pick('doc', 'إرسال مستند') : ''}</div>${oth.length ? tbl(cols.concat(del), oth, { page: false }) : `<p class="small muted">${esc(tr('لا توجد مستندات بعد.'))}</p>`}
        <p class="small muted">${esc(tr('المستند حتى 15 ميجابايت، ويحسب من مساحة ملفات المنشأة، ويراه الطرفان فقط.'))}</p></div>`;
    bindF(); bindU(k => ({ kind: k }));
    $$('[data-acdl]', b).forEach(z => z.onclick = () => acTry(z, async () => { if (!await confirmBox(tr('حذف مستند'), z.dataset.n + ' · ' + tr('يُحذف نهائيا، ويبقى في السجل أنه حُذف.'), tr('حذف'))) return; await db.rpc('acct_file_delete', { p_file: z.dataset.acdl }); again('files'); }));
  }
  if (tab === 'log') b.innerHTML = `<p class="small muted">${esc(tr('من فتح ماذا من المكتب ومتى. آخر 200 سطر.'))}</p>${tbl([{ t: 'الوقت', h: l => `<span class="num">${esc(saT(l.at))}</span>` }, { t: 'من', h: l => `<b data-nt>${esc(l.who)}</b>` }, { t: 'ماذا', h: l => esc(tr(AC_WHAT[l.what] || l.what)) }, { t: 'التفصيل', h: l => `<span data-nt dir="auto">${esc(l.detail || '')}</span>` }], x.log || [], { empty: 'لم يفتح المكتب شيئا بعد' })}`;
}
function acEnd(e, firm, after) {
  modal(tr('إنهاء الارتباط'), `<p>${esc(tr(firm ? 'يتوقف اطلاع مكتبكم على هذه المنشأة فورا، ويبقى السجل عندها.' : 'يتوقف اطلاع المكتب فورا، ويبقى السجل والمستندات عندكم.'))}</p>
    ${e.role === 'audit' ? `<p class="note small">${esc(tr(firm ? 'يعتزل مراجع الحسابات بإبلاغ مكتوب للشركة (المادة 18 فقرة 3 من نظام الشركات). هذا الإنهاء يوقف الاطلاع في وعد ولا يغني عن الإبلاغ.' : 'عزل مراجع الحسابات يقرره من عيّنه، وتُبلغ به الجهة المختصة خلال خمسة أيام (المادة 18 فقرة 2 من نظام الشركات). هذا الإنهاء يوقف الاطلاع في وعد ولا يغني عن ذلك.'))}</p>` : ''}
    ${field('السبب', '<textarea name="r" rows="3" maxlength="1000" required></textarea>', 'wide')}`, { ok: 'إنهاء', onOk: async f => { await db.rpc('acct_end', { p_eng: e.id, p_reason: f.r }); toast(tr('توقف الاطلاع')); after(); } });
}
// a proposed entry: the accounts are picked from the company's own list
async function acEntry(x, after) {
  const y = Math.min(x.fy_to, Math.max(x.fy_from, +today().slice(0, 4))), acc = (await db.rpc('acct_read', { p_eng: x.id, p_year: y, p_what: 'coa' })).rows;
  const row = () => `<tr><td><select data-a style="min-width:150px" aria-label="${esc(tr('الحساب'))}"><option value="">${esc(tr('اختر'))}</option>${acc.map(a => `<option value="${esc(a.code)}" data-nt>${esc(a.code + ' ' + uN(a.name))}</option>`).join('')}</select></td>
    <td><input data-d type="number" inputmode="decimal" step="0.01" min="0" style="width:105px" aria-label="${esc(tr('مدين'))}"></td><td><input data-c type="number" inputmode="decimal" step="0.01" min="0" style="width:105px" aria-label="${esc(tr('دائن'))}"></td></tr>`;
  const end = acFyEnd(y, x.fy_end_month), d = modal(tr('قيد مقترح'), `<div class="fg">${field('التاريخ', acDate('d', end < today() ? end : today(), 'required'))}${field('البيان', inp('m', '', 'maxlength="300" required'), 'wide')}</div>
      <div class="tw"><table class="lines"><thead><tr><th>${esc(tr('الحساب'))}</th><th>${esc(tr('مدين'))}</th><th>${esc(tr('دائن'))}</th></tr></thead><tbody id="acjl">${row()}${row()}</tbody></table></div><div class="row" style="justify-content:space-between;margin-top:6px"><button type="button" class="btn sm" id="acjm">${esc(tr('+ سطر'))}</button><span class="small" id="acjs" role="status"></span></div>`,
    { wide: true, ok: 'إرسال للمنشأة', onOk: async f => { const ls = lines(); if (ls.length < 2 || !ACP.balance(ls).ok) throw new Error(tr('القيد غير متوازن')); await db.rpc('acct_propose', { p_eng: x.id, p_date: f.d, p_memo: f.m, p_lines: ls }); after(); } });
  const lines = () => $$('#acjl tr', d).map(r => ({ a: $('[data-a]', r).value, d: n0($('[data-d]', r).value), c: n0($('[data-c]', r).value) })).filter(l => l.a && (l.d || l.c));
  const sum = () => { const s = ACP.balance(lines()); $('#acjs', d).innerHTML = `${esc(tr('مدين'))} ${money(s.d)} · ${esc(tr('دائن'))} ${money(s.c)} ${s.ok ? `<span class="badge ok">${esc(tr('متوازن'))}</span>` : ''}`; };
  $('#acjl', d).oninput = sum; $('#acjm', d).onclick = () => { $('#acjl', d).insertAdjacentHTML('beforeend', row()); }; sum();
}
// the books an office reads: one year, one report, dates inside the year; Excel of what is shown
function acBooks(b, x, live) {
  const R = [['tb', 'ميزان المراجعة'], ['journal', 'دفتر اليومية'], ['lead', 'القوائم والجداول'], ['sales', 'فواتير المبيعات'], ['purchases', 'فواتير المشتريات'], ['payments', 'سندات القبض والصرف'], ['assets', 'الأصول الثابتة'], ['payroll', 'إجمالي الرواتب']];
  const ys = []; for (let y = x.fy_to; y >= x.fy_from; y--) ys.push(y); const cy = +today().slice(0, 4);
  b.innerHTML = `<div class="note small">${esc(tr('قراءة فقط. قيود الرواتب ومستحقات الموظفين مبلغ واحد لكل شهر وحساب، والميزان والقوائم لأشهر كاملة دائما. ويخفي وعد البيان الذي يتعرف فيه على اسم موظف. كل فتح يُسجل وتراه المنشأة.'))}</div>
    <div class="row" style="gap:8px;flex-wrap:wrap;align-items:flex-end;margin:8px 0"><label class="small">${esc(tr('السنة المالية'))} <select id="acy" style="width:auto">${ys.map(y => opt(y, y, ys.includes(cy - 1) ? cy - 1 : ys[0])).join('')}</select></label>
      <label class="small">${esc(tr('من تاريخ'))} <input type="date" id="acf" style="width:auto"></label><label class="small">${esc(tr('إلى تاريخ'))} <input type="date" id="act" style="width:auto"></label></div>
    <div class="row" style="gap:6px;flex-wrap:wrap">${R.map(([k, t]) => `<button type="button" class="btn" data-acw="${k}">${esc(tr(t))}</button>`).join('')}</div><div id="acv" style="margin-top:12px"></div>`;
  $$('[data-acw]', b).forEach(z => z.onclick = () => acTry(z, async () => {
    const k = z.dataset.acw, r = await db.rpc('acct_read', { p_eng: x.id, p_year: +$('#acy', b).value, p_what: k, p_from: blank($('#acf', b).value), p_to: blank($('#act', b).value) }), title = tr(R.find(q => q[0] === k)[1]);
    const cols = k === 'lead' ? [['line_name', 'البند'], ['code', 'الحساب'], ['name', 'اسم الحساب'], ['open', 'أول الفترة', 1], ['debit', 'مدين', 1], ['credit', 'دائن', 1], ['close', 'آخر الفترة', 1]] : k === 'payroll' ? [['date', 'الشهر'], ['account', 'الحساب'], ['debit', 'مدين', 1], ['credit', 'دائن', 1]] : AUD_COLS[k];
    const val = (c, v) => c === 'date' && k === 'payroll' ? String(v).slice(0, 7) : /^مخفي/.test(v || '') || (c === 'memo' && /^(قيد عكسي|إجمالي الرواتب)/.test(v || '')) ? tr(v) : c === 'line_name' || c === 'name' ? uN(v) : audVal(c, v), shown = r.rows.slice(0, 500);
    $('#acv', b).innerHTML = `<div class="row" style="justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap"><b>${esc(title)} · <span class="num">${esc(r.from)} → ${esc(r.to)}</span></b><button type="button" class="btn sm pri" id="acx">${esc(tr('تنزيل Excel'))}</button></div>
      <p class="small muted">${esc(tr('عدد السطور'))}: <span class="num">${r.rows.length}</span>${r.rows.length > 500 ? ' · ' + esc(tr('يظهر أول 500 هنا، والملف فيه الكل')) : ''}${r.cut ? ' · ' + esc(tr('السطور أكثر من الحد، اختر فترة أقصر لترى الباقي')) : ''}</p>
      ${tbl(cols.map(([c, t, n]) => ({ t, r: n ? 1 : 0, h: q => n ? moneyN(q[c]) : `<span data-nt>${esc(val(c, q[c]))}</span>` })), shown, { empty: 'لا توجد حركات في هذه الفترة' })}`;
    $('#acx', b).onclick = () => anSave(xlsxBook([{ name: title.slice(0, 30), rows: [cols.map(c => tr(c[1]))].concat(r.rows.map(q => cols.map(([c, , n]) => n ? n0(q[c]) : val(c, q[c])))) }]), `${title} ${r.from} ${r.to}.xlsx`);
  }));
  if (!live) $$('[data-acw]', b).forEach(z => { z.disabled = true; });
}

/* ---------- the office's side: all its clients in one list with what waits ---------- */
VIEWS['#/acctportal'] = async (box, me) => {
  S.acMe = me = me || S.acMe || {}; const boss = me.role === 'manager';
  const [xs, team] = await Promise.all([db.rpc('acct_clients'), boss ? db.rpc('law_firm_team').catch(() => []) : []]), td = today(), back = () => VIEWS['#/acctportal'](box, me);
  const act = xs.filter(e => e.status === 'active' && !e.over), news = xs.filter(e => e.status === 'sent'), old = xs.filter(e => !act.includes(e) && !news.includes(e));
  const sum = k => act.reduce((s, e) => s + n0(e[k]), 0), staff = id => { const u = team.find(t => t.user_id === id); return u ? u.name : ''; };
  const dates = e => [...(e.dates || []).map(d => [d.kind === 'vat' ? 'إقرار ضريبة القيمة المضافة' : 'إقرار الزكاة', d.due]), ...(e.deposit && e.deposit >= td ? [['إيداع القوائم المالية', e.deposit]] : [])].sort((a, b) => a[1] < b[1] ? -1 : 1).slice(0, 2);
  box.innerHTML = `<div class="grid" style="margin-bottom:12px">${[['منشآت نشطة', act.length], ['مستندات وصلت للمراجعة', sum('waiting')], ['طلبات متأخرة عند المنشآت', sum('late')], ['رسائل وملفات جديدة', sum('unread')]].map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${v}</div></div>`).join('')}</div>
    ${news.map(e => `<div class="card"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap"><div><span class="badge wait">${esc(tr('طلب جديد'))}</span> <b data-nt>${esc(e.company)}</b> · ${esc(tr(AC_ROLE[e.role]))} · ${esc(tr('السنة المالية'))} ${acYears(e)}
        <div class="small muted">${esc(tr('ينتهي الاطلاع'))} ${acD(e.ends_on)}${e.appointed_by ? ` · ${esc(tr('عيّنه'))} ${esc(tr(AC_BY[e.appointed_by]))} ${acD(e.appointed_on)}` : ''} · ${esc(tr('للتواصل'))}: <span data-nt>${esc(uT(e.contact_name))}</span> <span dir="ltr">${esc(e.contact_phone || '')}</span></div>${e.scope ? `<div class="small" style="white-space:pre-wrap" data-nt>${esc(uT(e.scope))}</div>` : ''}</div>
        ${boss ? `<div class="row" style="gap:6px"><button type="button" class="btn sm pri" data-acok="${e.id}">${esc(tr('قبول'))}</button><button type="button" class="btn sm" data-acno="${e.id}">${esc(tr('اعتذار'))}</button></div>` : ''}</div></div>`).join('')}
    ${tbl([{ t: 'المنشأة', h: e => `<b data-nt>${esc(e.company)}</b><div class="small muted">${esc(tr(AC_ROLE[e.role]))} · ${acYears(e)}</div>` },
      { t: 'ما ينتظر', h: e => e.need_mfa ? `<span class="badge bad">${esc(tr('تشترط المنشأة التحقق بخطوتين، فعّله من الأعلى ثم ادخل من جديد'))}</span>` : e.need_ip ? `<span class="badge bad">${esc(tr('تسمح المنشأة بالدخول من شبكات محددة فقط'))}</span>` : !e.open ? `<span class="badge">${esc(tr('مغلق حاليا من جهة المنشأة'))}</span>` : [[e.waiting, 'للمراجعة', 'wait'], [e.late, 'متأخر عند المنشأة', 'bad'], [e.unread, 'جديد', 'wait']].filter(z => n0(z[0])).map(([n, t, c]) => `<span class="badge ${c}"><span class="num">${n}</span> ${esc(tr(t))}</span>`).join(' ') || '—' },
      { t: 'المواعيد القادمة', h: e => dates(e).map(([t, d]) => `<div class="small">${esc(tr(t))} <span class="num">${esc(d)}</span></div>`).join('') || '—' }, { t: 'ينتهي الاطلاع', h: e => acD(e.ends_on) },
      ...(boss ? [{ t: 'المكلفون', h: e => `<button type="button" class="btn sm" data-stop data-acas="${e.id}">${(e.users || []).map(staff).filter(Boolean).map(n => `<span data-nt>${esc(n)}</span>`).join('، ') || esc(tr('تكليف موظف'))}</button>` }] : [])], act, { onRow: true, empty: boss ? 'لا توجد منشآت بعد. تختار المنشأة مكتبكم من صفحة «مكتب المحاسبة والمراجعة» في المالية، أو تكتب رمز مكتبكم فيها.' : 'لم تُكلف بأي منشأة بعد. يكلفك مدير المكتب.' })}
    ${old.length ? `<details style="margin-top:12px"><summary>${esc(tr('ارتباطات سابقة'))} <span class="num">${old.length}</span></summary>${tbl([{ t: 'المنشأة', h: e => `<span data-nt>${esc(e.company)}</span>` }, { t: 'العمل', h: e => esc(tr(AC_ROLE[e.role])) + ' ' + acYears(e) }, { t: 'الحالة', h: e => e.over ? esc(tr('انتهت المدة')) : e.status === 'declined' ? esc(tr('اعتذرتم')) : esc(tr(e.ended_by === 'company' ? 'أنهته المنشأة' : 'أنهاه المكتب')) + ' ' + acD(e.ended_at) + (e.end_reason ? `<div class="small muted" data-nt>${esc(e.end_reason)}</div>` : '') }], old, { page: false })}</details>` : ''}`;
  bindRows(box, act, e => e.open ? acRoom(box, e.id, back) : toast(tr('مغلق حاليا من جهة المنشأة')));
  $$('[data-acok]', box).forEach(z => z.onclick = () => { const e = news.find(q => q.id === z.dataset.acok), need = e.role === 'audit' ? Object.keys(AC_DEC) : ['secrecy'];
    modal(tr('قبول الطلب') + ' · ' + e.company, `<p class="small">${esc(tr(e.role === 'audit' ? 'إقرارات مراجع الحسابات (نظام الشركات):' : 'إقرار المكتب:'))}</p>${need.map(k => `<label class="row small" style="flex-wrap:nowrap;gap:8px;margin:6px 0;align-items:flex-start"><input type="checkbox" name="${k}" value="1" style="width:auto;flex:none;margin-top:3px"> <span>${esc(tr(AC_DEC[k]))}</span></label>`).join('')}
      <p class="small muted">${esc(tr('العقد والأتعاب بينكم وبين المنشأة مباشرة. كل ما يفتحه مكتبكم يُسجل وتراه المنشأة، وتنهي الاطلاع متى شاءت.'))}</p>`, { ok: 'قبول', onOk: async f => { const d = {}; need.forEach(k => { d[k] = !!f[k]; }); await db.rpc('acct_decide', { p_eng: e.id, p_ok: true, p_declare: d }); toast(tr('قُبل الطلب')); back(); } }); });
  $$('[data-acno]', box).forEach(z => z.onclick = () => modal(tr('الاعتذار عن الطلب'), field('السبب', '<textarea name="r" rows="3" maxlength="1000"></textarea>', 'wide'), { ok: 'اعتذار', onOk: async f => { await db.rpc('acct_decide', { p_eng: z.dataset.acno, p_ok: false, p_declare: null, p_reason: f.r }); back(); } }));
  $$('[data-acas]', box).forEach(z => z.onclick = ev => { ev.stopPropagation(); const e = act.find(q => q.id === z.dataset.acas), us = team.filter(u => u.active && u.role !== 'manager');
    modal(tr('من يعمل على هذه المنشأة؟'), us.length ? `${us.map(u => `<label class="row" style="flex-wrap:nowrap;gap:8px;margin:6px 0"><input type="checkbox" name="u_${u.user_id}" value="1" style="width:auto" ${(e.users || []).includes(u.user_id) ? 'checked' : ''}> <span data-nt>${esc(u.name)}</span></label>`).join('')}<p class="small muted">${esc(tr('مدير المكتب يرى كل المنشآت، والموظف يرى ما كُلف به فقط.'))}</p>` : `<p>${esc(tr('أضف موظفي المكتب من «فريق المكتب» أولا.'))}</p>`,
      { onOk: us.length ? async f => { await db.rpc('acct_assign', { p_eng: e.id, p_users: us.map(u => u.user_id).filter(u => f['u_' + u]) }); toast(tr('تم الحفظ')); back(); } : null }); });
};

/* ---------- the company's page ---------- */
VIEWS['#/acctfirm'] = async (page, arg, q) => {
  if (!has('owner', 'admin', 'finance')) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة للمالك والمدير والمدير المالي.'))}</div>`; return; }
  if (arg) return acRoom(page, arg, () => { location.hash = '#/acctfirm'; }, q && q.get('t'));
  const t = q && q.get('t') === 'need' ? 'need' : 'list';
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مكتب المحاسبة والمراجعة'))}</h1><div class="muted small">${esc(tr('مكتب يمسك دفاترك أو مراجع حسابات مرخص يراجعها، يعمل معك من داخل وعد. أنت تختاره، والعقد والأتعاب بينكما مباشرة، ووعد منصة ربط فقط.'))}</div></div></div>
    <nav class="tabs ctabs" style="margin-bottom:12px">${[['list', 'مكاتبي'], ['need', 'هل يلزم منشأتك مراجع حسابات؟']].map(([k, l]) => `<a href="#/acctfirm${k === 'need' ? '?t=need' : ''}" class="${k === t ? 'on' : ''}">${esc(tr(l))}</a>`).join('')}</nav><div id="acp"></div>`;
  const b = $('#acp', page); let x; try { x = await db.rpc('acct_company', { p_company: S.cid }); } catch (e) { return acFail(b, e); }
  if (t === 'need') return acNeed(b, x);
  const cur = x.list.filter(e => ['owner_wait', 'sent', 'active'].includes(e.status)), old = x.list.filter(e => !cur.includes(e)), dep = x.deposit;
  const ten = e => { if (e.role !== 'audit' || !e.accepted_at) return '';
    const same = x.list.filter(o => o.role === 'audit' && o.firm_id === e.firm_id && o.accepted_at), ys = []; same.forEach(o => { for (let y = o.fy_from; y <= o.fy_to; y++) ys.push(y); });
    const f0 = same.reduce((m, o) => o.fy_from < m.fy_from ? o : m, e), kind = e.firm_type === 'individual' ? 'individual' : 'firm', k = ACP.tenure(ys, f0.prior_years, kind), p = f0.partner_name ? ACP.tenure(ys, f0.partner_prior, 'partner') : null;
    const M = { ok: '', warn: 'اقترب الحد الأعلى، جهزوا لمراجع آخر أو لإجراء التجديد إن كان متاحا.', renew: 'تجاوز عشر سنوات: التجديد لمكتب المراجعة بتوصية لجنة المراجعة إن وُجدت، أو بعد النظر في عروض أخرى، وحتى عشرين سنة.', over: 'تجاوز الحد الأعلى في المادة 6 من اللائحة التنفيذية، راجع مستشارك.' };
    return `<div class="small"><span class="badge ${k.s === 'ok' ? 'ok' : k.s === 'warn' ? 'wait' : 'bad'}">${esc(tr('سنوات متتالية'))} <span class="num">${k.n} / ${k.max}</span></span>${p ? ` <span class="badge ${p.s === 'ok' ? 'ok' : p.s === 'warn' ? 'wait' : 'bad'}">${esc(tr('الشريك المشرف'))} <span data-nt>${esc(f0.partner_name)}</span> <span class="num">${p.n} / 10</span></span>` : ''}
      ${M[k.s] ? `<div class="note" style="margin-top:4px">${esc(tr(M[k.s]))}</div>` : ''}</div>`; };
  b.innerHTML = `<div class="row" style="gap:8px;flex-wrap:wrap;margin-bottom:8px"><button type="button" class="btn pri" id="acnew">${esc(tr('+ اختيار مكتب'))}</button></div>
    ${cur.map(e => `<div class="card"><div class="row" style="justify-content:space-between;align-items:flex-start;gap:8px;flex-wrap:wrap"><div><b data-nt>${esc(e.firm)}</b> · ${esc(tr(AC_ROLE[e.role]))} · ${esc(tr('السنة المالية'))} ${acYears(e)} ${e.over ? `<span class="badge bad">${esc(tr('انتهت المدة'))}</span>` : e.office_off && e.status === 'active' ? `<span class="badge bad">${esc(tr('المكتب موقوف في وعد، لا يطلع على شيء'))}</span>` : acBadge(AC_ST, e.status)}
          <div class="small muted">${esc(tr('رقم الترخيص'))} <span class="num" dir="ltr">${esc(e.firm_license)}</span> · ${esc(tr('ينتهي الاطلاع'))} ${acD(e.ends_on)}${e.status === 'active' ? ` · ${esc(tr('مرات الاطلاع'))} <span class="num">${e.opens}</span>${e.last_open ? ' · ' + esc(tr('آخرها')) + ' ' + acD(e.last_open) : ''}` : ''}</div>
          <div>${[[e.waiting, 'طلب ينتظركم'], [e.proposed, 'قيد مقترح'], [e.unread, 'جديد من المكتب']].filter(z => n0(z[0])).map(([n, l]) => `<span class="badge wait"><span class="num">${n}</span> ${esc(tr(l))}</span>`).join(' ')}</div>${ten(e)}${e.hold_note ? `<div class="note small">${esc(tr(e.hold_note))}</div>` : ''}</div>
        <div class="row" style="gap:6px;flex-wrap:wrap">${e.accepted_at ? `<a class="btn sm pri" href="#/acctfirm/${e.id}">${esc(tr('فتح'))}</a>` : ''}${e.status === 'owner_wait' && x.boss ? `<button type="button" class="btn sm pri" data-acap="${e.id}">${esc(tr('راجع الطلب'))}</button>` : ''}${e.status === 'active' && x.boss ? `<button type="button" class="btn sm" data-acxt="${e.id}">${esc(tr('تمديد'))}</button>` : ''}
          <button type="button" class="btn sm danger" data-acen="${e.id}">${esc(tr(e.status === 'active' ? 'إنهاء' : 'سحب الطلب'))}</button></div></div></div>`).join('') || `<div class="card"><p>${esc(tr('لم تختر مكتبا بعد. اختر من المكاتب المعتمدة في وعد، أو اطلب من مكتبك الحالي رمزه إن كان مسجلا.'))}</p></div>`}
    <div class="card"><h2>${esc(tr('إيداع القوائم المالية'))}</h2><p class="small">${esc(tr('تودع الشركة قوائمها المالية خلال ستة أشهر من نهاية سنتها المالية (المادة 17 فقرة 2 من نظام الشركات)، لدى المركز السعودي للأعمال عبر برنامج الإيداع الإلكتروني. وعد يذكرك ويجهز القوائم، والإيداع تقوم به أنت.'))}</p>
      <p>${esc(tr('السنة المنتهية في'))} <span class="num">${esc(dep.year_end)}</span> · ${esc(tr('آخر موعد للإيداع'))} <b class="num">${esc(dep.due)}</b> ${dep.due < today() ? `<span class="badge">${esc(tr('مضى'))}</span>` : ''}</p>
      <label class="row small" style="gap:8px"><input type="checkbox" id="acdp" style="width:auto;flex:none" ${dep.on ? 'checked' : ''}> ${esc(tr('منشأتي شركة تخضع لنظام الشركات، ذكرني بموعد الإيداع'))}</label></div>
    ${old.length ? `<details><summary>${esc(tr('ارتباطات سابقة'))} <span class="num">${old.length}</span></summary>${tbl([{ t: 'المكتب', h: e => e.accepted_at ? `<a href="#/acctfirm/${e.id}" data-nt>${esc(e.firm)}</a>` : `<span data-nt>${esc(e.firm)}</span>` }, { t: 'العمل', h: e => esc(tr(AC_ROLE[e.role])) + ' ' + acYears(e) }, { t: 'الحالة', h: e => acBadge(AC_ST, e.status) + ' ' + acD(e.ended_at) + (e.end_reason ? `<div class="small muted" data-nt>${esc(e.end_reason)}</div>` : '') }], old, { page: false })}</details>` : ''}`;
  $('#acnew', b).onclick = ev => acTry(ev.target, () => acPick(x));
  $('#acdp', b).onchange = async e => { try { await db.rpc('acct_deposit_set', { p_company: S.cid, p_on: e.target.checked }); toast(tr('تم الحفظ')); } catch (er) { toast(er.message); route(); } };
  $$('[data-acen]', b).forEach(z => z.onclick = () => acEnd(cur.find(e => e.id === z.dataset.acen), false, route));
  $$('[data-acxt]', b).forEach(z => z.onclick = () => { const e = cur.find(q => q.id === z.dataset.acxt); modal(tr('تمديد الاطلاع'), field('ينتهي الاطلاع في', acDate('d', e.ends_on, 'required')), { onOk: async f => { await db.rpc('acct_extend', { p_eng: e.id, p_ends: f.d }); route(); } }); });
  $$('[data-acap]', b).forEach(z => z.onclick = () => { const e = cur.find(q => q.id === z.dataset.acap);
    const d = modal(tr('الموافقة على اطلاع المكتب') + ' · ' + uT(e.firm), `<p>${esc(tr(AC_ROLE[e.role]))} · ${esc(tr('السنة المالية'))} ${acYears(e)} · ${esc(tr('ينتهي الاطلاع'))} ${acD(e.ends_on)}</p>${acConsent()}<p><button type="button" class="btn sm danger" id="acapn">${esc(tr('عدم الموافقة'))}</button></p>`,
      { ok: 'أوافق وأرسل', onOk: async f => { await db.rpc('acct_approve', { p_eng: e.id, p_ok: true, p_consent: !!f.consent }); toast(tr('أُرسل الطلب للمكتب')); route(); } });
    $('#acapn', d).onclick = () => acTry($('#acapn', d), async () => { await db.rpc('acct_approve', { p_eng: e.id, p_ok: false, p_consent: false }); d.close(); route(); }); });
};
const acConsent = () => `<div class="card" style="margin:8px 0"><b>${esc(tr('ما سيطلع عليه المكتب'))}</b>${acList(AC_SEE)}<b>${esc(tr('وما يحفظ حقكم'))}</b>${acList(AC_SURE)}<label class="row" style="flex-wrap:nowrap;gap:8px;align-items:flex-start"><input type="checkbox" name="consent" value="1" style="width:auto;flex:none;margin-top:4px"> <span>${esc(tr('قرأت ما سبق، وأوافق على اطلاع هذا المكتب عليه.'))}</span></label></div>`;
// choose an office (or type the code of the present one), then the engagement
async function acPick(x) {
  const all = await db.rpc('acct_offices', { p_company: S.cid });
  const card = o => `<div class="card" style="margin:6px 0"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap"><div><b data-nt>${esc(o.name)}</b> ${o.offers.map(k => `<span class="badge">${esc(tr(AC_ROLE[k]))}</span>`).join(' ')}<div class="small muted">${o.city ? `<span>${esc(tr(o.city))}</span> · ` : ''}${esc(tr('رقم الترخيص'))} <span class="num" dir="ltr">${esc(o.license_no)}</span></div>
      ${o.license_scope ? `<div class="small">${esc(tr('يشمل الترخيص'))}: <span data-nt>${esc(o.license_scope)}</span></div>` : ''}${o.about ? `<div class="small" data-nt>${esc(uT(o.about))}</div>` : ''}</div><button type="button" class="btn sm pri" data-aco="${o.id}">${esc(tr('اختيار'))}</button></div></div>`;
  const d = modal(tr('اختيار مكتب'), `<div class="row" style="gap:6px;align-items:flex-end;flex-wrap:wrap">${field('رمز مكتبك الحالي (إن كان مسجلا في وعد)', `<input id="accode" dir="ltr" maxlength="7" autocapitalize="characters" autocomplete="off">`)}<button type="button" class="btn" id="accb">${esc(tr('بحث'))}</button></div><div id="accr"></div>
    <h3>${esc(tr('المكاتب المعتمدة في وعد'))}</h3><p class="small muted">${esc(tr('تحقق فريق وعد يدويا من ترخيص كل مكتب عند قبوله. تأكد أنت أيضا من سريان الترخيص قبل التعاقد.'))}</p>${all.map(card).join('') || `<p class="muted">${esc(tr('لا توجد مكاتب معتمدة بعد. يستطيع مكتبك التقديم من صفحة مكاتب المحاسبة في موقع وعد.'))}</p>`}`, { wide: true });
  const bind = list => $$('[data-aco]', d).forEach(z => z.onclick = () => { const o = list.concat(all).find(q => q.id === z.dataset.aco); acForm(o, x); }); bind([]);
  $('#accb', d).onclick = () => acTry($('#accb', d), async () => { const r = await db.rpc('acct_offices', { p_company: S.cid, p_code: arDigits($('#accode', d).value || '-') }); $('#accr', d).innerHTML = r.map(card).join('') || `<p class="err">${esc(tr('لا يوجد مكتب معتمد بهذا الرمز'))}</p>`; bind(r); });
}
function acForm(o, x) {
  const cy = +today().slice(0, 4), r0 = o.offers[0], ys = []; for (let y = cy + 1; y >= cy - 5; y--) ys.push(y);
  const d = modal(tr('طلب إلى') + ' ' + uN(o.name), `<div class="fg">${field('العمل المطلوب', `<select name="role" id="acro">${o.offers.map(k => opt(k, tr(AC_ROLE[k]), r0)).join('')}</select>`)}${field('من السنة المالية', `<select name="fy_from">${ys.map(y => opt(y, y, cy)).join('')}</select>`)}${field('إلى السنة المالية', `<select name="fy_to">${ys.map(y => opt(y, y, cy)).join('')}</select>`)}
      ${field('ينتهي الاطلاع في', acDate('ends_on', ACP.addMonths(today(), 12), `min="${today()}" required`))}${field('من يتواصل معه المكتب', inp('contact_name', '', 'maxlength="150" required'))}${field('جواله', inp('contact_phone', '', 'maxlength="30" dir="ltr" inputmode="tel"'))}${field('نطاق العمل', '<textarea name="scope" rows="2" maxlength="1500"></textarea>', 'wide')}</div>
    <div id="acau"><h3>${esc(tr('تعيين مراجع الحسابات'))}</h3><p class="small muted">${esc(tr('يعيّن مراجع الحسابات الشركاء أو الجمعية العامة أو المساهمون، ويحددون أتعابه ومدة عمله ونطاقه (المادة 18 فقرة 1 من نظام الشركات). سجل هنا ما قرروه.'))}</p>
      <div class="fg">${field('من عيّنه', `<select name="appointed_by"><option value="">${esc(tr('اختر'))}</option>${Object.entries(AC_BY).map(([k, t]) => opt(k, tr(t))).join('')}</select>`)}${field('تاريخ التعيين', acDate('appointed_on', '', `max="${today()}"`))}${field('سنوات متتالية راجعها قبل ذلك', inp('prior_years', '0', 'type="number" min="0" max="40" inputmode="numeric"'))}
        ${field('الشريك المشرف على المراجعة', inp('partner_name', '', 'maxlength="150"'))}${field('سنوات إشرافه المتتالية قبل ذلك', inp('partner_prior', '0', 'type="number" min="0" max="40" inputmode="numeric"'))}</div></div>${acConsent()}${x.boss ? '' : `<p class="note small">${esc(tr('يُرسل الطلب للمكتب بعد موافقة المالك أو مدير النظام.'))}</p>`}`,
    { wide: true, ok: x.boss ? 'إرسال للمكتب' : 'رفعه للمالك', onOk: async f => { if (+f.fy_to < +f.fy_from) throw new Error(tr('السنة الأخيرة قبل الأولى'));
      if (ACP.clash(x.list.filter(e => e.firm_id === o.id), f.role, +f.fy_from, +f.fy_to)) throw new Error(tr('هذا المكتب يعمل معكم في العمل الآخر للسنة نفسها. لا يجمع مكتب واحد بين مسك الدفاتر ومراجعتها (المادة 20 فقرة 3 من نظام الشركات).'));
      const p = Object.assign({}, f, { firm: o.id }); delete p.consent; await db.rpc('acct_engage', { p_company: S.cid, p, p_consent: !!f.consent }); toast(tr(x.boss ? 'أُرسل الطلب للمكتب' : 'رُفع الطلب للمالك')); route(); } });
  const au = () => { $('#acau', d).hidden = $('#acro', d).value !== 'audit'; }; $('#acro', d).onchange = au; au();
}

/* ---------- «هل يلزم منشأتك مراجع حسابات؟» : art. 19 of the law and 7 and 8 of the regulation; figures from the books, editable ---------- */
const AC_WHY = { sole: 'هذه الأحكام في نظام الشركات تخص الشركات، والمؤسسة الفردية ليست شركة.', legalPartners: 'شركة تضامن كل شركائها أشخاص ذوو صفة اعتبارية.', articles: 'عقد التأسيس أو النظام الأساس يشترط مراجع حسابات.', partnership: 'شركة التضامن لا يلزمها إلا في الحالات المذكورة في المادة، ولم تختر منها شيئا.',
  listed: 'شركة مدرجة في السوق المالية.', debt: 'أصدرت أدوات دين أو صكوكا متداولة أو أسهما ممتازة أو قابلة للاسترداد.', otherLaw: 'يلزمها بذلك نظام آخر.', foreign: 'شركة أجنبية.', related: 'تملك في شركة أخرى أو تملك فيها شركة، وليست كلها متناهية الصغر أو صغيرة.', big: 'ليست متناهية الصغر ولا صغيرة في هذه السنة.', oneYear: 'لم يتحقق وصف متناهية الصغر أو الصغيرة في سنتين ماليتين متتاليتين.',
  ten: 'لا يلزمها بحكم الحجم، لكن شريكا أو أكثر يملكون 10% على الأقل طلبوا كتابة تعيين مراجع: يدعو المدير الشركاء للتصويت إذا وصل الطلب قبل نهاية السنة بثلاثين يوما على الأقل (المادة 8 من اللائحة التنفيذية).', smallFirst: 'تحقق وصف متناهية الصغر أو الصغيرة في أول سنة مالية منذ القيد.', smallTwo: 'تحقق وصف متناهية الصغر أو الصغيرة في سنتين ماليتين متتاليتين.' };
async function acNeed(b, x) {
  const y = +x.deposit.year_end.slice(0, 4), [a0, p0] = await Promise.all([db.rpc('acct_size', { p_company: S.cid, p_year: y }), db.rpc('acct_size', { p_company: S.cid, p_year: y - 1 })]);
  const fig = (k, l, v) => { const hit = v.entries > 0 || k.endsWith('staff'); return field(l, inp(k, hit ? Math.round(n0(v[k.slice(2)])) : '', 'type="number" min="0" inputmode="numeric"')); };
  const yr = (p, v, yy) => `<fieldset style="border:1px solid var(--line);border-radius:10px;padding:8px 12px;margin:8px 0"><legend class="small"><b>${esc(tr('السنة المالية'))} <span class="num">${yy}</span></b></legend><div class="fg">${fig(p + '_revenue', 'الإيرادات السنوية', v)}${fig(p + '_assets', 'مجموع الأصول', v)}${fig(p + '_staff', 'عدد الموظفين', v)}</div></fieldset>`;
  const ck = (k, t) => `<label class="row small" style="flex-wrap:nowrap;gap:8px;margin:6px 0;align-items:flex-start"><input type="checkbox" name="${k}" value="1" style="width:auto;flex:none;margin-top:3px"> <span>${esc(tr(t))}</span></label>`;
  b.innerHTML = `<div class="card"><p class="small muted">${esc(tr('أجب عن الأسئلة فيظهر الجواب ومادته. الأرقام من دفاترك في وعد إن وُجدت، وتستطيع تعديلها. الجواب للاسترشاد وليس رأيا قانونيا. للتحقق مع مستشارك.'))}</p>
    <form id="acq">${field('شكل المنشأة', `<select name="form">${opt('company', tr('شركة (ذات مسؤولية محدودة أو مساهمة أو مساهمة مبسطة)'))}${opt('partnership', tr('شركة تضامن'))}${opt('sole', tr('مؤسسة فردية'))}</select>`)}
      <div id="acqp" hidden>${ck('legalPartners', 'كل الشركاء أشخاص ذوو صفة اعتبارية (شركات مثلا)')}</div><div id="acqa">${ck('articles', 'عقد التأسيس أو النظام الأساس يشترط مراجع حسابات')}</div>
      <div id="acqc">${ck('listed', 'مدرجة في السوق المالية')}${ck('debt', 'أصدرت أدوات دين أو صكوكا متداولة، أو أسهما ممتازة أو قابلة للاسترداد')}${ck('otherLaw', 'يلزمها نظام آخر بتعيين مراجع حسابات')}${ck('foreign', 'شركة أجنبية')}${ck('related', 'تملك في شركة أخرى، أو تملك فيها شركة')}<div id="acqr" hidden style="margin-inline-start:24px">${ck('relatedSmall', 'كل هذه الشركات متناهية الصغر أو صغيرة')}</div>${ck('first', 'هذه أول سنة مالية منذ قيدها في السجل التجاري')}
        ${yr('n', a0, y)}<div id="acprev">${yr('p', p0, y - 1)}</div><p class="small muted">${esc(tr('متناهية الصغر أو صغيرة: يتحقق فيها اثنان من ثلاثة: إيرادات سنوية لا تزيد على 10 ملايين ريال، وأصول لا تزيد على 10 ملايين ريال، وموظفون لا يزيدون على 49 (المادة 7 فقرة 1 من اللائحة التنفيذية).'))}</p>
        ${ck('ten', 'شركاء يملكون 10% على الأقل من الحصص أو الأسهم التي لها حق التصويت طلبوا كتابة تعيين مراجع')}</div></form><div id="acres" role="status"></div></div>`;
  const f = $('#acq', b), figs = p => ({ revenue: f[p + '_revenue'].value, assets: f[p + '_assets'].value, staff: f[p + '_staff'].value });
  const draw = () => { const a = { form: f.form.value, now: figs('n'), prev: figs('p') }; ['legalPartners', 'articles', 'listed', 'debt', 'otherLaw', 'foreign', 'related', 'relatedSmall', 'first', 'ten'].forEach(k => { a[k] = f[k].checked; });
    $('#acqp', b).hidden = a.form !== 'partnership'; $('#acqa', b).hidden = a.form === 'sole'; $('#acqc', b).hidden = a.form !== 'company'; $('#acqr', b).hidden = !a.related; $('#acprev', b).hidden = a.first;
    const r = ACP.need(a), H = { yes: ['يلزم منشأتك مراجع حسابات', 'bad'], no: ['لا يلزم منشأتك مراجع حسابات', 'ok'], vote: ['لا يلزم بحكم الحجم، ويلزم التصويت على طلب الشركاء', 'wait'], out: ['لا تنطبق هذه المواد على المؤسسة الفردية', ''], more: ['أكمل الأرقام ليظهر الجواب', ''] }[r.r];
    $('#acres', b).innerHTML = `<div class="note" style="margin-top:10px"><span class="badge ${H[1]}">${esc(tr(H[0]))}</span>${r.why.map(([art, w]) => `<div style="margin-top:6px">${esc(tr(AC_WHY[w]))} <span class="small muted">${esc(tr('نظام الشركات، المادة'))} <span class="num" dir="ltr">${esc(art)}</span></span></div>`).join('')}<div class="small muted" style="margin-top:6px">${esc(tr('للتحقق مع مستشارك'))}</div></div>
      ${r.r === 'no' && a.form === 'company' ? `<p class="small">${esc(tr('مع إيداع القوائم تُقدم إفادة بأن شرط المراجع لا ينطبق، وأن أحدا من الشركاء المالكين 10% لم يطلبه (المادة 7 فقرة 2 من اللائحة التنفيذية).'))} ${esc(tr('آخر يوم لطلبهم عن السنة الجارية'))} <span class="num">${esc(ACP.askBy(ACP.addMonths(x.deposit.year_end, 12)))}</span></p><button type="button" class="btn pri" id="acdraft">${esc(tr('مسودة الإفادة'))}</button>` : ''}`;
    if ($('#acdraft', b)) $('#acdraft', b).onclick = () => printWith(auditExemptDoc(y, a, acFyEnd(y, (S.company || {}).fy_end_month)), '@page{size:A4;margin:12mm}'); };
  f.oninput = draw; f.onsubmit = e => e.preventDefault(); draw();
}
