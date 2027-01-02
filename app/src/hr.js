'use strict';
/* ===== first-run checklist for a new owner ===== */
/* ===== my requests ===== */
const LEAVE_TYPES = async () => cache.lt || (cache.lt = await db.get('leave_types', { order: 'code' }));
VIEWS['#/requests'] = async (page, arg, q) => {
  if (!S.emp) { page.innerHTML = noEmpNote(); return; }
  const [rs, bal, cpr, ecats] = await Promise.all([db.get('requests', { employee_id: 'eq.' + S.emp, order: 'created_at.desc' }), leaveBalance(), db.rpc('my_purchase_allowed', { p_company: S.cid }).catch(() => false),
    db.get('expense_policies', { company_id: 'eq.' + S.cid, select: 'category,per_claim' }).catch(() => [])]);
  S.ecats = ecats;
  S.canPR = cpr === true;
  const lt = await LEAVE_TYPES(); const ltn = {}; lt.forEach(l => ltn[l.code] = l.name_ar);
  page.innerHTML = `<div class="head"><div><h1>طلباتي</h1><div class="muted">رصيد الإجازة السنوية المتراكم: <b class="num">${bal.left}</b> يوما · <span>الاستحقاق ${bal.ent} يوما في السنة (م109)</span></div></div><button class="btn pri" id="nr">طلب جديد</button></div>
    ${tbl([{ t: 'النوع', h: r => esc(KIND[r.kind] + (r.sub ? ' · ' + leaveLbl(r, ltn) : '')) + `<div class="mob">${badge(r.status)}</div>` }, { t: 'من', h: r => fdate(r.from_date) }, { t: 'إلى', h: r => fdate(r.to_date) },
      { t: 'أيام/مبلغ', r: 1, h: r => r.amount != null ? money(r.amount) : (r.days || (r.payload && r.payload.hours ? r.payload.hours + ' س' : '—')) },
      { t: 'الحالة', h: r => badge(r.status) + (r.status === 'pending' ? ` <span class="muted small">${esc(tr('عند'))} ${esc(tr(STEP[r.route[r.step]] || ''))} · ${esc(waitTxt(r.step_at))}</span>` : '') },
      { t: '', h: r => r.status === 'pending' && r.kind !== 'move' && !(r.kind === 'resign' && (Date.now() - new Date(r.created_at)) > 7 * 864e5) ? `<button class="btn sm" data-cancel="${r.id}">${r.kind === 'resign' ? 'العدول عن الاستقالة' : 'إلغاء'}</button>` : '' }], rs, { empty: 'لا توجد طلبات بعد', onRow: true })}`;
  page.insertAdjacentHTML('beforeend', '<div id="swb"></div>'); if (typeof swapsBox === 'function') swapsBox($('#swb', page), 'mine');
  bindRows(page, rs, r => requestDetail(r)); nurMine(page, rs);
  $$('[data-cancel]', page).forEach(b => b.onclick = async ev => { ev.stopPropagation(); if (!await confirmBox('إلغاء الطلب', 'هل تريد إلغاء هذا الطلب؟', 'إلغاء الطلب')) return; try { await db.rpc('cancel_request', { p_id: b.dataset.cancel }); toast('أُلغي الطلب'); route(); } catch (e) { toast(e.message); } });
  $('#nr', page).onclick = () => newRequest(lt);
  if (q && q.get('new')) { history.replaceState(null, '', '#/requests'); setTimeout(() => newRequest(lt), 0); }   // from the calendars
  if (typeof rfButton === 'function') rfButton(page);   // the company's own request forms (0190)
};
const leaveLbl = (r, ltn) => (ltn[r.sub] || r.sub) + (r.payload && r.payload.abroad ? ' · ' + tr('خارج المملكة') : '');
const SEHA_INQUIRY = 'https://www.seha.sa/#/inquiries/slenquiry';
const sickText = p => `${esc(tr('المستخدم في سنتك المرضية'))}: <b class="num">${p.used_days}</b> / <span class="num">120</span> ${esc(tr('يوم'))} · ${esc(tr('بدأت في'))} ${fdate(p.year_start)}<br>${esc(tr('هذا الطلب'))}: <b class="num">${p.full_days}</b> ${esc(tr('بأجر كامل'))} · <b class="num">${p.part_days}</b> ${esc(tr('بثلاثة أرباع الأجر'))} · <b class="num">${p.unpaid_days}</b> ${esc(tr('بدون أجر'))}${p.over_days ? ` · <span class="bad"><b class="num">${p.over_days}</b> ${esc(tr('تتجاوز 120 يوما'))}</span>` : ''}<div class="muted">${esc(tr('حسب المادة 117 من نظام العمل، ويُخصم الفرق في مسير الراتب بعد الاعتماد.'))}</div>`;
async function sickBox(r) {
  if (!(r.kind === 'leave' && r.sub === 'sick' && r.from_date)) return '';
  const p = (await db.rpc('sick_preview', { p_emp: r.employee_id, p_from: r.from_date, p_to: r.to_date }).catch(() => []))[0], pl = r.payload || {}, s = (pl.seha || {}).status, hr = isHR();
  const e = hr ? (r._emp && r._emp.national_id ? r._emp : (await employeesMap())[r.employee_id]) || {} : {};
  const st = s === 'ok' ? `<span class="badge ok">${esc(tr('مطابقة في منصة صحة'))}</span>` : s === 'bad' ? `<span class="badge bad">${esc(tr('غير مطابقة في منصة صحة'))}</span>` : `<span class="badge wait">${esc(tr('لم يُتحقق منها بعد'))}</span>`;
  return `<div class="card" style="margin:10px 0;padding:10px 12px"><b class="small">${esc(tr('الإجازة المرضية'))}</b> ${pl.doc_ref ? st : ''}${p ? `<div class="small" style="margin-top:6px">${sickText(p)}</div>` : ''}
    ${hr && pl.doc_ref && ['pending', 'approved'].includes(r.status) ? `<div class="small muted" style="margin-top:8px">${esc(tr('أدخل رمز الخدمة ورقم الهوية في صفحة الاستعلام الرسمية، ثم سجّل النتيجة هنا.'))}</div>
    <div class="row" style="gap:6px;margin-top:6px;flex-wrap:wrap"><a class="btn sm" id="skl" href="${SEHA_INQUIRY}" target="_blank" rel="noopener">${esc(tr('فتح الاستعلام في منصة صحة'))}</a><button type="button" class="btn sm" data-skc="${esc(pl.doc_ref)}">${esc(tr('نسخ رمز الخدمة'))}</button>${e.national_id ? `<button type="button" class="btn sm" data-skc="${esc(e.national_id)}">${esc(tr('نسخ رقم الهوية'))}</button>` : ''}<button type="button" class="btn sm" id="skok">${esc(tr('مطابقة'))}</button><button type="button" class="btn sm danger" id="skbad">${esc(tr('غير مطابقة'))}</button></div>` : ''}</div>`;
}
function bindSick(d, r) {
  $$('[data-skc]', d).forEach(b => b.onclick = async () => { try { await navigator.clipboard.writeText(b.dataset.skc); toast(tr('نُسخ')); } catch (e) { toast(b.dataset.skc); } });
  [['#skok', true], ['#skbad', false]].forEach(([id, ok]) => { const b = $(id, d); if (b) b.onclick = async () => { try { await db.rpc('sick_verify', { p_id: r.id, p_ok: ok }); toast(tr('تم الحفظ')); d.close(); route(); } catch (e) { toast(e.message); } }; });
}
const EXAM_MODE = { approved: 'سنة غير معادة، إجازة بأجر كامل', repeat: 'سنة دراسية معادة، بدون أجر', own: 'من رصيد الإجازة السنوية' };
const EVENT_LEAVES = { marriage: 'تُحتسب 5 أيام من تاريخ الزواج، م113', death: 'تُحتسب 5 أيام من تاريخ الوفاة، م113', death2: 'تُحتسب 3 أيام من تاريخ الوفاة، م113', birth: '3 أيام تؤخذ خلال 7 أيام من تاريخ الولادة، م113', iddah: 'تبدأ من تاريخ الوفاة ولا تقل عن 4 أشهر و10 أيام، م160', iddahn: '15 يوما من تاريخ الوفاة، م160' };
function newRequest(lt) {
  const g = S.myEmp && S.myEmp.gender;
  const leaveOpts = lt.filter(l => !l.gender || l.gender === g).map(l => opt(l.code, l.name_ar + (l.article ? ' (' + l.article + ')' : '')) + (l.code === 'annual' ? opt('annual_out', tr('إجازة سنوية خارجية') + ' (' + l.article + ')') : '')).join('');
  modal('طلب جديد', `<div class="fg">${field('نوع الطلب', `<select name="kind" id="rk">${Object.entries(Object.assign({ leave: 'إجازة', permit: 'استئذان' }, S.company && S.company.att_enabled ? { punch: 'نسيان بصمة' } : {}, { advance: 'سلفة', expense: 'مطالبة مصروفات' }, S.canPR ? { purchase: 'طلب شراء' } : {}, { trip: 'رحلة عمل (انتداب)' }, { overtime: 'عمل إضافي (موافقة مسبقة)', remote: 'عمل عن بعد' }, { cert: 'خطاب (تعريف، سفارة، بنك)' }, S.myEmp && S.myEmp.ticket_every ? { ticket: 'تذكرة سفر' } : {}, S.myEmp && S.myEmp.is_saudi === false ? { visa: 'تأشيرة خروج وعودة' } : {}, S.company && S.company.att_enabled ? { swap: 'تبديل وردية مع زميل' } : {}, { resign: 'استقالة' })).map(([k, t]) => opt(k, t)).join('')}</select>`)}
    <div data-k="leave">${field('نوع الإجازة', `<select name="sub">${leaveOpts}</select>`)}</div>
    <div data-k="leave permit">${field('من / التاريخ', `<input type="date" name="from" value="${today()}">`)}</div>
    <div data-k="punch">${field('يوم البصمة المنسية', `<input type="date" name="pday" value="${today()}" max="${today()}">`)}</div>
    <div data-k="punch">${field('وقت الحضور', `<input type="time" name="pin">`)}</div>
    <div data-k="punch">${field('وقت الانصراف', `<input type="time" name="pout">`)}</div>
    <div data-k="punch" class="wide"><p class="muted small" style="margin:0">اكتب الوقت الذي نسيت بصمته (الحضور أو الانصراف أو كليهما). بعد اعتماده يُصحَّح سجل حضورك تلقائيا. خلال 30 يوما من اليوم.</p></div>
    <div data-k="permit punch" class="wide"><p class="small" id="limh" style="margin:0"></p></div>
    <div data-k="leave">${field('إلى', `<input type="date" name="to" value="${today()}">`)}</div>
    <div data-k="visa ticket">${field('تاريخ السفر', `<input type="date" name="tfrom" value="${today()}">`)}</div>
    <div data-k="visa">${field('تاريخ العودة', `<input type="date" name="tto" value="${today()}">`)}</div>
    <div data-k="annual" class="wide"><label class="row small" style="gap:6px;margin:0"><input type="checkbox" name="ladv" style="width:auto">${esc(tr('أرغب في صرف أجر الإجازة قبل بدايتها (م109)'))}</label></div>
    <div data-k="leave" class="wide" id="trvw" hidden><div class="card" style="margin:0;padding:10px 12px"><b class="small">${esc(tr('السفر مع الإجازة'))}</b>
      <div id="tkw" hidden><label class="row small" style="gap:6px;margin:6px 0 0"><input type="checkbox" name="wt" style="width:auto">${esc(tr('أحتاج تذكرة السفر المستحقة'))}</label></div>
      <div id="vzw" hidden><label class="row small" style="gap:6px;margin:6px 0 0"><input type="checkbox" name="wv" style="width:auto">${esc(tr('أحتاج تأشيرة خروج وعودة'))}</label></div></div></div>
    <div data-k="tkt">${field('التذكرة', `<select name="tmode">${opt('ticket', tr('تذكرة تحجزها المنشأة'))}${opt('cash', tr('بدل نقدي'))}</select>`)}</div>
    <div data-k="tkt">${field('عدد المسافرين', inp('tpers', (S.myEmp || {}).ticket_persons || 1, 'type="number" min="1" max="' + ((S.myEmp || {}).ticket_persons || 1) + '"'))}</div>
    <div data-k="tkt" class="wide"><p class="muted small" id="tkh" style="margin:0"></p></div>
    <div data-k="vz">${field('نوع التأشيرة', `<select name="vtype">${opt('single', tr('خروج وعودة مفردة'))}${opt('multiple', tr('خروج وعودة متعددة'))}</select>`)}</div>
    <div data-k="vz" class="wide"><p class="muted small" style="margin:0">${esc(tr('تصدرها الموارد البشرية بعد الاعتماد، ويُسجَّل رقمها وآخر موعد للعودة في طلبك.'))}</p></div>
    <div data-k="abroad" class="wide">${field('بلد الوجهة', inp('dest', '', 'id="rdest" maxlength="120"'))}<p class="muted small" style="margin:4px 0 0">${esc(tr('تُحسب من رصيد إجازتك السنوية مثل الإجازة الداخلية.'))}</p></div>
    <div data-k="sick" class="wide"><p class="small" id="skh" style="margin:0"></p></div>
    ${S.emp && (!plainEmp() || S.hasTeam) ? `<div data-k="annual" class="wide">${field('من ينوب عنك في الاعتمادات أثناء إجازتك (اختياري)', `<select name="deleg" id="rqdel"><option value="">—</option></select>`)}<p class="muted small" style="margin:4px 0 0">${esc(tr('عند اعتماد الإجازة يبدأ التفويض تلقائيا لتواريخها، ويعتمد زميلك ما كان سيصلك.'))}</p></div>` : ''}
    <div data-k="annual" class="wide"><p class="muted small" style="margin:0">العطل الرسمية داخل الإجازة السنوية لا تُحسب من رصيدك، وتُمدَّد الإجازة بقدرها (م24 من اللائحة التنفيذية).</p><p class="small" id="andh" style="margin:4px 0 0"></p></div>
    <div data-k="exam" class="wide">${field('حالة الدراسة (م115)', `<select name="exam_mode">${opt('approved', EXAM_MODE.approved)}${opt('repeat', EXAM_MODE.repeat)}</select>`)}<p class="muted small" style="margin:4px 0 0">أيام الاختبارات إجازة بأجر كامل بعدد أيام الاختبار الفعلية، عدا اختبارات السنة المعادة فبدون أجر. قدّم الطلب قبل 15 يوما على الأقل، ويسقط الأجر إذا ثبت عدم أداء الامتحان.</p></div>
    <div data-k="comp" class="wide"><p class="muted small" id="comph" style="margin:0"></p></div>
    <div data-k="doc" class="wide"><div><label id="doch"></label><input type="file" name="files" id="rqf" multiple accept="image/*,application/pdf"></div><div id="refw" style="margin-top:8px"><label id="refh" for="rqref"></label><input name="doc_ref" id="rqref" dir="ltr" maxlength="40" autocomplete="off"></div><p class="muted small" style="margin:4px 0 0">${esc('صورة أو PDF (حتى 3 ميجابايت للملف). تراه الموارد البشرية فقط.')}</p></div>
    <div data-k="event" class="wide">${field('تاريخ الواقعة (الزواج/الوفاة/الولادة)', `<input type="date" name="event" value="${today()}">`)}<p class="muted small" id="evh" style="margin:4px 0 0"></p></div>
    <div data-k="permit">${field('عدد الساعات (حتى 4)', `<input name="hours" type="number" step="0.5" min="0.5" max="4" value="1">`)}</div>
    <div data-k="permit" class="wide"><p class="muted small" style="margin:0">بعد اعتماده يغطي الاستئذان التأخير أو الخروج المبكر في يومه بقدر ساعاته، فلا يُخصم.</p></div>
    <div data-k="purchase" class="wide"><label class="row small" style="gap:6px;margin:0 0 6px"><input type="checkbox" name="pcapex" style="width:auto"> ${esc(tr('شراء رأسمالي (أصل ثابت): يُفحص على الموازنة الرأسمالية'))}</label></div>
    <div data-k="purchase" class="wide"><div class="tw"><table class="lines"><thead><tr><th>${esc(tr('الصنف أو الخدمة المطلوبة'))}</th><th>${esc(tr('الكمية'))}</th><th>${esc(tr('السعر التقديري'))}</th></tr></thead><tbody id="prl">${[0, 1, 2].map(prRow).join('')}</tbody>
      <tfoot><tr><td colspan="2">${esc(tr('الإجمالي التقديري'))}</td><td class="num" id="prt">0.00</td></tr></tfoot></table></div><button type="button" class="btn sm" id="pra" style="margin-top:6px">+ ${esc(tr('بند'))}</button></div>
    <div data-k="purchase">${field('مطلوب بتاريخ', `<input type="date" name="pneed" min="${today()}">`)}</div>
    <div data-k="purchase" class="wide"><p class="muted small" style="margin:0">${esc(tr('يمر الطلب على مديرك ثم المالية ثم المدير العام، وبعد اعتماده يصدر قسم المشتريات أمر الشراء. اكتب الغرض في الملاحظات.'))}</p></div>
    <div data-k="trip">${field('الوجهة (المدينة / الدولة)', inp('tdest', '', 'maxlength="120"'))}</div>
    <div data-k="trip">${field('الغرض من الرحلة', inp('tpurp', '', 'maxlength="300"'))}</div>
    <div data-k="trip">${field('تاريخ الذهاب', `<input type="date" name="trfrom" value="${today()}">`)}</div>
    <div data-k="trip">${field('تاريخ العودة', `<input type="date" name="trto" value="${today()}">`)}</div>
    <div data-k="trip">${field('التنقل', `<select name="ttrans">${opt('none', tr('لا يحتاج'))}${opt('ticket', tr('تذكرة تحجزها المنشأة'))}${opt('car', tr('سيارة المنشأة أو سيارتي'))}</select>`)}</div>
    <div data-k="trip"><label class="row small" style="gap:6px;margin-top:26px"><input type="checkbox" name="tabroad" style="width:auto"> ${esc(tr('خارج المملكة'))}</label></div>
    <div data-k="trip" class="wide"><p class="small" id="trph" style="margin:0"></p></div>
    <div data-k="expense trip purchase ticket" class="wide"><label for="rqr">${esc(tr('الإيصال أو الفاتورة (اختياري)'))}</label><input type="file" id="rqr" multiple accept="image/*,application/pdf"><p class="muted small" style="margin:4px 0 0">${esc(tr('صورة أو PDF، حتى 5 ملفات. يراه مديرك المباشر والمالية والموارد البشرية.'))}</p></div>
    <div data-k="swap">${field('الزميل', '<select name="swwith" id="sww"><option value="">…</option></select>')}</div>
    <div data-k="swap">${field('يوم التبديل', `<input type="date" name="swday" value="${addDays(today(), 1)}" min="${today()}">`)}</div>
    <div data-k="swap" class="wide"><p class="muted small" style="margin:0">${esc(tr('تتبادل ورديتك مع زميلك في هذا اليوم. يوافق الزميل أولا، ثم يعتمد مديرك أو الموارد البشرية، فيتغيّر جدول الورديات لكما تلقائيا.'))}</p></div>
    <div data-k="overtime">${field('يوم العمل الإضافي', `<input type="date" name="otday" value="${today()}">`)}</div>
    <div data-k="overtime">${field('عدد الساعات', `<input name="othours" type="number" step="0.5" min="0.5" max="12" value="2">`)}</div>
    <div data-k="overtime" class="wide">${field('سبب العمل الإضافي', inp('otwhy', '', 'maxlength="300"'))}<p class="muted small" style="margin:4px 0 0">${esc(tr('يُطلب قبل العمل أو خلال 7 أيام بعده. بعد اعتماده يُحتسب إضافي ذلك اليوم تلقائيا بقدر هذه الساعات، ولا يزيد على ما سجّلته في الحضور. أجر الساعة الإضافية = أجر الساعة الفعلي + 50% من أجر الساعة الأساسي (م107).'))}</p></div>
    <div data-k="remote">${field('من', `<input type="date" name="rmfrom" value="${today()}" min="${today()}">`)}</div>
    <div data-k="remote">${field('إلى', `<input type="date" name="rmto" value="${today()}" min="${today()}">`)}</div>
    <div data-k="remote">${field('مكان العمل', inp('rmplace', '', `maxlength="120" placeholder="${esc(tr('المنزل، مدينة أخرى…'))}"`))}</div>
    <div data-k="remote">${field('السبب', inp('rmwhy', '', 'maxlength="300"'))}</div>
    <div data-k="remote" class="wide"><p class="muted small" style="margin:0">${esc(tr('حتى 30 يوما في الطلب. في الأيام المعتمدة تسجّل حضورك من «حضوري» دون التحقق من موقع العمل.'))}</p></div>
    <div data-k="advance expense">${field('المبلغ', `<input name="amount" type="number" step="0.01" min="0">`)}</div>
    <div data-k="expense">${field('فئة المصروف', `<select name="ecat"><option value="">${esc(tr('عام'))}</option>${(S.ecats || []).map(c => opt(c.category, uN(c.category) + (c.per_claim ? ' · ' + tr('حتى') + ' ' + c.per_claim : ''), '')).join('')}</select>`)}</div>
    <div data-k="cert">${field('الخطاب', `<select name="lkind">${['salary', 'employment', 'embassy', 'bank'].map(k => opt(k, tr(LTR_KIND[k]))).join('')}</select>`)}</div>
    <div data-k="cert">${field('لغة الخطاب', `<select name="llang">${opt('ar', 'عربي')}${opt('en', 'إنجليزي')}</select>`)}</div>
    <div data-k="cert">${field('موجّه إلى', '<input name="lto" list="ltol" maxlength="150" placeholder="' + esc(tr('إلى من يهمه الأمر')) + '"><datalist id="ltol">' + LETTER_TO.flatMap(g => g[1]).map(([a, en]) => `<option value="${esc(a)}"><option value="${esc(en)}">`).join('') + '</datalist>')}</div>
    <div data-k="certe">${field('تاريخ السفر', '<input type="date" name="lfrom">')}</div><div data-k="certe">${field('تاريخ العودة', '<input type="date" name="luntil">')}</div><div data-k="certe" class="wide">${field('الغرض من السفر', inp('lpurp', '', 'maxlength="200" placeholder="' + esc(tr('سياحة، زيارة…')) + '"'))}</div>
    <div data-k="cert" class="wide"><p class="muted small" style="margin:0">${esc(tr('يصدر الخطاب تلقائيا برقم مرجعي فور اعتماد الطلب، وتطبعه من هنا أو من «ملفي».'))}</p></div>
    <div data-k="advance">${field('عدد الأقساط', `<input name="inst" type="number" min="1" max="24" value="1">`)}</div>
    <div data-k="advance" class="wide"><p class="muted small" id="advh" style="margin:0"></p></div>
    <div data-k="advx" class="wide"><label class="row small" style="gap:6px;margin:0"><input type="checkbox" name="over10" style="width:auto"> <span id="advx"></span></label></div>
    <div data-k="resign" class="wide"><div class="note">حسب المادة 79 مكرر: لا يُحدد للاستقالة تاريخ مؤجل، وتنتهي العلاقة من تاريخ قبولها. وإذا لم يُرد عليها خلال 30 يوما تُعد مقبولة. ويحق لك العدول عنها خلال 7 أيام من تقديمها. تبقى ملتزما بالعمل خلال هذه المدة.</div><div class="note">وإن كان عقدك غير محدد المدة فمهلة الإشعار 30 يوما (م75)، ما لم تتفق مع المنشأة على آخر يوم عمل قبلها.</div></div>
    ${field('ملاحظات', `<textarea name="note" rows="2"></textarea>`, 'wide')}</div>`, {
    ok: 'إرسال', onOk: async f => {
      const k = f.kind, a = { p_company: S.cid, p_kind: k, p_note: blank(f.note), p_payload: {} }, abroad = k === 'leave' && f.sub === 'annual_out';
      const days = { leave: [f.from, f.to], permit: [f.from], punch: [f.pday], trip: [f.trfrom, f.trto], overtime: [f.otday], remote: [f.rmfrom, f.rmto], visa: [f.tfrom, f.tto] }[k] || [];   // 0396: Rasheed leaves empty what was not said
      if (days.some(d => !d)) throw new Error(tr(days.length > 1 ? 'حدد تاريخ البداية والنهاية' : 'حدد التاريخ'));
      if ((k === 'permit' && !(+f.hours > 0)) || (k === 'overtime' && !(+f.othours > 0))) throw new Error(tr('حدد عدد الساعات'));
      if (abroad) { f.sub = 'annual'; if ((f.dest || '').trim().length < 2) throw new Error(tr('اكتب بلد الوجهة')); }
      if (k === 'leave') { Object.assign(a, { p_sub: f.sub, p_from: f.from, p_to: f.to }); if (EVENT_LEAVES[f.sub] || f.sub === 'maternity') a.p_payload = { event_date: f.event }; if (f.sub === 'exam') a.p_payload = { exam_mode: f.exam_mode };
        const ltx = lt.find(l => l.code === f.sub), fl = [...($('#rqf').files || [])];
        if (ltx && ltx.doc_label && !fl.length) throw new Error(tr('أرفق المستند المطلوب') + ': ' + docLabel(ltx));
        const ref = (f.doc_ref || '').replace(/\s/g, '');
        if (ltx && ltx.ref_required && ref.length < 5) throw new Error(tr('اكتب') + ' ' + refLabel(ltx));
        if (ref && ltx && ltx.ref_label) a.p_payload = Object.assign({}, a.p_payload, { doc_ref: ref });
        if (abroad) a.p_payload = Object.assign({}, a.p_payload, { abroad: true, dest: f.dest.trim() });
        if (fl.length) a.p_payload = Object.assign({}, a.p_payload, { files: await Promise.all(fl.slice(0, 5).map(readAttachment)) }); }
      if (k === 'leave' && f.sub === 'annual' && f.ladv) a.p_payload = Object.assign({}, a.p_payload, { adv: true });
      if (k === 'leave' && f.deleg) a.p_payload = Object.assign({}, a.p_payload, { delegate_to: f.deleg });   // 0303: the delegation starts when the leave is approved
      if (k === 'leave') { if (f.wt) a.p_payload = Object.assign({}, a.p_payload, { ticket: { mode: f.tmode, persons: +f.tpers || 1 } }); if (f.wv) a.p_payload = Object.assign({}, a.p_payload, { visa: { type: f.vtype } }); }
      if (k === 'ticket') Object.assign(a, { p_from: blank(f.tfrom), p_payload: { mode: f.tmode, persons: +f.tpers || 1 } });
      if (k === 'visa') Object.assign(a, { p_from: f.tfrom, p_to: f.tto, p_payload: { visa_type: f.vtype } });
      if (k === 'permit') Object.assign(a, { p_from: f.from, p_to: f.from, p_payload: { hours: +f.hours } });
      if (k === 'punch') { if (!f.pin && !f.pout) throw new Error('اكتب وقت الحضور أو الانصراف'); Object.assign(a, { p_from: f.pday, p_payload: { in: f.pin || null, out: f.pout || null } }); }
      if (k === 'purchase') { const ls = $$('#prl tr').map(tr => ({ desc: (PR_SEEN.get($('[data-p=d]', tr).value.trim()) || {}).name || $('[data-p=d]', tr).value.trim(), sku: prSku($('[data-p=d]', tr).value), qty: +$('[data-p=q]', tr).value, price: +($('[data-p=p]', tr).value || 0) })).filter(l => l.desc);
        if (!ls.length) throw new Error('أضف بندا واحدا على الأقل'); if (ls.some(l => !(l.qty > 0))) throw new Error('الكمية أكبر من صفر');
        Object.assign(a, { p_from: blank(f.pneed), p_payload: Object.assign({ lines: ls }, f.pcapex ? { capex: 'true' } : {}) }); }
      if (k === 'trip') { if (!(f.tdest || '').trim()) throw new Error(tr('اكتب وجهة الرحلة')); if (!(f.tpurp || '').trim()) throw new Error(tr('اكتب الغرض من الرحلة'));
        Object.assign(a, { p_from: f.trfrom, p_to: f.trto, p_payload: { dest: f.tdest.trim(), purpose: f.tpurp.trim(), abroad: !!f.tabroad, transport: f.ttrans } }); }
      if (k === 'overtime') { if (!(f.otwhy || '').trim()) throw new Error(tr('اكتب سبب العمل الإضافي')); Object.assign(a, { p_from: f.otday, p_payload: { hours: +f.othours, reason: f.otwhy.trim() } }); }
      if (k === 'remote') { if (!(f.rmwhy || '').trim()) throw new Error(tr('اكتب سبب العمل عن بعد')); Object.assign(a, { p_from: f.rmfrom, p_to: f.rmto, p_payload: { reason: f.rmwhy.trim(), place: (f.rmplace || '').trim() } }); }
      if (k === 'advance' || k === 'expense') { if (!(+f.amount > 0)) throw new Error('أدخل المبلغ'); a.p_amount = +f.amount; if (k === 'advance') a.p_payload = Object.assign({ inst: +f.inst || 1 }, f.over10 ? { over10: 'true' } : {}); if (k === 'expense' && f.ecat) a.p_payload = { cat: f.ecat }; }
      if (k === 'cert') { if (f.lkind === 'embassy' && (!f.lfrom || !f.luntil || f.luntil < f.lfrom)) throw new Error(tr('حدد تاريخ السفر والعودة لخطاب السفارة'));
        a.p_payload = { ltr: Object.assign({ kind: f.lkind, lang: f.llang, to: (f.lto || '').trim() }, f.lkind === 'embassy' ? { from: f.lfrom, until: f.luntil, purpose: (f.lpurp || '').trim() } : {}) }; }
      if (k === 'swap') { if (!f.swwith) throw new Error(tr('اختر الزميل')); await db.rpc('swap_ask', { p_company: S.cid, p_with: f.swwith, p_day: f.swday, p_note: blank(f.note) }); toast(tr('أُرسل الطلب إلى زميلك')); route(); return; }
      if (['expense', 'trip', 'purchase', 'ticket'].includes(k)) { const fl = [...($('#rqr').files || [])]; if (fl.length) a.p_payload = Object.assign({}, a.p_payload, { files: await Promise.all(fl.slice(0, 5).map(readAttachment)) });
        if (rcpt) a.p_payload = Object.assign({}, a.p_payload, { receipt: rcpt }); }
      await db.rpc('submit_request', a); toast('أُرسل الطلب'); route();
    }
  });
  const D = $('#dlg'), gross = S.myEmp ? n0(S.myEmp.basic) + n0(S.myEmp.housing) + n0(S.myEmp.transport) : 0;
  if ($('#rqdel', D)) db.rpc('delegation_people', { p_company: S.cid }).then(ps => { const me = S.session.user.id, sel = $('#rqdel', D); if (sel) sel.insertAdjacentHTML('beforeend', (ps || []).filter(p => p.user_id !== me).map(p => opt(p.user_id, uN(p.name))).join('')); }).catch(() => {});
  // a photographed invoice fills the expense amount; what it said goes with the request for the approvers (0160)
  let rcpt = null; if (typeof receiptReader === 'function') receiptReader($('#rqr', D), z => { rcpt = z; if ($('#rk', D).value === 'expense' && z.total != null) D.querySelector('[name=amount]').value = z.total; });
  const sync = () => {
    if (!$('#rk', D)) return;   // the dialog now shows another form
    const k = $('#rk').value, rawSub = D.querySelector('[name=sub]').value, sub = rawSub === 'annual_out' ? 'annual' : rawSub, ev = k === 'leave' && EVENT_LEAVES[sub];
    const advP = r2(n0(D.querySelector('[name=amount]').value) / Math.max(1, +D.querySelector('[name=inst]').value || 1)), advX = k === 'advance' && !!(S.company || {}).advance_over10 && gross > 0 && advP > r2(gross * 0.10) && advP <= r2(gross * 0.5);
    if (k === 'leave' && sub === 'annual' && S.emp) { const h = $('#andh', D), fr = D.querySelector('[name=from]').value, to = D.querySelector('[name=to]').value, key = fr + to;
      if (h && h.dataset.q !== key) { h.dataset.q = key; h.textContent = ''; if (fr && to && to >= fr) db.rpc('my_annual_days', { p_company: S.cid, p_from: fr, p_to: to }).then(n => { if (h.dataset.q === key) h.textContent = tr('يُخصم من رصيدك') + ': ' + n + ' ' + tr((S.company || {}).annual_workdays ? 'يوم عمل' : 'يوم'); }).catch(() => {}); } }
    if (k === 'leave' && rawSub === 'annual_out' && (S.myEmp || {}).is_saudi === false && !$('#vzw', D).dataset.auto) { $('#vzw', D).dataset.auto = 1; D.querySelector('[name=wv]').checked = true; }
    const subK = { annual: 1, exam: 1, comp: 1, sick: 1 }, ltx = lt.find(l => l.code === sub), need = k === 'leave' && ltx && ltx.doc_label;
    const fm = $('#mform', D) || D.querySelector('form') || D, wt = k === 'ticket' || (k === 'leave' && D.querySelector('[name=wt]').checked), wv = k === 'visa' || (k === 'leave' && D.querySelector('[name=wv]').checked);
    $$('[data-k]', D).forEach(d => d.hidden = d.dataset.k === 'abroad' ? !(k === 'leave' && rawSub === 'annual_out') : d.dataset.k === 'event' ? !ev : d.dataset.k === 'doc' ? !need : d.dataset.k === 'tkt' ? !wt : d.dataset.k === 'vz' ? !wv : d.dataset.k === 'certe' ? !(k === 'cert' && D.querySelector('[name=lkind]').value === 'embassy') : d.dataset.k === 'advx' ? !advX : subK[d.dataset.k] ? !(k === 'leave' && sub === d.dataset.k) : !d.dataset.k.split(' ').includes(k));
    const me = S.myEmp || {}; $('#tkw', D).hidden = !me.ticket_every; $('#vzw', D).hidden = me.is_saudi !== false; $('#trvw', D).hidden = k !== 'leave' || (!me.ticket_every && me.is_saudi !== false);
    if (wt && !$('#tkh', D).dataset.done) { $('#tkh', D).dataset.done = 1; db.rpc('ticket_status', { p_emp: S.emp }).then(([t]) => { if (!t) return;
      $('#tkh', D).innerHTML = `${esc(tr('رصيد التذاكر المستحقة'))}: <b class="num">${t.available}</b> · ${esc(tr('المسافرون'))} <span class="num">${t.persons}</span>${t.dest ? ' · ' + esc((LANG === 'en' && t.dest_en) || t.dest) : ''}${t.available < 1 ? ' · <span class="bad">' + esc(tr('الاستحقاق القادم')) + ' ' + fdate(t.next_due) + '</span>' : ''}`; }).catch(() => {}); }
    if (need) { $('#doch', D).textContent = tr('المرفق المطلوب') + ': ' + docLabel(ltx); $('#refw', D).hidden = !ltx.ref_label;
      if (ltx.ref_label) $('#refh', D).textContent = refLabel(ltx) + (ltx.ref_required ? '' : ' (' + tr('اختياري') + ')'); }
    if ((k === 'permit' || k === 'punch') && !$('#limh', D).dataset.done) { $('#limh', D).dataset.done = 1; db.rpc('my_month_limits', { p_company: S.cid }).then(([m]) => { if (!m) return;
      const parts = []; if (m.permit_limit != null) parts.push(`${tr('الاستئذان هذا الشهر')}: <b class="num">${r2(n0(m.permit_used))} / ${r2(n0(m.permit_limit))}</b> ${tr('ساعة')}`);
      if (m.punch_limit != null) parts.push(`${tr('نسيان البصمة هذا الشهر')}: <b class="num">${m.punch_used} / ${m.punch_limit}</b>`);
      $('#limh', D).innerHTML = parts.join(' · '); }).catch(() => {}); }
    if (k === 'leave' && sub === 'comp' && !$('#comph', D).dataset.done) { $('#comph', D).dataset.done = 1; db.rpc('comp_balance', { p_emp: S.emp }).then(([b]) => { const h = n0(b && b.balance_hours); $('#comph', D).innerHTML = `${tr('رصيدك من الإجازة التعويضية')}: <b class="num">${r2(h)}</b> ${tr('ساعة')} (<span class="num">${Math.floor(h / 8)}</span> ${tr('يوم')}) — ${tr('تُحسب من ساعات العمل الإضافي التي اخترت التعويض عنها بإجازة بدل الأجر (م107).')}`; }).catch(() => {}); }
    if (ev) $('#evh', D).textContent = EVENT_LEAVES[sub];
    if (k === 'leave' && sub === 'sick' && S.emp) { const fr = D.querySelector('[name=from]').value, to = D.querySelector('[name=to]').value, key = fr + '|' + to, h = $('#skh', D);
      if (h.dataset.q !== key) { h.dataset.q = key; h.innerHTML = ''; if (fr && to && to >= fr) db.rpc('sick_preview', { p_emp: S.emp, p_from: fr, p_to: to }).then(([p]) => { if (p && h.dataset.q === key) h.innerHTML = sickText(p); }).catch(() => {}); } }
    const amt = n0(D.querySelector('[name=amount]').value), cap = r2(gross * 0.10);
    if (k === 'trip' && S.emp) { const ab = !!D.querySelector('[name=tabroad]').checked, fr = D.querySelector('[name=trfrom]').value, to = D.querySelector('[name=trto]').value;
      const days = fr && to && to >= fr ? Math.round((new Date(to) - new Date(fr)) / 864e5) + 1 : 0, key = ab + '|' + days;
      if ($('#trph', D).dataset.q !== key) { $('#trph', D).dataset.q = key; db.rpc('per_diem_rate', { p_emp: S.emp, p_abroad: ab }).then(rate => {
        $('#trph', D).innerHTML = +rate ? `${esc(tr('بدل الانتداب'))}: <b class="num">${money(rate)}</b> × <span class="num">${days}</span> ${esc(tr('يوم'))} = <b class="num">${money(r2(rate * days))}</b> · ${esc(tr('حسب درجتك الوظيفية وسياسة المنشأة، ويُصرف بعد الاعتماد.'))}`
          : esc(tr('لم تحدد منشأتك بدل انتداب بعد؛ يُرسل الطلب للاعتماد بدون مبلغ.')); }).catch(() => {}); } }
    if (k === 'swap' && !$('#sww', D).dataset.done) { $('#sww', D).dataset.done = 1; db.rpc('swap_colleagues', { p_company: S.cid }).then(cs => { $('#sww', D).innerHTML = `<option value="">${esc(tr('اختر الزميل'))}</option>` + cs.map(c => opt(c.id, uN(c.name) + (c.department ? ' · ' + uN(c.department) : ''))).join(''); }).catch(() => {}); }
    if (k === 'advance') $('#advh', D).innerHTML = gross ? `<span>${esc(`القسط الشهري لا يزيد على 10% من أجرك (${money(cap)})، م92.`)}</span>` + (amt ? ` <span>أقل عدد أقساط لهذا المبلغ: ${Math.ceil(amt / cap)}.</span>` : '') : '';
    if (advX) $('#advx', D).textContent = tr('أوافق كتابيا على حسم قسط شهري قدره ' + money(advP) + ' (' + r2(advP / gross * 100) + '%) من أجري، وهو أكثر من 10% (م92)');
  };
  const prTot = () => { $('#prt', D).textContent = money($$('#prl tr', D).reduce((t, tr) => t + r2(n0($('[data-p=q]', tr).value) * n0($('[data-p=p]', tr).value)), 0)); };
  $('#pra', D).onclick = () => { $('#prl', D).insertAdjacentHTML('beforeend', prRow($$('#prl tr', D).length)); };
  $('#prl', D).addEventListener('input', prTot);
  D.addEventListener('input', sync); D.addEventListener('change', sync); sync(); lvForm(D);
}
// 0308: a line of a purchase request picks its item from the company's list (names only); anything not in the list is written freely
const PR_SEEN = new Map(), prSku = v => (PR_SEEN.get(String(v || '').trim()) || {}).id || null;
document.addEventListener('input', e => { const i = e.target.closest && e.target.closest('#prl [data-p=d]'); if (!i || prSku(i.value) || i.value.trim().length < 2) return; clearTimeout(PR_SEEN.t);
  PR_SEEN.t = setTimeout(async () => { const rows = await db.rpc('pr_items', { p_company: S.cid, p_q: i.value.trim() }).catch(() => []); let dl = $('#prlist'); if (!dl) { dl = document.createElement('datalist'); dl.id = 'prlist'; } if (dl.parentNode !== $('#dlg')) $('#dlg').appendChild(dl); dl.innerHTML = ''; rows.forEach(r => { const t = r.name + ' · ' + r.code; PR_SEEN.set(t, r); const o = document.createElement('option'); o.value = t; if (r.unit) o.label = r.unit; dl.appendChild(o); }); }, 250); });
const prRow = i => `<tr><td><input data-p="d" list="prlist" maxlength="200" style="min-width:180px" autocomplete="off" aria-label="${esc(tr('البند'))} ${i + 1}"></td><td><input data-p="q" type="number" min="0" step="0.001" value="1" style="width:80px"></td><td><input data-p="p" type="number" min="0" step="0.01" style="width:110px"></td></tr>`;
// how a spend request stands against the budget (shown to finance, the owner, HR and the employee's manager)
async function budgetBox(r) {
  const b = await db.rpc('request_budget', { p_request: r.id }).catch(() => null); if (!b || !b.has) return '';
  const pct = Math.min(100, Math.round(n0(b.after) / n0(b.budget) * 100));
  return `<div class="card" style="margin:10px 0;padding:10px 12px;border-inline-start:4px solid ${b.over ? 'var(--bad)' : 'var(--ok)'}"><b class="small">${esc(tr(b.capex ? 'الموازنة الرأسمالية' : 'الموازنة'))} <span class="num">${b.year}</span>${b.cc ? ' · ' + esc(b.cc) : ''}</b>
    <div class="small">${esc(tr('الموازنة'))} <span class="num">${money(b.budget)}</span> · ${esc(tr('المصروف حتى الآن'))} <span class="num">${money(b.actual)}</span> · ${esc(tr('بعد هذا الطلب'))} <b class="num">${money(b.after)}</b> (${pct}%)</div>
    <div style="height:8px;background:var(--line);border-radius:4px;margin-top:6px;overflow:hidden"><div style="width:${pct}%;height:100%;background:${b.over ? 'var(--bad)' : 'var(--brand-blue,#217FE1)'}"></div></div>
    ${b.over ? `<div class="small bad" style="margin-top:4px">${esc(tr('يتجاوز الموازنة'))}${b.block ? ' · ' + esc(tr('منشأتك تمنع الاعتماد النهائي لما يتجاوز الموازنة')) : ''}</div>` : ''}</div>`;
}
async function requestDetail(r, { decide } = {}) {
  const [acts, tl] = await Promise.all([db.get('request_actions', { request_id: 'eq.' + r.id, order: 'at' }), db.rpc('request_timeline', { p_id: r.id }).catch(() => null)]);
  const label = { submitted: 'أُرسل', approved: 'اعتُمد', rejected: 'رُفض', cancelled: 'أُلغي', attached: 'أُرفق مستند', verified: 'سُجّلت نتيجة التحقق' };
  const SPK = ['expense', 'trip', 'purchase', 'ticket'], atts = r.kind === 'leave' || SPK.includes(r.kind) ? await db.get('request_attachments', { request_id: 'eq.' + r.id, select: 'id,file_name,mime,size,created_at', order: 'created_at' }).catch(() => []) : [];
  const canAttach = (r.kind === 'leave' || SPK.includes(r.kind)) && (isHR() || (r.employee_id === S.emp && r.status === 'pending'));
  const lt = await LEAVE_TYPES(); const ln0 = (lt.find(l => l.code === r.sub) || {}).name_ar, ln = ln0 && r.payload && r.payload.abroad ? ln0 + ' · ' + tr('خارج المملكة') : ln0, skb = await sickBox(r);
  const body = `<p><b>${esc(r.kind === 'custom' ? (LANG === 'en' && r.payload.title_en) || uT((r.payload || {}).title) || KIND.custom : KIND[r.kind])}${ln ? ' · ' + esc(ln) : ''}</b> ${badge(r.status)}</p>${r.kind === 'custom' && typeof rfAnswers === 'function' ? await rfAnswers(r) : ''}
    ${r._emp ? `<p>الموظف: ${esc(uT(r._emp.full_name))} <span class="muted">(${esc(r._emp.emp_no)})</span></p>` : ''}
    ${r.kind === 'purchase' ? `<div class="tw"><table><thead><tr><th>${esc(tr('البند'))}</th><th class="r">${esc(tr('الكمية'))}</th><th class="r">${esc(tr('السعر التقديري'))}</th></tr></thead><tbody>${((r.payload || {}).lines || []).map(l => `<tr><td>${esc(uT(l.desc))}${l.sku ? ' ' + bdg('من دليل الأصناف', 'ok') : ''}${l.acct ? ` <span class="badge num">${esc(l.acct)}</span>` : ''}</td><td class="r num">${+l.qty}</td><td class="r num">${money(l.price)}</td></tr>`).join('')}</tbody></table></div>${r.from_date ? `<p class="small">${esc(tr('مطلوب بتاريخ'))} <span class="num">${fdate(r.from_date)}</span></p>` : ''}` : ''}
    <p class="muted">${r.from_date && r.kind !== 'purchase' ? 'من ' + fdate(r.from_date) + ' إلى ' + fdate(r.to_date) + (r.days ? ' · ' + r.days + ' يوما' : '') : ''}${r.amount != null ? ' المبلغ: ' + money(r.amount) : ''}${r.payload && r.payload.hours ? ' · ' + r.payload.hours + ' ساعة' : ''}${r.payload && r.payload.inst ? ' · ' + r.payload.inst + ' أقساط' : ''}${r.kind === 'punch' ? ` · ${esc(tr('الحضور'))} <b class="num">${esc(r.payload.in || '—')}</b> · ${esc(tr('الانصراف'))} <b class="num">${esc(r.payload.out || '—')}</b>` : ''}</p>
    ${r.kind === 'update' ? `<div class="tw"><table><tbody>${Object.entries(r.payload || {}).map(([k, v]) => `<tr><td class="muted">${esc({ phone: 'الجوال', email: 'البريد الشخصي', iban: 'الآيبان', marital_status: 'الحالة الاجتماعية', dependents: 'عدد المرافقين', emergency_name: 'جهة اتصال الطوارئ', emergency_relation: 'صلة القرابة', emergency_phone: 'جوال الطوارئ', short_address: 'العنوان المختصر', national_address: 'العنوان الوطني' }[k] || k)}</td><td class="num">${esc(profileShow(k, v))}</td></tr>`).join('')}</tbody></table></div>` : ''}
    ${r.payload && r.payload.event_date ? `<p class="muted small">تاريخ الواقعة: ${fdate(r.payload.event_date)}</p>` : ''}
    ${r.payload && r.payload.exam_mode ? `<p class="muted small">${esc(EXAM_MODE[r.payload.exam_mode] || '')}${r.payload.exam_missed ? ' · <span class="bad">' + esc('لم يؤدِّ الامتحان: حُوّلت إلى إجازة بدون أجر (م115)') + '</span>' : ''}</p>` : ''}
    ${r.payload && r.payload.defer_until ? `<div class="note">${esc('أُجّل قبول الاستقالة لمصلحة العمل حتى')} <b class="num">${fdate(r.payload.defer_until)}</b> (${esc('م79 مكرر')}) — ${esc(r.payload.defer_reason || '')}</div>` : ''}
    ${r.kind === 'trip' && r.payload ? `<div class="card" style="margin:10px 0;padding:10px 12px"><b class="small">${esc(tr('رحلة العمل'))}</b><div class="small">${esc(tr('الوجهة'))}: <b>${esc(r.payload.dest || '')}</b>${r.payload.abroad ? ' · ' + esc(tr('خارج المملكة')) : ''} · ${esc(tr('الغرض'))}: ${esc(uT(r.payload.purpose) || '')}</div>
      <div class="small">${esc(tr('بدل الانتداب'))}: <span class="num">${money(r.payload.rate || 0)}</span> × <span class="num">${r.days || 0}</span> = <b class="num">${money(r.amount || 0)}</b>${r.payload.transport && r.payload.transport !== 'none' ? ' · ' + esc(tr('التنقل')) + ': ' + esc(tr({ ticket: 'تذكرة تحجزها المنشأة', car: 'سيارة المنشأة أو سيارتي' }[r.payload.transport] || '')) : ''}</div>
      <div class="muted small">${esc(tr('مصاريف الرحلة الفعلية (السكن والمواصلات) تُقدَّم بعد العودة كمطالبة مصروفات.'))}</div></div>` : ''}
    ${['overtime', 'remote'].includes(r.kind) && r.payload ? `<div class="card" style="margin:10px 0;padding:10px 12px"><b class="small">${esc(tr(KIND[r.kind]))}</b>${r.payload.place ? `<div class="small">${esc(tr('مكان العمل'))}: <b data-nt>${esc(r.payload.place)}</b></div>` : ''}<div class="small">${esc(tr('السبب'))}: <span data-nt>${esc(r.payload.reason || '')}</span></div></div>` : ''}
    ${typeof tripOptsBox === 'function' ? await tripOptsBox(r) : ''}
    ${r.kind === 'move' ? moveBox(r) : ''}
    ${['expense', 'purchase', 'trip', 'ticket'].includes(r.kind) ? await budgetBox(r) : ''}
    ${r.note ? `<p>${esc(uN(r.note))}</p>` : ''}${r.kind === 'expense' && typeof expenseInfo === 'function' ? await expenseInfo(r, decide) : ''}${r.payload && r.payload.receipt && typeof receiptInfo === 'function' ? await receiptInfo(r) : ''}${decide && r.kind === 'expense' && !atts.length ? `<div class="note">⚠️ ${esc(tr('لا يوجد إيصال مرفق بالمطالبة'))}</div>` : ''}
    ${!atts.length && !canAttach && lt.find(l => l.code === r.sub && l.doc_label) ? `<p class="muted small">${esc(tr('المرفق المطلوب') + ': ' + docLabel(lt.find(l => l.code === r.sub)))} · ${esc('تراه الموارد البشرية فقط')}</p>` : ''}
    ${r.payload && r.payload.abroad ? `<p class="small">${esc(tr('بلد الوجهة'))}: <b data-nt>${esc(r.payload.dest || '')}</b></p>` : ''}${skb}
    ${atts.length || canAttach || (r.payload && r.payload.doc_ref) ? `<div class="card" style="margin:10px 0;padding:10px 12px"><b class="small">${esc('المرفقات')}</b>${r.payload && r.payload.doc_ref ? `<div class="small" style="margin-top:4px">${esc(refLabel(lt.find(l => l.code === r.sub) || {}) || tr('رقم المستند'))}: <b class="num" data-nt>${esc(r.payload.doc_ref)}</b></div>` : ''}${atts.length ? atts.map(x => `<div class="row small" style="justify-content:space-between;margin-top:6px"><span><span class="badge">${x.mime === 'application/pdf' ? 'PDF' : esc('صورة')}</span> ${esc(x.file_name)} <span class="muted num">${Math.ceil(x.size / 1024)} KB</span></span><button type="button" class="btn sm" data-att="${x.id}">${esc('عرض')}</button></div>`).join('') : `<p class="muted small" style="margin:6px 0 0">${esc('لا توجد مرفقات ظاهرة لك')}</p>`}
      ${canAttach ? `<div class="row" style="margin-top:8px"><label class="btn sm">${esc('إضافة مرفق')}<input type="file" id="ratt" multiple accept="image/*,application/pdf" hidden></label>${(lt.find(l => l.code === r.sub) || {}).ref_label ? `<button type="button" class="btn sm" id="rref">${esc(r.payload && r.payload.doc_ref ? 'تعديل رقم المستند' : 'إضافة رقم المستند')}</button>` : ''}</div>` : ''}</div>` : ''}
    ${decide && ((r.payload || {}).cal_warn || []).length ? `<div class="note" data-calw>${r.payload.cal_warn.map(w => esc(tr(w))).join('<br>')}</div>` : ''}${travelBox(r, tl)}${journeyHtml(r, tl, acts)}
    ${decide ? await teamOverlap(r) : ''}${decide ? await resignDeal(r) : ''}
    ${decide ? field('ملاحظة (إلزامية عند الرفض)', '<textarea name="note" rows="2"></textarea>') : ''}`;
  const remind = r.status === 'pending' && !decide && (r.employee_id === S.emp || isHR()) ? await db.rpc('request_waiting_on', { p_id: r.id }).catch(() => []) : [];
  const empName = r._emp ? r._emp.full_name : (S.myEmp || {}).full_name || '';
  const since = saT(r.created_at).slice(0, 10);
  const remMsg = w => 'السلام عليكم ' + w.full_name.split(' ')[0] + '،\nطلب ' + KIND[r.kind] + (ln ? ' (' + ln + ')' : '') + ' لـ ' + empName + ' بانتظار اعتمادك في نظام وعد منذ ' + since + '.\nللاطلاع والاعتماد: ' + location.origin + location.pathname + '#/approvals';
  const body2 = body + (remind.length ? `<div class="card" style="margin:12px 0 0;padding:12px"><b>تذكير عبر واتساب</b> <span class="muted small">بانتظار: ${esc(STEP[remind[0].step])}</span>
    <div class="row" style="margin-top:8px">${remind.map(w => waBtn(w.phone, tr(remMsg(w)), 'تذكير ' + w.full_name + (waPhone(w.phone) ? '' : ' (بدون جوال)'), 'btn sm wa')).join('')}</div></div>` : '');
  const certLs = r.kind === 'cert' && r.status === 'approved' && (r.employee_id === S.emp || isHR()) ? await db.get('letters', { request_id: 'eq.' + r.id }).catch(() => []) : null;
  const body3 = body2 + (certLs ? `<div class="card" style="margin:12px 0 0;padding:12px"><b>الخطاب</b><div class="row" style="margin-top:8px">${certLs.map(l => `<a class="btn sm" href="#/letter/${l.id}" data-ia="dlgx"><span class="num">${esc(l.ref_no)}</span> · ${l.lang === 'en' ? 'إنجليزي' : 'عربي'}</a>`).join('')}${certLs.length < 2 ? '<button type="button" class="btn sm pri" id="mkltr">إصدار الخطاب وطباعته</button>' : ''}</div></div>` : '');
  const hrResign = isHR() && r.kind === 'resign' && r.status === 'pending' && !(r.payload && r.payload.defer_until) && (Date.now() - new Date(r.created_at)) < 30 * 864e5;
  const hrExam = isHR() && r.kind === 'leave' && r.sub === 'exam' && r.status === 'approved';
  const body4 = body3 + (hrResign || hrExam || (r.payload && r.payload.defer_until) ? `<div class="row" style="margin-top:12px">${hrResign ? '<button type="button" class="btn sm" id="rdefer">تأجيل قبول الاستقالة</button>' : ''}${r.payload && r.payload.defer_until ? '<button type="button" class="btn sm" id="rdprint">طباعة إشعار التأجيل</button>' : ''}${hrExam ? '<button type="button" class="btn sm danger" id="xmiss">لم يؤدِّ الامتحان</button>' : ''}</div>` : '');
  // the owner, admins and HR may decide at the manager's step in his place, with a reason (0086)
  const canOvr = !decide && r.status === 'pending' && r.route[r.step] === 'm' && has('owner', 'admin', 'hr') && r.employee_id !== S.emp;
  const body5 = body4 + (canOvr ? `<div class="card" style="margin:12px 0 0;padding:12px"><b>${esc(tr('تجاوز المدير المباشر'))}</b><p class="muted small" style="margin:4px 0 8px">${esc(tr('يمكنك اعتماد الطلب أو رفضه بدلا من المدير المباشر، ويُسجَّل باسمك مع السبب في مسار الطلب.'))}</p>
    <button type="button" class="btn sm" id="rovr">${esc(tr('تجاوز المدير المباشر'))}</button></div>` : '');
  const d = modal('تفاصيل الطلب', body5, decide ? { ok: 'اعتماد', onOk: async (f, dd) => { await resignDealSave(r, f, dd); await db.rpc('decide_request', { p_id: r.id, p_approve: true, p_note: blank(f.note) }); toast('تم الاعتماد'); route(); refreshCounts(); } } : {});
  if (typeof reqAsksBind === 'function') reqAsksBind(d, r, decide);   // 0332: return for changes, ask a question, answer, resubmit
  $$('[data-att]', d).forEach(b => b.onclick = () => openAttachment(b.dataset.att));
  bindTravelFiles(d); bindSick(d, r); if (!decide) lvcBox(d, r);
  if (typeof bindTripOpts === 'function') bindTripOpts(d, r, () => requestDetail(r, { decide }));
  if ($('#rref', d)) $('#rref', d).onclick = () => { const l = lt.find(x => x.code === r.sub) || {}; d.close();
    modal(refLabel(l), field(refLabel(l), inp('ref', (r.payload || {}).doc_ref || '', 'dir="ltr" maxlength="40" required')), { onOk: async f => { if ((f.ref || '').replace(/\s/g, '').length < 5) throw new Error(tr('اكتب') + ' ' + refLabel(l));
      await db.rpc('request_attach', { p_id: r.id, p_files: [], p_ref: f.ref }); toast('تم الحفظ'); route(); } }); };
  if ($('#ratt', d)) $('#ratt', d).onchange = async ev => { const fl = [...ev.target.files]; if (!fl.length) return;
    try { const files = await Promise.all(fl.slice(0, 5).map(readAttachment)); await db.rpc('request_attach', { p_id: r.id, p_files: files }); toast('أُرفق المستند'); d.close(); requestDetail(r, { decide }); } catch (er) { toast(er.message); } };
  const empOf = async () => r._emp || (r.employee_id === S.emp ? S.myEmp : (await employeesMap(true))[r.employee_id]) || {};
  if ($('#rdefer', d)) $('#rdefer', d).onclick = () => { d.close(); modal('تأجيل قبول الاستقالة', `<div class="fg">${field('مدة التأجيل بالأيام (حتى 60)', inp('days', 30, 'type="number" min="1" max="60"'))}${field('سبب التأجيل (مصلحة العمل)', '<textarea name="why" rows="3" required></textarea>', 'wide')}</div>
      <p class="muted small">م79 مكرر: لصاحب العمل تأجيل قبول الاستقالة مدة لا تزيد على 60 يوما إذا اقتضت مصلحة العمل، بإشعار مكتوب مسبّب يُقدَّم للعامل قبل انتهاء 30 يوما من تقديمها. تُحسب المدة من تاريخ الإشعار، وتنتهي العلاقة بانتهائها.</p>`, {
      ok: 'تأجيل', onOk: async f => { await db.rpc('resign_defer', { p_id: r.id, p_days: +f.days, p_reason: f.why }); toast('أُجّل قبول الاستقالة، اطبع الإشعار وسلّمه للموظف'); route(); } }); };
  if ($('#rdprint', d)) $('#rdprint', d).onclick = async () => { const e = await empOf(), p = r.payload;
    const n = document.createElement('div'); n.innerHTML = `<p>${esc('الموظف')}: <b>${esc(uT(e.full_name) || '')}</b> · ${esc('الرقم الوظيفي')} <span class="num">${esc(e.emp_no || '')}</span></p>
      <p><span>${esc('إشارة إلى طلب الاستقالة المقدَّم بتاريخ')}</span> <span class="num">${fdate(r.created_at)}</span><span>${esc('، نفيدكم بأن مصلحة العمل تقتضي تأجيل قبول الاستقالة مدة')}</span> <b class="num">${p.defer_days}</b> <span>${esc('يوما من تاريخ هذا الإشعار')}</span> <span class="num">${fdate(p.defer_on)}</span><span>${esc('، وتنتهي في')}</span> <b class="num">${fdate(p.defer_until)}</b><span>${esc('، وذلك استنادا إلى المادة 79 مكرر من نظام العمل.')}</span></p>
      <p>${esc('سبب التأجيل')}: <b>${esc(p.defer_reason || '')}</b></p><p>${esc('تنتهي علاقة العمل بانتهاء مدة التأجيل، وتبقى ملتزما بأداء عملك خلالها.')}</p>
      <div class="row" style="justify-content:space-between;margin-top:14mm">${['صاحب الصلاحية', 'استلام العامل والتاريخ'].map(t => `<div style="min-width:60mm"><div>${esc(t)}:</div><div style="border-bottom:1px dotted #777;height:9mm"></div></div>`).join('')}</div>`;
    printBlock(n, 'إشعار تأجيل قبول الاستقالة'); };
  if ($('#xmiss', d)) $('#xmiss', d).onclick = () => { d.close(); modal('لم يؤدِّ الامتحان', `${field('ملاحظة', '<textarea name="n" rows="2"></textarea>')}<p class="muted small">م115: يسقط الأجر عن إجازة الاختبارات إذا ثبت أن العامل لم يؤدِّ الامتحان، فتُحوَّل إلى إجازة بدون أجر وتُخصم في المسير.</p>`, {
      ok: 'تحويل لإجازة بدون أجر', onOk: async f => { await db.rpc('exam_not_sat', { p_id: r.id, p_note: blank(f.n) }); toast('تم'); route(); } }); };
  if ($('#rovr', d)) $('#rovr', d).onclick = () => { d.close();
    const o = modal(tr('تجاوز المدير المباشر'), `${field('سبب التجاوز (يظهر للموظف والمدير)', '<textarea name="why" rows="2" required></textarea>')}`, {
      ok: 'اعتماد بدلا من المدير', onOk: async f => { const x = await db.rpc('request_override', { p_id: r.id, p_approve: true, p_note: f.why }); toast(x === 'approved' ? tr('اعتُمد الطلب') : tr('تم الاعتماد وانتقل الطلب للمرحلة التالية')); route(); refreshCounts(); } });
    const rj = document.createElement('button'); rj.type = 'button'; rj.className = 'btn danger'; rj.textContent = tr('رفض بدلا من المدير');
    $('.df', o).insertBefore(rj, $('#mok', o));
    rj.onclick = async () => { try { await busy(rj, () => db.rpc('request_override', { p_id: r.id, p_approve: false, p_note: $('#mform', o).why.value })); o.close(); toast(tr('تم الرفض')); route(); refreshCounts(); } catch (e) { showErr($('#merr', o), e); } }; };
  if ($('#mkltr', d)) $('#mkltr', d).onclick = async () => { const e = r.employee_id === S.emp ? S.myEmp : (await employeesMap(true))[r.employee_id]; d.close(); letterDialog(e, 'salary', r); };
  if (decide) {
    const rej = document.createElement('button'); rej.type = 'button'; rej.className = 'btn danger'; rej.textContent = 'رفض';
    $('.df', d).insertBefore(rej, $('#mok', d));
    rej.onclick = async () => { try { await busy(rej, () => db.rpc('decide_request', { p_id: r.id, p_approve: false, p_note: $('#mform', d).note.value })); d.close(); toast('تم الرفض'); route(); refreshCounts(); } catch (e) { showErr($('#merr', d), e); } };
  }
}

/* ===== approvals ===== */
VIEWS['#/approvals'] = async (page, arg, q) => {
  const boss = has('owner', 'admin', 'hr'), all = boss && q && q.get('t') === 'all';
  if (all) return approvalsTrack(page);
  const mine = await pendingForMe(); NAVC.approvals = mine.length; drawNav();
  const lt = await LEAVE_TYPES(); const ltn = {}; lt.forEach(l => ltn[l.code] = l.name_ar);
  page.innerHTML = `<div class="head"><div><h1>الاعتمادات</h1><div class="muted">الطلبات التي تنتظر قرارك</div></div><div class="row" style="gap:6px">${mine.length > 1 ? `<span id="bulkw" class="row" style="gap:6px"><label class="row small" style="gap:4px"><input type="checkbox" id="bkall" style="width:auto"> ${esc(tr('تحديد الكل'))}</label><button class="btn pri" id="bulk" disabled>${esc(tr('اعتماد المحدد'))} (<span id="bkn" class="num">0</span>)</button></span>` : ''}<button class="btn" id="adlg">${esc(tr('تفويض الاعتمادات'))}</button></div></div>${boss ? apprTabs('mine') : ''}
   ${tbl([...(mine.length > 1 ? [{ t: '', h: r => `<input type="checkbox" data-bk="${r.id}" style="width:auto" data-stop aria-label="${esc(tr('تحديد'))}">` }] : []), { t: 'الموظف', h: r => `<div class="mobn">${esc(r._emp ? uT(r._emp.full_name) : '')}</div><div class="mob small muted">${esc(KIND[r.kind] + (r.sub ? ' · ' + leaveLbl(r, ltn) : ''))}<br>${r.amount != null ? money(r.amount) : r.from_date ? fdate(r.from_date) + ' ← ' + fdate(r.to_date) : ''}</div>` }, { t: 'النوع', h: r => esc(KIND[r.kind] + (r.sub ? ' · ' + leaveLbl(r, ltn) : '')) },
     { t: 'الفترة/المبلغ', h: r => r.amount != null ? `<span class="num">${money(r.amount)}</span>` : r.from_date ? fdate(r.from_date) + ' → ' + fdate(r.to_date) : '—' },
     { t: 'مرحلتك', h: r => esc(STEP[r.route[r.step]]) + (r._deleg ? ` <span class="badge info">${esc(tr('بالتفويض'))}</span>` : '') }, { t: 'تاريخ الطلب', h: r => fdate(r.created_at) }, { t: 'مدة الانتظار', h: r => `<span class="${slaLate(r) ? 'bad' : 'muted'} small" title="${esc(waitAt(r.step_at))}">${esc(waitTxt(r.step_at))}<br><span class="num">${esc(waitAt(r.step_at))}</span>${slaLate(r) ? ' · ' + esc(tr('متأخر')) : ''}</span>` }], mine, { empty: 'لا شيء بانتظارك', onRow: true })}`;
  bindRows(page, mine, r => requestDetail(r, { decide: true }));
  if (typeof bulkApprove === 'function') bulkApprove(page, mine);
  page.insertAdjacentHTML('beforeend', '<div id="swd"></div>'); if (typeof swapsBox === 'function') swapsBox($('#swd', page), 'decide');
  if ($('#adlg', page)) $('#adlg', page).onclick = delegDialog;
};

const apprTabs = cur => `<div class="tabs" style="max-width:420px"><button type="button" class="${cur === 'mine' ? 'on' : ''}" data-go="#/approvals">${esc(tr('بانتظاري'))}</button><button type="button" class="${cur === 'all' ? 'on' : ''}" data-go="#/approvals?t=all">${esc(tr('متابعة كل الطلبات'))}</button></div>`;
// for the owner, admins and HR: every request still in progress, the step it is at, who has it now, and for how long
async function approvalsTrack(page) {
  const [reqs, em, ms, lt] = await Promise.all([db.get('requests', { company_id: 'eq.' + S.cid, status: 'eq.pending', order: 'step_at' }), employeesMap(),
    db.get('members', { company_id: 'eq.' + S.cid, select: 'user_id,role,extra_roles,employee_id' }).catch(() => []), LEAVE_TYPES()]);
  const ltn = {}; lt.forEach(l => ltn[l.code] = l.name_ar);
  const hasR = rs => ms.some(m => rs.includes(m.role) || (m.extra_roles || []).some(x => rs.includes(x))), linked = new Set(ms.map(m => m.employee_id).filter(Boolean));
  const owner = tr('المالك'), standIn = t => `${esc(owner)} <span class="muted small">(${esc(tr(t))})</span>`;
  const who = r => { const st = r.route[r.step], e = em[r.employee_id] || {};
    if (st === 'm') { const m = em[e.manager_id]; return m && linked.has(m.id) ? esc(uT(m.full_name)) : standIn(m ? 'المدير المباشر بلا دخول' : 'لا يوجد مدير مباشر'); }
    if (st === 'p') return hasR(['hr', 'admin']) ? esc(tr('الموارد البشرية')) : standIn('لا يوجد مستخدم موارد بشرية');
    if (st === 'h') { const hm = ms.find(m => m.user_id === (S.company || {}).hr_manager); return hm && em[hm.employee_id] ? esc(uT(em[hm.employee_id].full_name)) : esc(tr('مدير الموارد البشرية')); }
    if (st === 'f') return hasR(['finance']) ? esc(tr('المالية')) : standIn('لا يوجد مستخدم مالية');
    if (st === 'b') return esc(tr('مسؤول المشتريات'));
    if (st === 'g') return esc(owner);
    return '—'; };
  const path = r => `<span class="rpath">${r.route.map((st, i) => `<span style="display:inline-flex;gap:4px;align-items:center;white-space:nowrap">${i ? '<span class="muted">←</span>' : ''}<span class="rstep ${i < r.step ? 'done' : i === r.step ? 'now' : ''}">${i < r.step ? '✓ ' : ''}${esc(tr(STEP[st] || st))}</span></span>`).join('')}</span>`;
  const late = reqs.filter(slaLate).length, byStep = {}; reqs.forEach(r => { const k = r.route[r.step]; byStep[k] = (byStep[k] || 0) + 1; });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الاعتمادات'))}</h1><div class="muted">${esc(tr('كل طلبات الموظفين التي لم يُبت فيها بعد: أين وصلت، وعند من، ومنذ متى'))}</div></div></div>${apprTabs('all')}
    <div class="row" style="gap:8px;flex-wrap:wrap;margin-bottom:12px"><span class="badge">${esc(tr('قيد الاعتماد'))}: <b class="num">${reqs.length}</b></span>${Object.entries(byStep).map(([k, n]) => `<span class="badge">${esc(tr('عند'))} ${esc(tr(STEP[k] || k))}: <b class="num">${n}</b></span>`).join('')}${late ? `<span class="badge bad">${esc(tr('متأخر'))}: <b class="num">${late}</b></span>` : ''}</div>
    ${tbl([{ t: 'الموظف', h: r => { const e = em[r.employee_id]; return e ? esc(uT(e.full_name)) + ` <span class="muted small num">${esc(e.emp_no)}</span>` : '—'; } },
      { t: 'النوع', h: r => esc(tr(KIND[r.kind] || r.kind) + (r.sub ? ' · ' + leaveLbl(r, ltn) : '')) },
      { t: 'عند', h: who }, { t: 'المسار', h: path },
      { t: 'مدة الانتظار', h: r => `<span class="${slaLate(r) ? 'bad' : 'muted'} small" title="${esc(waitAt(r.step_at))}">${esc(waitTxt(r.step_at))}<br><span class="num">${esc(waitAt(r.step_at))}</span>${slaLate(r) ? ' · ' + esc(tr('متأخر')) : ''}</span>` },
      { t: 'تاريخ الطلب', h: r => fdate(r.created_at) }], reqs, { empty: 'لا توجد طلبات قيد الاعتماد', onRow: true })}`;
  bindRows(page, reqs, r => requestDetail(Object.assign(r, { _emp: em[r.employee_id] }), { decide: canAct(r, em[r.employee_id]) }));
}

/* ===== payslips ===== */
VIEWS['#/payslips'] = async page => {
  if (!S.emp) { page.innerHTML = noEmpNote(); return; }
  const lines = await db.get('payroll_lines', { employee_id: 'eq.' + S.emp });
  const runs = lines.length ? await db.get('payroll_runs', { id: 'in.(' + lines.map(l => l.run_id).join(',') + ')' }) : [];
  const rm = {}; runs.forEach(r => rm[r.id] = r);
  const rows = lines.map(l => Object.assign({}, l, { _r: rm[l.run_id] })).filter(l => l._r).sort((a, b) => (b._r.year * 12 + b._r.month) - (a._r.year * 12 + a._r.month));
  page.innerHTML = `<div class="head"><div><h1>قسائم الراتب</h1></div></div>${tbl([{ t: 'الشهر', h: l => `${l._r.month}/${l._r.year}` }, { t: 'الإجمالي', r: 1, h: l => money(HS81.slip(l).earn) }, { t: 'الاستقطاعات', r: 1, h: l => money(HS81.slip(l).ded) }, { t: 'الصافي', r: 1, h: l => '<b>' + money(l.net) + '</b>' }, { t: 'الحالة', h: l => badge(l._r.status) }], rows, { empty: 'لا توجد قسائم معتمدة بعد', onRow: true })}`;
  bindRows(page, rows, l => payslip(l, S.myEmp));
};
function payslip(l, e) {
  if (e) accessNote('payslip', { emp: e.id, ref: l.run_id || l.id });
  const row = (t, v, neg) => `<tr><td>${esc(t)}</td><td class="r num">${neg && n0(v) ? '−' : ''}${money(v)}</td></tr>`;
  const title = `قسيمة راتب ${l._r ? l._r.month + '/' + l._r.year : ''}`;
  const d = modal(title, `<div id="psl"><p><b>${esc(e ? uT(e.full_name) : '')}</b> <span class="muted">${esc(e ? e.emp_no : '')}</span>${l.paid_days != null && l.paid_days < 30 ? ` <span class="badge">${esc(tr('أيام مستحقة'))} <span class="num">${l.paid_days}/30</span></span>` : ''}</p><div class="tw"><table><tbody>
    ${row('الراتب الأساسي', l.basic)}${row('بدل السكن', l.housing)}${row('بدل النقل', l.transport)}${n0(l.allowances) ? row('بدلات أخرى', l.allowances) : ''}${n0(l.arrears) - n0(l.retro) ? row(tr('مستحقات الشهر السابق') + ' (' + l.arrears_days + ' ' + tr('يوم') + ')', r2(n0(l.arrears) - n0(l.retro))) : ''}${n0(l.retro) ? row('فروقات بأثر رجعي', l.retro) : ''}${n0(l.overtime) ? row('عمل إضافي (' + r2(n0(l.overtime_hours) + n0(l.att_ot_hours)) + ' ساعة)', l.overtime) : ''}${n0(l.bonus) ? row('مكافأة', l.bonus) : ''}
    ${row('التأمينات الاجتماعية', l.gosi, 1)}${n0(l.absence) ? row('غياب/إجازة بدون راتب (' + l.absence_days + ' يوم' + (n0(l.absence_prev_days) ? ' + ' + l.absence_prev_days + ' ' + tr('يوم من فترة مسير سابق') : '') + ')', l.absence, 1) : ''}${n0(l.att_absence) ? row('غياب بدون عذر (' + l.att_absent_days + ' يوم)', l.att_absence, 1) : ''}${n0(l.late_deduction) ? row('تأخير (' + l.late_min + ' دقيقة)', l.late_deduction, 1) : ''}${n0(l.sick_deduction) ? row('إجازة مرضية (' + l.sick_days + ' يوم بأجر جزئي/بدون أجر' + (n0(l.sick_prev_days) ? ' + ' + l.sick_prev_days + ' ' + tr('يوم من فترة مسير سابق') : '') + ')', l.sick_deduction, 1) : ''}${n0(l.deductions) ? row('غرامات', l.deductions, 1) : ''}${n0(l.penalty_fine) ? row('جزاءات تأديبية', l.penalty_fine, 1) : ''}${n0(l.damages) ? row('اقتطاع تلفيات', l.damages, 1) : ''}${n0(l.advance) ? row('قسط سلفة', l.advance, 1) : ''}${n0(l.leave_paid) ? row('أجر إجازة صُرف مقدما (م109)', l.leave_paid, 1) : ''}${n0(l.housing_paid) ? row('بدل سكن صُرف مقدما', l.housing_paid, 1) : ''}${n0(l.carry_in) ? row('مستحق من الشهر السابق', l.carry_in, 1) : ''}
    </tbody><tfoot><tr><td>الصافي</td><td class="r num">${money(l.net)}</td></tr></tfoot></table></div>${n0(l.carry_out) ? `<p class="muted small">${esc(tr('الاستقطاعات أكثر من أجر هذا الشهر؛ يُحسم الباقي في المسير التالي'))}: <span class="num">${money(l.carry_out)}</span></p>` : ''}</div>
    <div style="margin-top:10px"><button type="button" class="btn sm" id="pslp">طباعة</button></div>`);
  $('#pslp', d).onclick = () => printBlock($('#psl', d), title);
}

/* ===== profile ===== */
VIEWS['#/profile'] = async page => {
  const e = S.myEmp; if (!e) { page.innerHTML = noEmpNote(); return; }
  // the cards below the details (documents, letters, training, penalties, custody) are asked for now, alongside the details
  const restP = Promise.all([myDocsHtml(), myLettersHtml(), lettersOf(S.emp), myTrainingHtml(), myPenaltiesHtml(), db.get('custody_items', { employee_id: 'eq.' + S.emp, order: 'issued_on.desc' }).catch(() => [])]);
  restP.catch(() => {});
  // one round: the manager's name alone (not the whole staff list) and the insurance cover with the rest (speed review 2026-12-19)
  const [mg0, als, mm, ins] = await Promise.all([e.manager_id && !cache.emps ? db.get('employees', { id: 'eq.' + e.manager_id, select: 'id,full_name' }).catch(() => []) : [],
    db.get('employee_allowances', { employee_id: 'eq.' + e.id }).catch(() => []),
    e.manager_id ? db.rpc('my_manager', { p_company: S.cid }).catch(() => null) : null,
    db.get('insurance_members', { employee_id: 'eq.' + e.id, status: 'eq.active', order: 'created_at' }).catch(() => [])]);
  const em = {}; (cache.emps || mg0).forEach(x => em[x.id] = x);
  const myAl = als.filter(a => allowActive(a));
  const mgr = e.manager_id && em[e.manager_id] ? em[e.manager_id].full_name : mm && mm.name ? mm.name + (mm.title ? ' · ' + mm.title : '') : '—';
  const mail = (S.session.user || {}).email || '', staffLogin = /@staff\.waad\.app$/i.test(mail);
  const r = (t, v) => `<tr><td class="muted">${esc(t)}</td><td>${v}</td></tr>`;
  page.innerHTML = `<div class="head"><div><h1>${esc(uT(e.full_name))}</h1><div class="muted">${esc(uN(e.job_title) || '')}</div></div></div><div class="card"><div class="tw"><table><tbody>
    ${r('الرقم الوظيفي', esc(e.emp_no))}${staffLogin ? r('الدخول', esc(tr('برمز المنشأة ورقمك الوظيفي'))) : r('البريد', esc(mail))}${r('تاريخ المباشرة', fdate(e.hire_date))}${r('المدير المباشر', esc(mgr))}
    ${r('الراتب الأساسي', `<span class="num">${money(e.basic)}</span>`)}${r('بدل السكن', `<span class="num">${money(e.housing)}</span>`)}${r('بدل النقل', `<span class="num">${money(e.transport)}</span>`)}${myAl.map(a => r(a.name, `<span class="num">${money(a.amount)}</span>`)).join('')}
    ${r('الجوال', `<span class="num">${esc(e.phone || '—')}</span>`)}${r('البريد الشخصي', `<span class="num">${esc(e.email || '—')}</span>`)}${r('الآيبان', `<span class="num">${esc(e.iban || '—')}</span>`)}
    ${r('الجنسية', esc(e.nationality ? natName(e.nationality) : tr(e.is_saudi ? 'سعودي' : 'غير سعودي')))}${e.birth_date ? r('تاريخ الميلاد', fdate(e.birth_date)) : ''}${e.marital_status ? r('الحالة الاجتماعية', esc(profileShow('marital_status', e.marital_status))) : ''}${e.dependents != null ? r('عدد المرافقين', `<span class="num">${e.dependents}</span>`) : ''}
    ${e.education ? r('المؤهل الدراسي', esc(profileShow('education', e.education) + (e.specialization ? ' · ' + e.specialization : ''))) : ''}
    ${r('جهة اتصال الطوارئ', e.emergency_name ? esc(e.emergency_name + (e.emergency_relation ? ' (' + e.emergency_relation + ')' : '')) + ` <span class="num">${esc(e.emergency_phone || '')}</span>` : '—')}
    ${r('العنوان الوطني', esc([e.short_address, e.national_address].filter(Boolean).join(' · ') || '—'))}</tbody></table></div>
    <div class="row" style="margin-top:12px"><button class="btn pri" id="upd">طلب تعديل بياناتي</button><span class="muted small">التعديل يمر على الموارد البشرية، ويُطبَّق تلقائيا بعد اعتماده.</span></div></div><div id="mylv"></div>`;
  leaveStatementCard($('#mylv', page), e).catch(() => {});   // the leave statement at once, not after the cards below
  // documents, letters and training load in parallel and never hold up the buttons above
  (async () => { const [dh, lh, myl, th, ph, cu] = await restP;
    const cuh = cu.length ? `<div class="card"><h2>${esc(tr('عهدي'))}</h2>${tbl([{ t: 'العهدة', h: x => esc((LANG === 'en' && x.name_en) || uN(x.name)) + (x.serial ? ` <span class="num muted small">${esc(x.serial)}</span>` : '') }, { t: 'التسليم', h: x => fdate(x.issued_on) }, { t: 'الحالة', h: x => `<span class="badge ${CUST_ST[x.status][1]}">${esc(tr(CUST_ST[x.status][0]))}</span>` }], cu)}</div>` : '';
    if (!page.isConnected) return; $('#mylv', page).insertAdjacentHTML('afterend', dh + cuh + lh + ph + th); bindMyPenalties(page); mySafetyTalks(page).catch(() => {});
    if ($('#mylt', page)) bindRows($('#mylt', page), myl, l => location.hash = '#/letter/' + l.id); })().catch(() => {});
  $('#upd', page).onclick = () => modal('طلب تعديل بيانات', `<p class="muted small">غيّر ما تريد تعديله فقط.</p><div class="fg">${field('الجوال', inp('phone', e.phone, 'dir="ltr" placeholder="05XXXXXXXX"'))}${field('البريد الشخصي', inp('email', e.email, 'dir="ltr" type="email"'))}${field('الآيبان', inp('iban', e.iban, 'dir="ltr" placeholder="SA…" maxlength="24"'), 'wide')}
    ${field('الحالة الاجتماعية', `<select name="marital_status"><option value="">—</option>${Object.entries(MARITAL).map(([k, t]) => opt(k, t, e.marital_status)).join('')}</select>`)}${field('عدد المرافقين', inp('dependents', e.dependents, 'type="number" min="0" max="30"'))}
    ${field('جهة اتصال الطوارئ', inp('emergency_name', e.emergency_name))}${field('صلة القرابة', inp('emergency_relation', e.emergency_relation))}${field('جوال الطوارئ', inp('emergency_phone', e.emergency_phone, 'dir="ltr"'))}
    ${field('العنوان المختصر', inp('short_address', e.short_address, 'dir="ltr" maxlength="9" placeholder="RRRD2929" style="text-transform:uppercase"'))}${field('العنوان الوطني', inp('national_address', e.national_address), 'wide')}
    ${field('ملاحظة للموارد البشرية', '<textarea name="note" rows="2"></textarea>', 'wide')}</div>`, {
    ok: 'إرسال الطلب', onOk: async f => {
      const p = {}; ['phone', 'email', 'iban', 'marital_status', 'dependents', 'emergency_name', 'emergency_relation', 'emergency_phone', 'short_address', 'national_address'].forEach(k => { let v = String(f[k] || '').trim();
        if (k === 'iban' || k === 'short_address') v = v.replace(/\s/g, '').toUpperCase(); if (k === 'emergency_phone') v = v.replace(/[\s-]/g, '');
        if (v && v !== String(e[k] == null ? '' : e[k])) p[k] = v; });
      if (!Object.keys(p).length) throw new Error('لم تغيّر أي بيانات');
      await db.rpc('submit_request', { p_company: S.cid, p_kind: 'update', p_payload: p, p_note: blank(f.note) }); toast('أُرسل طلب التعديل للموارد البشرية'); location.hash = '#/requests';
    }
  });
  // my medical insurance cover (me and my dependants)
  if (ins.length) { const pols = await db.get('insurance_policies', { id: 'in.(' + [...new Set(ins.map(m => m.policy_id))].join(',') + ')' }).catch(() => []), pm = {}; pols.forEach(x => pm[x.id] = x);
    const c = document.createElement('div'); c.className = 'card';
    c.innerHTML = `<h2>${esc(tr('التأمين الطبي'))}</h2>${tbl([{ t: 'المؤمَّن عليه', h: m => m.relation === 'self' ? esc(tr('الموظف نفسه')) : esc(uN(m.name)) + ` <span class="small muted">(${esc(tr(REL[m.relation]))})</span>` },
      { t: 'الفئة', k: 'class' }, { t: 'رقم العضوية', h: m => `<span class="num">${esc(m.member_no || '—')}</span>` }, { t: 'شركة التأمين', h: m => esc((pm[m.policy_id] || {}).provider || '') },
      { t: 'نهاية الوثيقة', h: m => fdate((pm[m.policy_id] || {}).end_date) }], ins)}`;
    page.appendChild(c); }
};

/* ===== employees (HR) ===== */
VIEWS['#/employees'] = async (page, arg, q) => {
  if (!(isHR() || hrCan('hr_emp'))) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة للموارد البشرية.'))}</div>`; return; }
  const [em, deps, logins, probs, als] = await Promise.all([employeesMap(true), db.get('departments', { company_id: 'eq.' + S.cid, order: 'name' }), (isHR() ? db.rpc('staff_logins', { p_company: S.cid }) : Promise.resolve([])), db.rpc('probation_ends', { p_company: S.cid }).catch(() => []),
    db.get('employee_allowances', { company_id: 'eq.' + S.cid }).catch(() => [])]);
  const alSum = {}; als.filter(a => allowActive(a)).forEach(a => alSum[a.employee_id] = n0(alSum[a.employee_id]) + n0(a.amount));
  cache.deps = deps; const dm = {}; deps.forEach(d => dm[d.id] = d.name);
  cache.logins = {}; logins.forEach(l => cache.logins[l.employee_id] = l);
  const pend = {}; probs.forEach(p => pend[p.employee_id] = p.effective_end);
  const showEnded = q.get('all') === '1';
  const rows = cache.emps.filter(e => showEnded || !e.end_date || e.end_date >= today());
  const cols = [{ t: 'الرقم', k: 'emp_no' }, { t: 'الاسم', h: e => `${escN(e.full_name, e.full_name_en)} <a class="btn sm" href="#/emp/${e.id}" data-st data-stop>${esc(tr('الملف'))}</a>${e.job_title || e.job_title_en ? `<div class="small muted">${esc(uN(e.job_title) || e.job_title_en)}</div>` : ''}` }, { t: 'القسم والمدير', h: e => esc(dm[e.department_id] || '—') + (e.manager_id && em[e.manager_id] ? `<div class="small muted">${esc(uT(em[e.manager_id].full_name))}</div>` : '') },   // two lines a row, so sign-in and status fit a 1280 screen (0366)
      { t: 'الإجمالي', r: 1, h: e => fpHid(e, 'pay') ? FP_DOTS : money(n0(e.basic) + n0(e.housing) + n0(e.transport) + n0(alSum[e.id])) },
      { t: 'الدخول', h: e => { const l = cache.logins[e.id]; return !l ? '<span class="badge">بدون حساب</span>' : l.by_number ? '<span class="badge info">بالرقم الوظيفي</span>' + (l.must_change_password ? ' <span class="badge wait" title="' + esc(tr('لم يغيّر كلمة المرور بعد')) + '">' + esc(tr('كلمة مرور مؤقتة')) + '</span>' : '') : '<span class="badge info">بالبريد</span>'; } }, { t: 'الحالة', h: e => e.end_date && e.end_date < today() ? '<span class="badge bad">منتهية</span>' : e.end_date ? '<span class="badge wait">آخر يوم ' + fdate(e.end_date) + '</span>' : (pend[e.id] || e.probation_end) && (pend[e.id] || e.probation_end) >= today() ? '<span class="badge info">تحت التجربة حتى ' + fdate(pend[e.id] || e.probation_end) + '</span>' : '<span class="badge ok">على رأس العمل</span>' }];
  // one search box over everything: employee number, name (ar/en), job title, department, manager, national id, mobile
  const searchStr = e => [e.emp_no, e.full_name, e.full_name_en, e.job_title, e.job_title_en, dm[e.department_id], e.manager_id && em[e.manager_id] ? em[e.manager_id].full_name : '', e.national_id, e.email, e.phone, e.phone ? IMP66.phoneKey(e.phone) : ''].filter(Boolean).join(' '), keyOf = new Map(rows.map(e => [e, arKey(searchStr(e))]));   // 0369: made once for the page, compared at every letter
  if (isHR()) setTimeout(() => staffPwBanner(page, em), 0);
  page.innerHTML = `<div class="head"><div><h1>الموظفون</h1><div class="muted" id="ecount" data-nt>${esc(arCount(rows.length, 'موظف'))}${rows.some(e => e.hire_date > today()) ? ' · ' + esc(tr('لم يباشروا بعد')) + ' ' + rows.filter(e => e.hire_date > today()).length : ''}</div></div><div class="row">
     <a class="btn" href="#/employees${showEnded ? '' : '?all=1'}">${showEnded ? 'على رأس العمل فقط' : 'إظهار المنتهية خدماتهم'}</a><button class="btn" id="dep">الأقسام</button>
     <div class="hmore"><button type="button" class="btn hmore-t" aria-expanded="false" aria-haspopup="true">${esc(tr('المزيد'))} ▾</button><div class="hmore-i"><button class="btn" id="imx">استيراد من Excel</button><button class="btn" id="upx">تحديث جماعي من Excel</button><button class="btn" id="slx">الرواتب والبدلات من Excel</button><button class="btn" id="brs">زيادة جماعية</button></div></div><button class="btn pri" id="ne">إضافة موظف</button></div></div>
   <div class="row" style="margin-bottom:12px;gap:8px;flex-wrap:wrap"><input id="esrch" type="search" aria-label="${esc(tr('بحث في الموظفين'))}" placeholder="بحث: الرقم الوظيفي، الاسم، المسمى، القسم، المدير، الهوية، الجوال…" autocomplete="off" style="flex:1;min-width:220px">
     <select id="efdep" style="width:auto" aria-label="${esc(tr('القسم'))}"><option value="">${esc(tr('كل الأقسام'))}</option><option value="none">${esc(tr('بلا قسم'))}</option>${Object.entries(dm).map(([k, n]) => opt(k, n)).join('')}</select>
     <select id="efnat" style="width:auto" aria-label="${esc(tr('الجنسية'))}"><option value="">${esc(tr('كل الجنسيات'))}</option><option value="sa">${esc(tr('سعودي'))}</option><option value="nsa">${esc(tr('غير سعودي'))}</option></select>
     <select id="eflog" style="width:auto" aria-label="${esc(tr('الدخول'))}"><option value="">${esc(tr('كل حالات الدخول'))}</option><option value="yes">${esc(tr('له دخول'))}</option><option value="no">${esc(tr('بدون حساب'))}</option></select></div>
   <div id="emptbl"></div>`;
  const draw = term => { const t = arDigits((term || '').trim()), tw = arWords(term), tn = t.replace(/[\s()+-]/g, ''), tp = /^\d{9,}$/.test(tn) ? IMP66.phoneKey(tn) : '', fd = $('#efdep', page).value, fn = $('#efnat', page).value, fl = $('#eflog', page).value;
    const fr = rows.filter(e => (!t || arHas(keyOf.get(e), tw) || (tp && String(e.phone || '').replace(/\D/g, '').endsWith(tp))) && (!fd || (fd === 'none' ? !e.department_id : e.department_id === fd)) && (!fn || (fn === 'sa') === !!e.is_saudi) && (!fl || (fl === 'yes') === !!cache.logins[e.id])); const ec = $('#ecount', page); if (ec) ec.textContent = arCount(fr.length, 'موظف'); $('#emptbl', page).innerHTML = tbl(cols, fr, { empty: t ? 'لا نتائج مطابقة' : 'لم تُضف موظفين بعد', onRow: true, cards: true, search: false }); bindRows(page, fr, e => employeeForm(e)); };
  draw('');
  $('#esrch', page).oninput = e => draw(e.target.value);
  ['#efdep', '#efnat', '#eflog'].forEach(id => $(id, page).onchange = () => draw($('#esrch', page).value));
  $('#ne', page).onclick = () => employeeForm(null);
  $('#dep', page).onclick = () => departmentsDlg();
  $('#imx', page).onclick = () => importDialog();
  $('#upx', page).onclick = () => updateEmployeesDialog();
  if ($('#slx', page)) $('#slx', page).onclick = () => salaryFileDialog();
  $('#brs', page).onclick = () => bulkRaiseDialog().catch(er => toast(er.message));
};
function departmentsDlg() {
  const list = () => (cache.deps || []).map(d => `<li class="row" style="justify-content:space-between"><span>${esc(uN(d.name))}${d.name_en ? ' <span class="muted small" dir="ltr" data-nt>' + esc(d.name_en) + '</span>' : ''}</span><button type="button" class="btn sm danger" data-del="${d.id}">حذف</button></li>`).join('') || '<li class="muted">لا توجد أقسام</li>';
  const d = modal('الأقسام', `<ul class="timeline" id="dl">${list()}</ul><div class="row" style="margin-top:10px"><input name="name" placeholder="اسم القسم" style="flex:1"><input name="name_en" placeholder="الاسم بالإنجليزية" dir="ltr" style="flex:1"><button type="button" class="btn pri" id="da">إضافة</button></div>`);
  const redraw = () => { $('#dl', d).innerHTML = list(); $$('[data-del]', d).forEach(b => { const n = (cache.emps || []).filter(e => e.department_id === b.dataset.del && onJob(e)).length;
    sureBtn(b, async () => { try {
      const h = modOn('hr') ? await db.rpc('work_dept_has', { p_company: S.cid, p_dept: b.dataset.del }) : null;   // 0385: what the department has is said before it goes
      const go = async () => { try { await db.del('departments', { id: 'eq.' + b.dataset.del }); cache.deps = cache.deps.filter(x => x.id !== b.dataset.del); cache.emps = null; $('#merr', d).innerHTML = ''; redraw(); } catch (e) { showErr($('#merr', d), e); } };
      if (!h || !h.tasks) return go();
      $('#merr', d).innerHTML = `<div class="note" id="ddw">${esc(tr('مهام هذا القسم'))}: <b class="num">${h.tasks}</b> · ${esc(tr('نسب إنجاز أكدها المدير'))}: <b class="num">${h.ok}</b><br>${esc(tr('تبقى المهام باسم القسم بعد حذفه.'))}<br><button type="button" class="btn sm danger" id="ddy">${esc(tr('حذف القسم'))}</button></div>`; $('#ddw', d).scrollIntoView({ block: 'nearest' }); $('#ddy', d).onclick = go;
    } catch (e) { showErr($('#merr', d), e); } },
      n ? tr('فيه') + ' ' + arCount(n, 'موظف') + ' ' + tr('ويبقون بلا قسم. اضغط مرة أخرى للحذف') : ''); }); };
  redraw();
  $('#da', d).onclick = async () => { const n = $('#mform', d).name.value.trim(); if (n.length < 2) return; try { const ne = $('#mform', d).name_en.value.trim(); const [x] = await db.ins('departments', { company_id: S.cid, name: n, name_en: ne || null }); learnNames(x, BILINGUAL.departments); cache.deps.push(x); $('#mform', d).name.value = ''; $('#mform', d).name_en.value = ''; redraw(); } catch (e) { showErr($('#merr', d), e); } };
  d.addEventListener('close', () => route(), { once: true });
}
async function employeeForm(e, { linkMe } = {}) {
  if (e && e.id) accessNote('employee', { emp: e.id, ref: e.id });
  const em = await employeesMap(); const deps = cache.deps || (cache.deps = await db.get('departments', { company_id: 'eq.' + S.cid, order: 'name' }));
  const v = e || { is_saudi: null, gender: '', hire_date: today(), basic: '', housing: '', transport: '', emp_no: String(Math.max(1000, ...Object.values(em).map(x => /^\d+$/.test(x.emp_no || '') ? +x.emp_no : 0)) + 1) };
  const others = Object.values(em).filter(x => !e || x.id !== e.id);
  const grades = await db.get('job_grades', { company_id: 'eq.' + S.cid, order: 'code' }).catch(() => []);
  const [shifts, ccs, sites] = await Promise.all([db.get('shifts', { company_id: 'eq.' + S.cid, order: 'name' }).catch(() => []),
    db.rpc('cost_center_names', { p_company: S.cid }).catch(() => []), db.get('work_sites', { company_id: 'eq.' + S.cid, order: 'name' }).catch(() => [])]);
  const ests = await estabs();
  const { list: brs, html: brF } = await empBranchField(e, 'branch_id');
  const sec = t => `<div class="wide muted small" style="margin:4px 0 -4px"><b>${esc(tr(t))}</b></div>`;
  const body = `<div class="fg">
    ${field('الرقم الوظيفي', inp('emp_no', v.emp_no, 'required dir="ltr"'))}${field('الاسم الكامل', inp('full_name', v.full_name, 'required'))}${field('الاسم بالإنجليزية', inp('full_name_en', v.full_name_en, 'dir="ltr"'))}
    ${field('رقم الهوية/الإقامة', inp('national_id', v.national_id, 'dir="ltr" inputmode="numeric" maxlength="10"'))}
    ${field(e ? 'الجنسية' : 'الجنسية *', `<select name="nationality">${e ? '' : opt('', tr('اختر الجنسية'), '')}${e ? natOpts(v.nationality, v.is_saudi) : natOpts('-', false)}</select>`)}
    ${field(e ? 'الجنس' : 'الجنس *', `<select name="gender">${e ? '' : opt('', tr('اختر الجنس'), '')}${opt('m', 'ذكر', v.gender)}${opt('f', 'أنثى', v.gender)}</select>`)}
    ${field('المسمى الوظيفي', inp('job_title', v.job_title))}${field('المسمى الوظيفي بالإنجليزية', inp('job_title_en', v.job_title_en, 'dir="ltr"'))}
    ${field('القسم', `<select name="department_id"><option value="">—</option>${deps.map(d => opt(d.id, uN(d.name), v.department_id)).join('')}</select>`)}
    ${grades.length ? field('الدرجة الوظيفية', `<select name="grade_id"><option value="">—</option>${grades.filter(g => g.active !== false || g.id === v.grade_id).map(g => opt(g.id, g.code + ' · ' + ((LANG === 'en' && g.name_en) || uN(g.name)) + ' (' + money(g.min_basic) + ' – ' + money(g.max_basic) + ')', v.grade_id)).join('')}</select>`) : ''}
    ${field('المدير المباشر', `<select name="manager_id"><option value="">—</option>${others.map(x => opt(x.id, uT(x.full_name) + ' (' + x.emp_no + ')', v.manager_id)).join('')}</select>`)}
    ${field('تاريخ المباشرة', `<input type="date" name="hire_date" value="${esc(v.hire_date)}">`)}
    ${field('مدة التجربة، تُحسب نهايتها تلقائيا', `<select name="prob_days"><option value="">— إدخال يدوي —</option>${[30, 60, 90, 180].map(d => opt(String(d), d + ' يوما', e ? (v.probation_end && v.hire_date ? String(Math.round((new Date(v.probation_end) - new Date(v.hire_date)) / 864e5)) : '') : '90')).join('')}</select>`)}
    ${field('نهاية فترة التجربة (حد أقصى 180 يوما، م53)', `<input type="date" name="probation_end" value="${esc(e ? (v.probation_end || '') : addDays(v.hire_date, 90))}">`)}
    ${field('نظام التأمينات (للسعودي)', `<select name="gosi_new">${opt('', 'غير محدد (يُقدّر من تاريخ المباشرة)', v.gosi_new == null ? '' : '')}${opt('false', 'النظام السابق (قبل 3 يوليو 2024)', v.gosi_new === false ? 'false' : '-')}${opt('true', 'النظام الجديد', v.gosi_new === true ? 'true' : '-')}</select>` + `<div class="muted small">${esc(tr('الجديد لمن التحق بالعمل بعد 3 يوليو 2024 وليست له مدد اشتراك سابقة لم يُعوّض عنها؛ ومن سُجّل قبلها عند صاحب عمل آخر يبقى على السابق.'))}</div>`)}
    ${field('تأمينات مواطن خليجي: نسبة الموظف % (من فاتورة التأمينات)', `<input type="number" name="gcc_emp_pct" min="0" max="30" step="0.01" value="${esc(v.gcc_emp_pct == null ? '' : v.gcc_emp_pct)}" placeholder="${esc(tr('اتركه فارغا لغير الخليجي'))}">`)}
    ${field('تأمينات مواطن خليجي: نسبة صاحب العمل %', `<input type="number" name="gcc_er_pct" min="0" max="30" step="0.01" value="${esc(v.gcc_er_pct == null ? '' : v.gcc_er_pct)}">`)}
    ${field('الوردية', `<select name="shift_id"><option value="">${esc(tr('وردية القسم أو الافتراضية'))}</option>${shiftOpts(shifts, v.shift_id)}</select>`)}
    ${field('طلبات الشراء', `<select name="can_request_purchase">${opt('false', tr('حسب إعداد المنشأة'), String(!!v.can_request_purchase))}${opt('true', tr('يرفع طلبات الشراء'), String(!!v.can_request_purchase))}</select>`)}
    ${field('تسجيل الحضور', `<select name="att_exempt">${opt('false', 'مطلوب', String(!!v.att_exempt))}${opt('true', 'معفى', String(!!v.att_exempt))}</select>`)}
    ${field('صورة عند الحضور', `<select name="att_selfie">${opt('false', tr('لا'), String(!!v.att_selfie))}${opt('true', tr('يلتقط صورة لوجهه مع كل بصمة'), String(!!v.att_selfie))}</select>`)}
    ${field('جوال الحضور', `<select name="att_device">${opt('false', tr('أي جوال'), String(!!v.att_device))}${opt('true', tr('جواله المسجّل فقط'), String(!!v.att_device))}</select>` + (v.att_device_hash ? `<div class="small muted" style="margin-top:4px">${esc(tr('مسجّل منذ'))} <span class="num">${esc(saT(v.att_device_at).slice(0, 10))}</span> · <button type="button" class="btn sm" id="devrst">${esc(tr('إعادة ربط جوال جديد'))}</button></div>` : ''))}
    ${field('مكان تسجيل الحضور', `<select name="att_any_place">${opt('false', tr('حسب إعداد المنشأة'), String(!!v.att_any_place))}${opt('true', tr('من أي مكان بدون تحديد الموقع'), String(!!v.att_any_place))}</select>`)}
    ${field('الديانة، لدوام رمضان (م98)', `<select name="is_muslim">${opt('true', 'مسلم، يطبق عليه دوام رمضان', String(v.is_muslim !== false))}${opt('false', 'غير مسلم، دوامه العادي في رمضان', String(v.is_muslim !== false))}</select>`)}
    ${field('العمل الإضافي فوق 720 ساعة (موافقة العامل الكتابية)', `<select name="ot_consent_year">${opt('', tr('غير مسموح'), String(v.ot_consent_year || ''))}${[new Date().getFullYear(), new Date().getFullYear() + 1].map(y => opt(String(y), tr('موافق لسنة') + ' ' + y, String(v.ot_consent_year || ''))).join('')}</select>`)}
    <div class="wide muted small" style="margin:4px 0 -4px"><b>${esc(tr('تذكرة السفر حسب العقد'))}</b></div>
    ${field('استحقاق التذكرة', `<select name="ticket_every">${opt('', tr('لا ينص العقد على تذكرة'), String(v.ticket_every || ''))}${opt('12', tr('كل سنة'), String(v.ticket_every || ''))}${opt('24', tr('كل سنتين'), String(v.ticket_every || ''))}</select>`)}
    ${field('عدد المسافرين (الموظف وعائلته)', inp('ticket_persons', v.ticket_persons || 1, 'type="number" min="1" max="10"'))}${field('درجة السفر', `<select name="ticket_class">${opt('economy', tr('سياحية'), v.ticket_class || 'economy')}${opt('business', tr('أعمال'), v.ticket_class || 'economy')}</select>`)}
    ${field('الوجهة', inp('ticket_dest', v.ticket_dest))}${field('الوجهة بالإنجليزية', inp('ticket_dest_en', v.ticket_dest_en, 'dir="ltr"'))}${field('قيمة التذكرة للشخص ذهابا وعودة (تقديرية)', inp('ticket_amount', v.ticket_amount, 'type="number" step="0.01" min="0"'))}
    ${sec('الراتب والبدلات')}
    ${field('طريقة الأجر', `<select name="pay_basis">${opt('monthly', tr('شهري (مسير الرواتب)'), v.pay_basis || 'monthly')}${opt('daily', tr('باليومية (يُصرف أسبوعيا، م90)'), v.pay_basis || 'monthly')}</select>`)}${field('الأجر اليومي (لعامل اليومية)', inp('daily_rate', v.daily_rate, 'type="number" step="0.01" min="0"'))}
    ${field('الراتب الأساسي', inp('basic', v.basic, 'type="number" step="0.01" min="0" required' + (e ? ' readonly' : '')))}${field('بدل السكن', inp('housing', v.housing, 'type="number" step="0.01" min="0"' + (e ? ' readonly' : '')))}${field('بدل النقل', inp('transport', v.transport, 'type="number" step="0.01" min="0"' + (e ? ' readonly' : '')))}
    ${e ? `<p class="wide muted small" style="margin:0">${esc('لتعديل الأجر أو إضافة بدلات أخرى: صفحة «المستندات والعقود والخطابات» للموظف ← الأجر والبدلات، ليُحفظ السبب وتاريخ السريان في سجل الرواتب.')}</p>` : ''}
    ${sec('التواصل والبنك')}
    ${field('الآيبان', inp('iban', v.iban, 'dir="ltr" placeholder="SA…" maxlength="24"') + '<div class="muted small" id="ibk"></div>')}${field('الجوال', inp('phone', v.phone, 'dir="ltr"'))}${field('البريد', inp('email', v.email, 'dir="ltr" type="email"'))}
    ${e ? '' : sec('العقد والإقامة') + field('نوع العقد', `<select name="ctype">${opt('', tr('— أضيفه لاحقا —'), '')}${opt('fixed', tr('محدد المدة'), '')}${opt('indefinite', tr('غير محدد المدة'), '')}</select>`)
      + field('نهاية العقد (للمحدد المدة)', '<input type="date" name="cend">') + field('تاريخ انتهاء الإقامة (لغير السعودي)', '<input type="date" name="iqexp">')}
    ${typeof cfFields === 'function' ? cfFields('employee', v.custom) : ''}
    ${sec('البيانات الشخصية')}
    ${field('تاريخ الميلاد', `<input type="date" name="birth_date" value="${esc(v.birth_date || '')}">`)}
    ${field('الحالة الاجتماعية', `<select name="marital_status"><option value="">—</option>${Object.entries(MARITAL).map(([k, t]) => opt(k, t, v.marital_status)).join('')}</select>`)}
    ${field('عدد المرافقين', inp('dependents', v.dependents, 'type="number" min="0" max="30"'))}
    ${field('المؤهل الدراسي', `<select name="education"><option value="">—</option>${Object.entries(EDU).map(([k, t]) => opt(k, t, v.education)).join('')}</select>`)}${field('التخصص', inp('specialization', v.specialization))}
    ${field('المهنة الرسمية (قوى/الإقامة)', inp('official_profession', v.official_profession))}
    ${field('العنوان المختصر', inp('short_address', v.short_address, 'dir="ltr" maxlength="9" placeholder="RRRD2929" style="text-transform:uppercase"'))}${field('العنوان الوطني', inp('national_address', v.national_address), 'wide')}
    ${sec('جهة اتصال الطوارئ')}
    ${field('الاسم', inp('emergency_name', v.emergency_name))}${field('صلة القرابة', inp('emergency_relation', v.emergency_relation))}${field('الجوال', inp('emergency_phone', v.emergency_phone, 'dir="ltr"'))}
    ${ccs.length || sites.length || brs.length ? sec('التوزيع') : ''}
    ${brF}
    ${ccs.length ? field('مركز التكلفة، تُحمَّل عليه رواتبه', `<select name="cost_center_id"><option value="">—</option>${ccs.filter(c => c.active !== false || c.id === v.cost_center_id).map(c => opt(c.id, c.code + ' · ' + ((LANG === 'en' && c.name_en) || uN(c.name)), v.cost_center_id)).join('')}</select>`) : ''}
    ${sites.length ? field('موقع العمل، يسجّل حضوره فيه فقط', `<select name="work_site_id"><option value="">${esc(tr('أي موقع من مواقع المنشأة'))}</option>${sites.map(w => opt(w.id, (LANG === 'en' && w.name_en) || uN(w.name), v.work_site_id)).join('')}</select>`) : ''}
    ${ests.length ? field('المنشأة في مدد', `<select name="establishment_id"><option value="">—</option>${ests.filter(x => x.active || x.id === v.establishment_id).map(x => opt(x.id, uN(x.name) + ' · ' + x.mol_no, v.establishment_id)).join('')}</select>`) : ''}
    ${field('بداية الخدمة المحتسبة (إن سبقت المباشرة)', `<input type="date" name="service_from" value="${esc(v.service_from || '')}">` + `<div class="muted small">${esc(tr('لمن تحتسب منشأتك خدمته السابقة: تدخل في مكافأة نهاية الخدمة وفي بلوغ خمس سنوات للإجازة.'))}</div>`)}
    ${sec('رصيد الإجازة السنوية الافتتاحي')}
    <p class="wide muted small" style="margin:0">${esc(tr('للموظفين المنقولين من نظام سابق: رصيده من الإجازة السنوية كما في نهاية التاريخ المحدد، وما يُطلب بعده يُخصم منه. اتركه فارغا إذا كانت كل إجازاته منذ المباشرة مسجّلة في النظام.'))}</p>
    ${field('الرصيد (يوم)', inp('leave_open_days', v.leave_open_days, 'type="number" step="0.5" min="0" max="999"'))}${field('كما في تاريخ', `<input type="date" name="leave_open_date" value="${esc(v.leave_open_date || '')}">`)}
    ${e ? sec('انتهاء الخدمة') + field('تاريخ انتهاء الخدمة', `<input type="date" name="end_date" value="${esc(v.end_date || '')}">`) + field('سبب الانتهاء', `<select name="end_reason">${eosOpts(v.end_reason, v.gender)}${v.end_reason && !EOS_REASONS[v.end_reason] ? opt(v.end_reason, v.end_reason, v.end_reason) : ''}</select>`) : ''}
    ${linkMe ? `<div class="wide note">سيُربط هذا السجل بحسابك.</div>` : ''}
    ${e && !linkMe ? (() => { const l = (cache.logins || {})[e.id]; return `<div class="wide card" style="margin:0;padding:12px"><b>حساب الدخول</b> <span class="muted small">${!l ? 'لا يملك حسابا بعد' : l.by_number ? 'يدخل بالرقم الوظيفي ' + esc(e.emp_no) : 'يدخل ببريده الإلكتروني'}</span>
      <div class="row" style="margin-top:8px"><a class="btn sm" href="#/docs/${e.id}" data-ia="dlgx">المستندات والعقود والخطابات</a>${!S.emp && has('owner', 'admin') && !l ? '<button type="button" class="btn pri sm" id="linkself">هذا أنا، اربط هذا السجل بحسابي</button>' : ''}${!l ? '<button type="button" class="btn sm" id="mklogin">إنشاء دخول للموظف</button>' : l.by_number ? '<button type="button" class="btn sm" id="rspw">إعادة تعيين كلمة المرور</button>' : ''}${e.id !== S.emp ? `<button type="button" class="btn sm danger" id="edel" title="${esc(tr('لسجل أُضيف بالخطأ ولا توجد عليه أي حركات'))}">${esc(tr('حذف السجل'))}</button>` : ''}</div>${!S.emp && has('owner', 'admin') && !l ? `<p class="muted small" style="margin:6px 0 0">${esc('إن كان هذا سجلك أنت، اربطه بحسابك لتظهر لك خدمات الطلبات والإجازات وقسائم راتبك.')}</p>` : ''}</div>`; })() : ''}</div>`;
  const dlg = modal(e ? 'تعديل بيانات موظف' : 'إضافة موظف', body, {
    wide: true, onOk: async f => {
      const fpDrop = e && e.fp_hidden ? fpFormDrop(f, e.fp_hidden, dlg.fpShown) : [];   // 0358: what is hidden from me is not checked and not sent
      fpDrop.forEach(k => { f[k] = k === 'basic' ? '0' : ''; });
      if (!f.emp_no) throw new Error('أدخل الرقم الوظيفي'); if (f.full_name.length < 3) throw new Error('أدخل الاسم الكامل');
      if (f.national_id && !/^[12]\d{9}$/.test(f.national_id)) throw new Error('رقم الهوية/الإقامة 10 أرقام يبدأ بـ 1 أو 2');
      if (!e && !f.nationality) throw new Error(tr('اختر الجنسية: عليها تُحسب التأمينات والتوطين'));   // 0369: asked, never assumed
      if (!e && !f.gender) throw new Error(tr('اختر الجنس: عليه أنواع من الإجازات والحقوق'));
      if (/^2/.test(f.national_id || '') && f.nationality === 'SA') throw new Error(tr('الرقم يبدأ بـ 2 فهو رقم إقامة، والجنسية «سعودي». صحّح الرقم أو اختر الجنسية: عليها تُحسب التأمينات والتوطين'));
      if (f.iban && !/^SA\d{22}$/.test(f.iban.replace(/\s/g, '').toUpperCase())) throw new Error('الآيبان يبدأ بـ SA ويليه 22 رقما');
      if (!(+f.basic >= 0) || f.basic === '') throw new Error('أدخل الراتب الأساسي');
      if (f.probation_end && (new Date(f.probation_end) - new Date(f.hire_date)) / 864e5 > 179) throw new Error('فترة التجربة لا تزيد على 180 يوما، م53');
      if (f.birth_date && new Date(f.birth_date) > new Date(new Date(f.hire_date).setFullYear(new Date(f.hire_date).getFullYear() - 15))) throw new Error('لا يجوز تشغيل من لم يتم 15 سنة، م162');
      const sa = (f.short_address || '').replace(/\s/g, '').toUpperCase(); if (sa && !/^[A-Z]{4}\d{4}$/.test(sa)) throw new Error('العنوان المختصر 4 حروف و4 أرقام مثل RRRD2929');
      if (f.leave_open_date && f.leave_open_days === '') throw new Error('أدخل رصيد الإجازة الافتتاحي');
      if (f.leave_open_date && f.leave_open_date < f.hire_date) throw new Error('تاريخ الرصيد الافتتاحي قبل تاريخ المباشرة');
      if (!e && f.nationality === 'SA' && f.hire_date >= '2024-07-03' && f.gosi_new === '') throw new Error('حدد نظام التأمينات للموظف السعودي: السابق إن كان مسجلا قبل 3 يوليو 2024، أو الجديد');
      if (f.service_from && f.service_from > f.hire_date) throw new Error('بداية الخدمة المحتسبة قبل تاريخ المباشرة أو يومه');
      // 0369: the same checks as the import file. What cannot be right stops; what may be right is shown once, and a second press saves it
      f.phone = IMP66.phone(f.phone);
      { const chk = IMP66.person({ emp_no: f.emp_no, full_name: f.full_name, national_id: f.national_id, iban: (f.iban || '').replace(/\s/g, '').toUpperCase(), phone: f.phone, email: f.email, hire_date: f.hire_date, end_date: f.end_date || null }, others, e, tr), rsv = dutyReserved({ saudi: f.nationality === 'SA', job: f.job_title, prof: f.official_profession, iqama: e && e.iqama_job }) && chk.warns.push(tr('هذه المهنة مقصورة على السعوديين في اللائحة التنفيذية لنظام العمل، والموظف غير سعودي.')), key = chk.warns.join('|');
        if (chk.errs.length) throw new Error(chk.errs.join('\n'));
        if (key && dlg.warned !== key) { dlg.warned = key; throw new Error(chk.warns.join('\n') + '\n' + tr('إن كان صحيحا فاضغط «حفظ» مرة أخرى.')); } }
      if (e && f.end_date && !f.end_reason && f.end_date !== (e.end_date || '')) throw new Error(tr('اختر سبب انتهاء الخدمة: عليه تُحسب المكافأة'));   // a day without its reason became a resignation in the settlement
      if (e && !f.end_date && f.end_reason) f.end_reason = '';
      const pickedShift = await shiftPick(blank(f.shift_id));
      const row = { emp_no: f.emp_no, full_name: f.full_name, national_id: blank(f.national_id), nationality: blank(f.nationality), is_saudi: f.nationality ? f.nationality === 'SA' : (e ? !!e.is_saudi : false), gender: f.gender,
        birth_date: blank(f.birth_date), marital_status: blank(f.marital_status), dependents: f.dependents === '' ? null : +f.dependents, education: blank(f.education), specialization: blank((f.specialization || '').trim()),
        official_profession: blank((f.official_profession || '').trim()), short_address: blank(sa), national_address: blank((f.national_address || '').trim()),
        emergency_name: blank((f.emergency_name || '').trim()), emergency_relation: blank((f.emergency_relation || '').trim()), emergency_phone: blank((f.emergency_phone || '').replace(/[\s-]/g, '')),
        leave_open_days: f.leave_open_days === '' ? null : +f.leave_open_days, leave_open_date: f.leave_open_days === '' ? null : blank(f.leave_open_date), job_title: blank(f.job_title), full_name_en: blank((f.full_name_en || '').trim()), job_title_en: blank((f.job_title_en || '').trim()),
        department_id: blank(f.department_id), manager_id: blank(f.manager_id), hire_date: f.hire_date, probation_end: blank(f.probation_end), shift_id: pickedShift, att_exempt: f.att_exempt === 'true', att_any_place: f.att_any_place === 'true', att_selfie: f.att_selfie === 'true', att_device: f.att_device === 'true', is_muslim: f.is_muslim !== 'false', ot_consent_year: f.ot_consent_year ? +f.ot_consent_year : null,
        can_request_purchase: f.can_request_purchase === 'true', ticket_every: f.ticket_every ? +f.ticket_every : null, ticket_persons: Math.max(1, +f.ticket_persons || 1), ticket_class: f.ticket_class || 'economy', ticket_dest: blank((f.ticket_dest || '').trim()), ticket_dest_en: blank((f.ticket_dest_en || '').trim()), ticket_amount: f.ticket_amount === '' ? null : +f.ticket_amount, gosi_new: f.gosi_new === '' ? null : f.gosi_new === 'true', gcc_emp_pct: f.gcc_emp_pct === '' || f.gcc_emp_pct == null ? null : +f.gcc_emp_pct, gcc_er_pct: f.gcc_er_pct === '' || f.gcc_er_pct == null ? null : +f.gcc_er_pct,
        service_from: blank(f.service_from), ...(ests.length ? { establishment_id: blank(f.establishment_id) } : {}), ...(grades.length ? { grade_id: blank(f.grade_id) } : {}), ...(brs.length ? { branch_id: blank(f.branch_id) } : {}), ...(ccs.length ? { cost_center_id: blank(f.cost_center_id) || ((brs.find(b => b.id === f.branch_id) || {}).cost_center_id || null) } : {}), ...(sites.length ? { work_site_id: blank(f.work_site_id) } : {}),
        pay_basis: f.pay_basis === 'daily' ? 'daily' : 'monthly', daily_rate: f.daily_rate === '' || f.daily_rate == null ? null : +f.daily_rate, basic: +f.basic, housing: +f.housing || 0, transport: +f.transport || 0, iban: f.iban ? f.iban.replace(/\s/g, '').toUpperCase() : null, phone: blank(f.phone), email: blank(f.email) };
      if (typeof cfCollect === 'function' && cfDefs('employee').length) row.custom = cfCollect(f, 'employee', e && e.custom);
      if (e) { Object.assign(row, { end_date: blank(f.end_date), end_reason: blank(f.end_reason) }); fpDrop.forEach(k => delete row[k]); await db.upd('employees', { id: 'eq.' + e.id }, row); }
      else {
        if (f.ctype === 'fixed' && !f.cend) throw new Error('أدخل تاريخ نهاية العقد المحدد المدة');
        const [x] = await db.ins('employees', Object.assign(row, { company_id: S.cid }));
        if (f.ctype) await db.rpc('contract_add', { p_company: S.cid, p_emp: x.id, p_type: f.ctype, p_start: f.hire_date, p_end: f.ctype === 'fixed' ? f.cend : null, p_monthly: true, p_clause: false, p_notes: null }).catch(er => toast(er.message));
        if (f.iqexp) await db.ins('employee_documents', { company_id: S.cid, employee_id: x.id, doc_type: 'iqama', doc_no: blank(f.national_id), expiry_date: f.iqexp }).catch(er => toast(er.message));
        if (linkMe) { await db.upd('members', { company_id: 'eq.' + S.cid, user_id: 'eq.' + S.session.user.id }, { employee_id: x.id }); await loadContext(); shell(); }
      }
      cache.emps = null; toast('تم الحفظ'); route();
      if (typeof profWageWarn === 'function' && row.basic != null) profWageWarn(row.job_title, row.basic, row.housing, row.basic + row.housing + row.transport, row.is_saudi);   // 0322: under the profession's figure (a warning, never a block)
    }
  });
  if ($('#devrst', dlg)) $('#devrst', dlg).onclick = async ev => { const b = ev.currentTarget;   // a new phone (0173): the next punch registers it
    try { await db.rpc('att_device_reset', { p_emp: e.id }); b.parentElement.textContent = tr('أُلغي الربط: أول بصمة من الجوال الجديد تسجّله'); cache.emps = null; } catch (er) { toast(er.message); } };
  const ibf = $('#mform', dlg).iban, ibu = () => { const i = (ibf.value || '').replace(/\s/g, '').toUpperCase(), b = /^SA\d{4}/.test(i) && SA_BANKS[i.slice(4, 6)]; $('#ibk', dlg).textContent = b ? tr(b[1]) : ''; };
  ibf.addEventListener('input', ibu); ibu();
  if (e && $('[name=end_reason]', dlg)) eosReason(dlg, $('[name=end_reason]', dlg), () => $('[name=gender]', dlg).value);
  if (typeof sensForm === 'function') sensForm(dlg, e);   // 0332: ID, IBAN and pay masked when the company asks
  // probation end is computed from hire date + chosen duration (still editable by hand)
  const _hd = $('#mform', dlg).hire_date, _pd = $('#mform', dlg).prob_days, _pe = $('#mform', dlg).probation_end;
  const _recalc = () => { const d = +_pd.value; if (d && _hd.value) _pe.value = addDays(_hd.value, d); };
  _pd.addEventListener('change', _recalc);
  _hd.addEventListener('change', () => { if (+_pd.value) _recalc(); });
  if (e && $('#mklogin', dlg)) $('#mklogin', dlg).onclick = () => createStaffLogin(e);
  if (e && $('#edel', dlg)) $('#edel', dlg).onclick = async () => {
    if (!await confirmBox(tr('حذف سجل الموظف'), tr('يُحذف سجل') + ' ' + uT(e.full_name) + ' ' + tr('ودخوله إن وُجد، ويخرج من مسودة المسير التي لم يوقّعها أحد. لا يُحذف إذا كانت عليه أي حركات (طلبات أو رواتب معتمدة أو مستندات)؛ أنهِ خدمته بدلا من ذلك.'), tr('حذف'))) return;
    try { await db.rpc('employee_delete', { p_emp: e.id }); cache.emps = null; cache.logins = null; toast(tr('حُذف السجل')); route(); } catch (er) { toast(er.message); } };
  if (e && $('#rspw', dlg)) $('#rspw', dlg).onclick = () => resetStaffPassword(e);
  if (e && $('#linkself', dlg)) $('#linkself', dlg).onclick = async () => {
    if (!await confirmBox('ربط السجل بحسابك', 'سيُربط سجل الموظف «' + uT(e.full_name) + '» بحسابك الحالي، فتظهر لك خدمات الطلبات والإجازات وقسائم راتبك. تأكد أن هذا سجلك أنت.', 'ربط')) return;
    try { await db.upd('members', { company_id: 'eq.' + S.cid, user_id: 'eq.' + S.session.user.id }, { employee_id: e.id }); await loadContext(); dlg.close(); shell(); toast('تم ربط حسابك بسجلك'); route(); }
    catch (er) { toast(er.message); }
  };
}

/* ===== staff logins by employee number ===== */
// temporary password HR hands over; the employee must replace it at first sign-in
function tempPassword() {
  const A = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789', r = crypto.getRandomValues(new Uint32Array(8));
  let p = ''; for (const x of r) p += A[x % A.length]; return p;
}
async function createStaffLogin(e) {
  if (!/^[A-Za-z0-9_-]{1,20}$/.test(e.emp_no)) return toast('الرقم الوظيفي يجب أن يكون أرقاما أو حروفا إنجليزية ليُستخدم في الدخول');
  const roles = INVITABLE(), brs = (await branchesList()).filter(b => b.active !== false || b.id === e.branch_id);
  modal('إنشاء دخول: ' + uT(e.full_name), `<p>سيدخل الموظف برمز المنشأة <b class="num">${esc(S.company.code)}</b> ثم <b>رقمه الوظيفي ${esc(e.emp_no)}</b> وكلمة مرور مؤقتة تظهر لك الآن، ويُطلب منه تغييرها عند أول دخول.</p>
    ${field('الصلاحية', `<select name="role">${roles.map(r => opt(r, ROLES[r], 'employee')).join('')}</select>`)}
    ${brs.length ? field('الفرع', `<select name="branch"><option value="">—</option>${brs.map(b => opt(b.id, b.code + ' · ' + brName(b), e.branch_id)).join('')}</select>`) + `<p class="muted small" style="margin-top:0">${esc(tr('من سجل الموظف: تأخذ مستنداته هذا الفرع، وتفتح نقطة البيع والمخزون على مستودعه. لا يقيّد ما يراه.'))}</p>` : ''}
    <p class="muted small">${esc(tr('موظف مبيعات أو مشتريات أو تسويق أو مشاريع؟ أنشئ دخوله، ثم من «المستخدمون والدعوات» اضغط «الصلاحيات» واختر القالب المناسب.'))}</p>`, {
    ok: 'إنشاء الدخول', onOk: async f => {
      const pw = tempPassword();
      // 0186: the server clears any account someone else made with this address and gives a one-time code; the account made here
      // proves itself with that code (using its own token), and only such an account is linked — no sign-in can be taken over early
      const nonce = await db.rpc('staff_login_prepare', { p_company: S.cid, p_employee: e.id, p_role: f.role });
      const res = await authApi.createStaff(staffEmail(S.company.code, e.emp_no), pw);
      if (res.existed) throw new Error(tr('أُنشئ حساب بهذا الرقم للتو من مكان آخر — أعد المحاولة'));
      if (!res.token) throw new Error(tr('تأكيد البريد مفعّل في إعدادات تسجيل الدخول؛ أطفئه ليعمل دخول الموظفين'));
      const cr = await fetch(CFG.url + '/rest/v1/rpc/staff_login_claim', { method: 'POST', headers: { apikey: CFG.key, 'Content-Type': 'application/json', Authorization: 'Bearer ' + res.token }, body: JSON.stringify({ p_nonce: nonce }) });
      if (!cr.ok) throw new Error(tr('تعذّر تأكيد الحساب الجديد — أعد المحاولة'));
      await db.rpc('link_staff_login', { p_company: S.cid, p_employee: e.id, p_role: f.role });
      // 0373: the server gives the branch of the employee record; another choice is written after it
      if (brs.length && (f.branch || '') !== (e.branch_id || '')) await db.rpc('member_branch_set', { p_company: S.cid, p_user: (await db.get('members', { company_id: 'eq.' + S.cid, employee_id: 'eq.' + e.id, select: 'user_id' }))[0].user_id, p_branch: blank(f.branch) }).catch(er => toast(er.message));
      cache.logins = null; route(); setTimeout(() => credentialsBox(e, pw, false), 60);
    }
  });
}
/* employees who asked for a new password from the sign-in screen (0129) */
async function pwNotifs(add, safe) { if (!isHR()) return; const r = await safe(db.get('staff_password_requests', Object.assign(C(), { status: 'eq.open', select: 'id' }))); if (r && r.length) add(r.length + ' طلبات إعادة كلمة مرور من الموظفين', '#/employees', { hot: 1 }); }
async function staffPwBanner(page, em) {
  const rows = await db.get('staff_password_requests', Object.assign(C(), { status: 'eq.open', order: 'created_at' })).catch(() => []); if (!rows.length || !$('.head', page)) return;
  $('.head', page).insertAdjacentHTML('afterend', `<div class="note warn" id="pwreq"><b>${esc(tr('طلبات إعادة كلمة المرور'))}</b>${rows.map(r => { const e = em[r.employee_id] || {}; return `<div class="row" style="justify-content:space-between;align-items:center;gap:8px;margin-top:6px"><span>${esc(uT(e.full_name) || '')} <span class="num muted">${esc(e.emp_no || '')}</span></span><span class="row" style="gap:6px"><button class="btn sm pri" data-pwr="${r.employee_id}">${esc(tr('إصدار كلمة مؤقتة'))}</button><button class="btn sm" data-pwd="${r.id}">${esc(tr('تجاهل'))}</button></span></div>`; }).join('')}<p class="small muted" style="margin:8px 0 0">${esc(tr('تأكد من هوية الموظف قبل تسليمه كلمة المرور.'))}</p></div>`);
  $$('[data-pwr]', page).forEach(b => b.onclick = () => resetStaffPassword(em[b.dataset.pwr]));
  $$('[data-pwd]', page).forEach(b => b.onclick = async () => { try { await db.rpc('staff_password_dismiss', { p_id: b.dataset.pwd }); route(); } catch (e) { toast(e.message); } });
}
function resetStaffPassword(e) {
  modal('إعادة تعيين كلمة المرور: ' + uT(e.full_name), '<p>تتوقف كلمة المرور الحالية وتظهر لك كلمة مؤقتة جديدة، ويُطلب من الموظف تغييرها عند الدخول.</p>', {
    ok: 'إعادة التعيين', onOk: async () => { const pw = tempPassword(); const mail = await db.rpc('reset_staff_password', { p_company: S.cid, p_employee: e.id, p_password: pw }); route(); setTimeout(() => credentialsBox(e, pw, false, mail || null), 60); }
  });
}
/* ===== WhatsApp: opens the chat with the message typed; the user presses send (nothing is sent automatically) ===== */
function waPhone(p) {   // Saudi numbers in any usual form, and international numbers with their country code; Arabic digits are accepted
  const s = String(p || '').replace(/[٠-٩]/g, c => c.charCodeAt(0) - 0x660).replace(/[۰-۹]/g, c => c.charCodeAt(0) - 0x6F0).trim();
  let d = s.replace(/\D/g, ''); if (/^00/.test(d)) d = d.slice(2);
  if (/^05\d{8}$/.test(d)) d = '966' + d.slice(1); else if (/^5\d{8}$/.test(d)) d = '966' + d;
  if (/^9665\d{8}$/.test(d)) return d;
  return !/^966/.test(d) && (/^(\+|00)/.test(s) ? /^[1-9]\d{7,14}$/ : /^[1-9]\d{10,14}$/).test(d) ? d : '';
}
const waUrl = (phone, text) => 'https://wa.me/' + waPhone(phone) + '?text=' + encodeURIComponent(sarWords(xClean(text)));
const waBtn = (phone, text, label = 'إرسال واتساب', cls = 'btn wa') => `<a class="${cls}" target="_blank" rel="noopener" href="${esc(waUrl(phone, text))}">${esc(label)}</a>`;
async function credentialsBox(e, pw, warnConfirm, mail) {
  let held = {}; if (e.id) { try { held = await contactHeld(e.id, e.phone, ''); } catch (er) { held = { phone: true }; } if (held.phone) e = { ...e, phone: '' }; }   // 0358
  const link = location.origin + location.pathname + (mail ? '' : '?c=' + S.company.code);
  const msg = mail ? 'بيانات دخولك لنظام وعد (' + S.company.name + '):\nالرابط: ' + link + '\nادخل من «دخول الإدارة» ببريدك\nالبريد الإلكتروني للدخول: ' + mail + '\nكلمة المرور المؤقتة: ' + pw + '\nسيُطلب منك تغييرها عند أول دخول.'
    : 'بيانات دخولك لنظام وعد (' + S.company.name + '):\nالرابط: ' + link + '\nرمز المنشأة: ' + S.company.code + '\nالرقم الوظيفي: ' + e.emp_no + '\nكلمة المرور المؤقتة: ' + pw + '\nسيُطلب منك تغييرها عند أول دخول.';
  const row = (t, v) => `<tr><td class="muted">${t}</td><td class="num" style="font-weight:700;font-size:17px">${esc(v)}</td></tr>`;
  const d = modal('بيانات دخول ' + uT(e.full_name), `${warnConfirm ? '<div class="err">خيار «Confirm email» مفعّل في Supabase، فلن يستطيع الموظف الدخول حتى يُطفأ.</div>' : ''}
    <div class="tw"><table><tbody>${mail ? row('البريد الإلكتروني للدخول', mail) : row('رمز المنشأة', S.company.code) + row('الرقم الوظيفي', e.emp_no)}${row('كلمة المرور المؤقتة', pw)}</tbody></table></div>${mail ? `<p class="muted small">${esc(tr('ادخل من «دخول الإدارة» ببريدك'))}</p>` : ''}
    <p class="muted small">لن تظهر كلمة المرور مجددا. أعطها للموظف الآن، ويمكنك إعادة تعيينها لاحقا.</p>
    <div class="row" style="justify-content:center">${waBtn(e.phone, tr(msg), waPhone(e.phone) ? 'إرسال واتساب إلى ' + e.phone : 'إرسال واتساب')}<button type="button" class="btn pri" id="cpm">نسخ الرسالة</button>${navigator.share ? '<button type="button" class="btn" id="shm">مشاركة</button>' : ''}</div>
    ${held.phone ? heldNote(held) : waPhone(e.phone) ? '' : '<p class="muted small" style="text-align:center">لا يوجد جوال صحيح في سجل الموظف، سيفتح واتساب لتختار المحادثة بنفسك.</p>'}`);
  $('#cpm', d).onclick = async ev => { try { await navigator.clipboard.writeText(tr(msg)); ev.target.textContent = 'نُسخت ✓'; } catch (er) { toast('تعذر النسخ، انسخ البيانات من الجدول'); } };
  if ($('#shm', d)) $('#shm', d).onclick = () => navigator.share({ text: tr(msg) }).catch(() => {});
}


/* ===== payroll ===== */
VIEWS['#/payroll'] = async (page, arg) => {
  if (!(isHR() || has('finance') || hrCan('hr_pay'))) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة للموارد البشرية والمالية.'))}</div>`; return; }
  if (arg) return payrollRun(page, arg);
  const [runs, pgs] = await Promise.all([db.get('payroll_runs', { company_id: 'eq.' + S.cid, order: 'year.desc,month.desc' }), db.get('pay_groups', { company_id: 'eq.' + S.cid, order: 'name' }).catch(() => [])]);
  const pgm = Object.fromEntries(pgs.map(g => [g.id, g])), pgOn = pgs.filter(g => g.active);   // 0337: payroll groups (several regular payrolls a month)
  const pl = runs.length ? await db.get('payroll_lines', { run_id: 'in.(' + runs.slice(0, 36).map(r => r.id).join(',') + ')', select: 'run_id,gross,net,arrears' }).catch(() => []) : [], ps = {};
  pl.forEach(l => { const x = ps[l.run_id] || (ps[l.run_id] = { n: 0, g: 0, net: 0 }); x.n++; x.g += n0(l.gross); x.a = n0(x.a) + n0(l.arrears); x.net += n0(l.net); });
  const d = new Date();
  const cut = S.company && S.company.payroll_cutoff;
  page.innerHTML = `<div class="head"><div><h1>مسير الرواتب</h1><div class="muted small">${cut ? esc(tr('يوم الإقفال')) + ' <span class="num">' + cut + '</span> · ' + esc(tr('الحضور والغياب والإضافي من يوم')) + ' <span class="num">' + cut + '</span> ' + esc(tr('في الشهر السابق إلى يوم')) + ' <span class="num">' + (cut - 1) + '</span>' : esc(tr('بدون يوم إقفال، الحضور والغياب حسب الشهر الميلادي'))}</div></div>
    <div class="row">${isHR() ? '<button class="btn" id="cut">يوم الإقفال</button>' : ''}${has('owner', 'admin') ? `<button class="btn" id="ccal">${esc(tr('تقويم عقود العمل'))}</button> <button class="btn" id="hrb">${esc(tr('أجر الساعة'))}</button>` : ''}${payPrep() ? `<a class="btn" href="#/paygroups">${esc(tr('مجموعات الرواتب'))}</a>` : ''}${payPrep() ? '<button class="btn pri" id="np">إعداد مسير شهر</button>' : ''}</div></div>
    ${tbl([{ t: 'الشهر', h: r => `${r.month}/${r.year}` }, ...(pgs.length ? [{ t: 'المجموعة', h: r => r.group_id ? `<span data-nt>${esc((pgm[r.group_id] || {}).name || '')}</span>` : esc(tr('المسير الرئيسي')) }] : []), { t: 'تاريخ الصرف', h: r => fdate(r.pay_date || (r.paid_at && saT(r.paid_at).slice(0, 10))) }, { t: 'الموظفون', r: 1, h: r => ps[r.id] ? `<span class="num">${ps[r.id].n}</span>` : '—' }, { t: 'إجمالي الرواتب', r: 1, h: r => ps[r.id] ? money(ps[r.id].g) : '—' }, ...(Object.values(ps).some(x => n0(x.a)) ? [{ t: 'مستحقات الشهر السابق', r: 1, h: r => ps[r.id] && n0(ps[r.id].a) ? money(ps[r.id].a) : '—' }] : []), { t: 'الصافي', r: 1, h: r => ps[r.id] ? money(ps[r.id].net) : '—' }, { t: 'الحالة', h: r => badge(r.status) }], runs, { empty: 'لا توجد مسيرات', onRow: true })}`;
  bindRows(page, runs, r => location.hash = '#/payroll/' + r.id);
  if ($('#cut', page)) $('#cut', page).onclick = () => modal('يوم إقفال الرواتب', `${field('يوم الإقفال', `<select name="c"><option value="">${esc(tr('بدون إقفال (الشهر الميلادي)'))}</option>${[...Array(27)].map((_, i) => opt(i + 2, i + 2, String(cut || ''))).join('')}</select>`)}
    <p class="muted small">${esc(tr('مثال يوم 21: مسير أكتوبر يحسب الحضور والغياب والإضافي والإجازات من 21 سبتمبر إلى 20 أكتوبر. من ينضم يوم 21 أو بعده لا يدخل مسير أكتوبر، وتُصرف له أيام أكتوبر في مسير نوفمبر كمستحقات الشهر السابق مع راتب نوفمبر كاملا. المغادر يُحسب له إلى آخر يوم عمل.'))}</p>
    <p class="muted small">${esc(tr('تنبيه: المادة 90 تلزم بصرف الأجر الشهري مرة في الشهر على الأقل، فالمنضم بعد الإقفال يتأخر أول راتب له.'))}</p>`, {
    ok: 'حفظ', onOk: async f => { await db.rpc('payroll_cutoff_set', { p_company: S.cid, p_day: f.c ? +f.c : null }); await loadContext(); toast('تم الحفظ'); route(); } });
  if ($('#hrb', page)) $('#hrb', page).onclick = s81Hour;
  // 0267 (Art. 10): the calendar in which the contracts' periods are counted (service years for Art. 84/85, the five years of Art. 109)
  if ($('#ccal', page)) $('#ccal', page).onclick = () => { const cc = (S.company || {}).contract_calendar || 'g';
    modal(tr('تقويم عقود العمل'), `${field('التقويم', `<select name="c">${opt('g', tr('الميلادي'), cc)}${opt('h', tr('الهجري (أم القرى)'), cc)}</select>`)}
    <p class="muted small">${esc(tr('المادة 10: تحسب المدد في نظام العمل بالتقويم الهجري ما لم ينص عقد العمل أو لائحة تنظيم العمل على خلاف ذلك. نصوص العقود في وعد تذكر التقويم الذي تختاره هنا، وبه تُحسب سنوات الخدمة لمكافأة نهاية الخدمة (المادتان 84 و85) والسنوات الخمس للإجازة السنوية (المادة 109). اختره مرة واحدة ووافقه مع عقود موظفيك.'))}</p>`,
      { ok: 'حفظ', onOk: async f => { await db.rpc('contract_calendar_set', { p_company: S.cid, p_cal: f.c }); await loadContext(); toast(tr('تم الحفظ')); } }); };
  if ($('#np', page)) $('#np', page).onclick = () => { const pm = modal('إعداد مسير', `<div class="fg">${field('السنة', inp('y', d.getFullYear(), 'type="number"'))}${field('الشهر', `<select name="m">${[...Array(12)].map((_, i) => opt(i + 1, i + 1, d.getMonth() + 1)).join('')}</select>`)}${field('تاريخ الصرف', `<input type="date" name="pd" value="${today()}">`)}${pgOn.length ? field('المجموعة', `<select name="g"><option value="">${esc(tr('المسير الرئيسي (من ليسوا في مجموعة)'))}</option>${pgOn.map(g => opt(g.id, uN(g.name))).join('')}</select>`, 'wide') : ''}</div><p class="muted small">يحتسب النظام التأمينات والغياب وأقساط السلف تلقائيا. يمكنك إعادة الإعداد ما دام المسير مسودة.</p>`, {
    ok: 'إعداد', onOk: async f => { const id = await db.rpc('payroll_prepare', { p_company: S.cid, p_year: +f.y, p_month: +f.m, p_pay_date: blank(f.pd), p_group: blank(f.g) }); location.hash = '#/payroll/' + id; }
  });
    // 0411: the pay date follows the month chosen (it stayed today's date for a later month's payroll)
    const pd = $('input[name=pd]', pm), fit = () => { const y = $('input[name=y]', pm).value, m = String($('select[name=m]', pm).value).padStart(2, '0'), a = `${y}-${m}-01`; if (!/^\d{4}$/.test(y)) return; pd.min = a; if (pd.value && pd.value < a) pd.value = a > today() ? `${y}-${m}-${new Date(+y, +m, 0).getDate()}` : today(); };
    $('input[name=y]', pm).oninput = fit; $('select[name=m]', pm).onchange = fit; };
};
// the sign-off steps of a payroll run, with who signed and when
function paySteps(run) {
  const st = [['مدير الموارد البشرية', run.hr_ok_name, run.hr_ok_at], ['المالية', run.fin_ok_name, run.fin_ok_at], ['المدير العام', run.approved_name, run.status !== 'draft' ? run.approved_at : null]];
  const next = st.findIndex(x => !x[2]);
  return (run.prepared_name ? `<div class="muted small" style="margin:4px 0">${esc(tr('أعدّه'))}: ${esc(uT(run.prepared_name))} · <span class="num">${esc(saT(run.prepared_at).slice(0, 10))}</span></div>` : '') + `<div class="paysteps">${st.map(([t, n, at], i) => `<div class="pstep${at ? ' done' : i === next ? ' now' : ''}"><b>${at ? '✓ ' : ''}${esc(tr(t))}</b><span class="small muted">${at ? esc(n || '') + ' · <span class="num">' + esc(saT(at).slice(0, 10)) + '</span>' : esc(tr(i === next ? 'بانتظار الاعتماد' : '—'))}</span></div>`).join('')}</div>`;
}
// the printed payroll sheet: every employee with the totals, and the three approvals with names, dates and signature lines
function payrollPrint(run, lines, em) {
  const sum = f => lines.reduce((a, l) => a + n0(f(l)), 0);
  const cols = [['الرقم', l => (em[l.employee_id] || {}).emp_no || '', 0], ['الموظف', l => (em[l.employee_id] || {}).full_name || '', 0], ['الأساسي', l => n0(l.basic), 1], ['السكن', l => n0(l.housing), 1],
    ['بدلات وإضافي ومكافآت', l => lineOther(l), 1], ['التأمينات', l => n0(l.gosi), 1], ['حسميات أخرى', l => r2(lineDed(l) - n0(l.gosi)), 1], ['الصافي', l => n0(l.net), 1]];
  const n = document.createElement('div'); n.className = 'pdoc';
  const sig = [['أعدّه واعتمده: مدير الموارد البشرية', run.hr_ok_name, run.hr_ok_at], ['اعتمدته: المالية', run.fin_ok_name, run.fin_ok_at], ['الاعتماد النهائي: المدير العام', run.approved_name, run.status !== 'draft' ? run.approved_at : null]];
  n.innerHTML = printHead(tr('مسير رواتب شهر') + ' ' + run.month + '/' + run.year) + (run.status === 'draft' ? `<p class="small"><b>${esc(tr('مسودة، لم يكتمل الاعتماد'))}</b></p>` : '') +
    `<table class="ptbl"><thead><tr>${cols.map(c => `<th>${esc(tr(c[0]))}</th>`).join('')}</tr></thead><tbody>${lines.map(l => `<tr>${cols.map(c => `<td${c[2] ? ' class="num"' : ''}>${c[2] ? money(c[1](l)) : esc(c[1](l))}</td>`).join('')}</tr>`).join('')}</tbody>
    <tfoot style="display:table-row-group"><tr><td colspan="2"><b>${esc(tr('إجمالي المسير كله'))} (${esc(arCount(lines.length, 'موظف'))})</b></td>${cols.slice(2).map(c => `<td class="num"><b>${money(sum(c[1]))}</b></td>`).join('')}</tr></tfoot></table>
    <p class="small">${esc(tr('حصة المنشأة في التأمينات'))}: <span class="num">${money(sum(l => l.employer_gosi))}</span>${run.pay_date ? ' · ' + esc(tr('تاريخ الصرف')) + ': <span class="num">' + esc(run.pay_date) + '</span>' : ''}</p>
    <div class="psig">${sig.map(([t, nm, at]) => `<div><b>${esc(tr(t))}</b><div>${esc(tr('الاسم'))}: ${esc(at ? nm || '' : '')}</div><div>${esc(tr('التاريخ'))}: <span class="num">${esc(at ? saT(at).slice(0, 10) : '')}</span></div><div class="psl">${esc(tr('التوقيع'))}:</div></div>`).join('')}</div>`;
  printWith(n, '@page{size:A4 landscape;margin:10mm}');
}
async function payrollRun(page, id) {
  const [[run], lines, em] = await Promise.all([db.get('payroll_runs', { id: 'eq.' + id }), db.get('payroll_lines', { run_id: 'eq.' + id }), employeesMap(true)]);
  if (!run) throw new Error('المسير غير موجود');
  const [grp] = run.group_id ? await db.get('pay_groups', { id: 'eq.' + run.group_id, select: 'name' }).catch(() => []) : [];   // 0337: the payroll's group
  accessNote('payroll', { ref: id, label: run.month + '/' + run.year });
  // 0271: a big company's preparation is calculated 400 lines a call; the rest is finished here with its progress, then the run is drawn
  const pend = run.status === 'draft' ? lines.filter(l => l.calc_pending).length : 0;
  if (pend) {
    if (!payPrep()) { page.innerHTML = `<div class="note">${esc(tr('لم يكتمل احتساب المسير بعد؛ يكمله من أعدّه.'))}</div>`; return; }
    page.innerHTML = `<div class="card"><h2>${esc(tr('جارٍ احتساب المسير'))} ${run.month}/${run.year}</h2><p role="status" id="pprog"></p><progress id="ppbar" max="${lines.length}" value="${lines.length - pend}" style="width:100%"></progress></div>`;
    let left = pend; const show = () => { if ($('#pprog', page)) { $('#pprog', page).textContent = tr('بقي') + ' ' + left + ' ' + trOf() + ' ' + lines.length; $('#ppbar', page).value = lines.length - left; } };
    show();
    while (left > 0 && page.isConnected) { left = await db.rpc('payroll_prepare_continue', { p_run: id, p_limit: 400 }); show(); }
    if (page.isConnected) route(); return;
  }
  lines.sort((a, b) => String((em[a.employee_id] || {}).emp_no).localeCompare(String((em[b.employee_id] || {}).emp_no)));
  const sum = k => lines.reduce((a, l) => a + n0(l[k]), 0);
  const draft = run.status === 'draft', hasArr = lines.some(l => n0(l.arrears)), hasLv = lines.some(l => n0(l.leave_paid)), hasHa = lines.some(l => n0(l.housing_paid)), hasCy = lines.some(l => n0(l.carry_in) || n0(l.carry_out));
  // three-step sign-off (0113): HR, then finance, then the general manager's final approval that posts the entry
  const step = !run.hr_ok_at ? 'hr' : !run.fin_ok_at ? 'fin' : 'gm';
  const signBtn = !draft || !lines.length ? '' : step === 'hr' && has('owner', 'admin', 'hr') ? `<button class="btn pri" id="sg">${esc(tr('اعتماد الموارد البشرية'))}</button>`
    : step === 'fin' && has('owner', 'finance') ? `<button class="btn pri" id="sg">${esc(tr('اعتماد المالية'))}</button>`
    : step === 'gm' && has('owner') ? `<button class="btn pri" id="ap">${esc(tr('الاعتماد النهائي وترحيل القيد'))}</button>` : '';
  page.innerHTML = `<div class="head"><div><a href="#/payroll" class="small back">المسيرات</a><h1>مسير ${run.month}/${run.year}${grp ? ` · <span data-nt>${esc(grp.name)}</span>` : ''} ${badge(run.status)}</h1><div class="muted">${esc(arCount(lines.length, 'موظف'))} · الصافي <b class="num">${money(sum('net'))}</b></div>${run.att_from ? `<div class="muted small">${esc(tr('فترة الحضور والغياب والإضافي'))}: <span class="num">${fdate(run.att_from)} – ${fdate(run.att_to)}</span></div>` : ''}</div>
    <div class="row">${draft && payPrep() ? '<button class="btn" id="re">إعادة الاحتساب</button>' : ''}${draft && payPrep() && !(S.company || {}).att_enabled ? `<button class="btn" id="otf">${esc(tr('إضافة الإضافي المعتمد مسبقا'))}</button>` : ''}${signBtn}${draft && (run.hr_ok_at || run.fin_ok_at) && has('owner', 'admin', 'hr', 'finance') ? `<button class="btn" id="rt">${esc(tr('إرجاع للتعديل'))}</button>` : ''}${run.status === 'approved' && has('owner', 'finance') ? '<button class="btn pri" id="pd">تسجيل الصرف</button>' : ''}<button class="btn" id="prn">${esc(tr('طباعة المسير'))}</button><button class="btn" id="gos">تقرير التأمينات</button>${run.status !== 'draft' ? '<button class="btn" id="wps">ملف حماية الأجور</button>' : ''}${run.status !== 'draft' ? `<button class="btn" id="bkf">${esc(tr('ملف البنك'))}</button>` : ''}${run.status !== 'draft' && (has('owner', 'admin', 'hr', 'finance') || hrCan('hr_pay')) ? `<a class="btn" href="#/payslipmail/${run.id}">${esc(tr('إرسال القسائم بالبريد'))}</a>` : ''}</div></div>
    ${paySteps(run)}${draft && run.return_note ? `<div class="note">${esc(tr('أُعيد المسير للتعديل'))}: ${esc(run.return_note)}</div>` : ''}
    ${tbl([{ t: 'الموظف', h: l => esc(uT((em[l.employee_id] || {}).full_name) || '') + (l.paid_days != null && l.paid_days < 30 ? ` <span class="badge" title="${esc(tr('جزء من الشهر'))}">${l.paid_days}/30</span>` : '') }, { t: 'الإجمالي', r: 1, h: l => money(l.gross) }, ...(hasArr ? [{ t: 'مستحقات الشهر السابق', r: 1, h: l => n0(l.arrears) ? money(l.arrears) + ` <span class="muted small num">(${l.arrears_days})</span>` : '—' }] : []), { t: 'إضافي', r: 1, h: l => money(l.overtime) }, { t: 'مكافأة', r: 1, h: l => money(l.bonus) },
      { t: 'التأمينات', r: 1, h: l => money(l.gosi) }, { t: 'بدون أجر', r: 1, h: l => money(l.absence) }, { t: 'غياب وتأخير', r: 1, h: l => money(n0(l.att_absence) + n0(l.late_deduction)) }, { t: 'مرضية', r: 1, h: l => money(l.sick_deduction) }, { t: 'غرامات وجزاءات', r: 1, h: l => money(n0(l.deductions) + n0(l.penalty_fine)) }, { t: 'تلفيات', r: 1, h: l => money(l.damages) }, { t: 'سلفة', r: 1, h: l => money(l.advance) }, ...(hasLv ? [{ t: 'أجر إجازة مقدم', r: 1, h: l => money(l.leave_paid) }] : []), ...(hasHa ? [{ t: 'سكن مقدم', r: 1, h: l => money(l.housing_paid) }] : []), ...(hasCy ? [{ t: 'مستحق من الشهر السابق', r: 1, h: l => money(l.carry_in) + (n0(l.carry_out) ? ` <span class="badge" title="${esc(tr('يُحسم في المسير التالي'))}">+${money(l.carry_out)}</span>` : '') }] : []), { t: 'الصافي', r: 1, h: l => '<b>' + money(l.net) + '</b>' }],
      lines, { onRow: true, sticky: true, foot: `<td>الإجمالي</td>${['gross', ...(hasArr ? ['arrears'] : []), 'overtime', 'bonus', 'gosi', 'absence', 'att', 'sick_deduction', 'fines', 'damages', 'advance', ...(hasLv ? ['leave_paid'] : []), ...(hasHa ? ['housing_paid'] : []), ...(hasCy ? ['carry_in'] : []), 'net'].map(k => `<td class="r num">${money(k === 'att' ? sum('att_absence') + sum('late_deduction') : k === 'fines' ? sum('deductions') + sum('penalty_fine') : sum(k))}</td>`).join('')}` })}
    <p class="muted small">المرضية: أول 30 يوما بأجر كامل، ثم 60 يوما بثلاثة أرباع الأجر، ثم 30 يوما بدون أجر خلال سنة الإجازة المرضية (م117). قسط السلفة لا يتجاوز 10% من الأجر (م92)، ومجموع الحسميات لا يتجاوز نصف الأجر (م93).</p>
    <p class="muted small">حصة المنشأة في التأمينات: <span class="num">${money(sum('employer_gosi'))}</span></p>`;
  const openLine = l => {
    if (!(draft && payPrep())) return payslip(Object.assign({ _r: run }, l), em[l.employee_id]);
    const cap5 = r2(n0(l.gross) / 30 * 5);
    const md = modal('تعديل بند: ' + uT((em[l.employee_id] || {}).full_name), `<div class="fg">${field('ساعات العمل الإضافي', inp('ot', l.overtime_hours, 'type="number" step="0.5" min="0"'))}${field('مكافأة', inp('b', l.bonus, 'type="number" step="0.01" min="0"'))}${field('غرامات جزائية (حد ' + money(cap5) + ')', inp('d', l.deductions, 'type="number" step="0.01" min="0"'))}${field('اقتطاع تلفيات (حد ' + money(cap5) + ')', inp('dm', l.damages, 'type="number" step="0.01" min="0"'))}</div>
      <p class="muted small">أجر الساعة الإضافية = أجر الساعة + 50% من أجر الساعة الأساسي (م107). الغرامة لا تتجاوز أجر 5 أيام في الشهر (م70)، واقتطاع التلفيات كذلك (م91)، ولا يوقَّع جزاء إلا بعد إبلاغ الموظف كتابة والتحقيق معه (م71).</p>
      ${n0(l.carry_in) && has('owner', 'admin', 'hr') ? `<p class="muted small">${esc(tr('مستحق من الشهر السابق'))}: <span class="num">${money(l.carry_in)}</span> <button type="button" class="btn sm" id="cyw">${esc(tr('إعفاء الموظف منه'))}</button></p>` : ''}`,
      { onOk: async f => { await db.rpc('payroll_set_line', { p_run: id, p_emp: l.employee_id, p_ot_hours: +f.ot || 0, p_bonus: +f.b || 0, p_fines: +f.d || 0, p_damages: +f.dm || 0 }); route(); } });
    // 0267: the amount carried from an earlier payroll can be waived (Dr 5200 / Cr 1500)
    if (md && $('#cyw', md)) $('#cyw', md).onclick = () => modal(tr('إعفاء الموظف منه'), field('سبب الإعفاء', '<textarea name="n" rows="2" required></textarea>'),
      { ok: 'إعفاء', onOk: async g => { await db.rpc('payroll_carry_waive', { p_emp: l.employee_id, p_note: g.n || '' }); toast(tr('تم الحفظ')); route(); } });
  };
  bindRows(page, lines, openLine);
  s81Ready(page, run, em);
  phCard(page, run, e => { const l = lines.find(x => x.employee_id === e); if (l) openLine(l); }).catch(() => {});   // 0395: the helper's review
  if ($('#otf', page)) $('#otf', page).onclick = () => busy($('#otf', page), async () => { try { const n = await db.rpc('payroll_ot_fill', { p_run: run.id }); toast(n ? tr('أُضيفت ساعات الإضافي لـ') + ' ' + n + ' ' + tr('موظف') : tr('لا توجد ساعات إضافي معتمدة مسبقا لم تُضف')); route(); } catch (e) { toast(e.message); } });
  if ($('#re', page)) $('#re', page).onclick = () => busy($('#re', page), async () => { await db.rpc('payroll_prepare', { p_company: S.cid, p_year: run.year, p_month: run.month, p_pay_date: run.pay_date, p_group: run.group_id || null }); route(); });
  if ($('#sg', page)) $('#sg', page).onclick = () => busy($('#sg', page), async () => { try { if (!await phSign(run)) return; await db.rpc('payroll_sign', { p_run: id }); toast(tr('تم الاعتماد')); route(); } catch (e) { toast(e.message); } });
  if ($('#rt', page)) $('#rt', page).onclick = () => modal(tr('إرجاع المسير للتعديل'), field('سبب الإرجاع', '<textarea name="n" rows="3"></textarea>') + `<p class="muted small">${esc(tr('تُلغى الاعتمادات السابقة ويعود المسير لمدير الموارد البشرية.'))}</p>`,
    { ok: 'إرجاع', onOk: async f => { await db.rpc('payroll_return', { p_run: id, p_note: f.n || '' }); toast(tr('أُعيد المسير')); route(); } });
  $('#prn', page).onclick = () => payrollPrint(run, lines, em);
  if ($('#ap', page)) $('#ap', page).onclick = async () => { try { if (!await s81Approve(run, em)) return; await db.rpc('payroll_approve', { p_run: id }); toast('اعتُمد المسير'); if (S.sub && S.sub.status === 'trial' && !S.sub.payroll_proven_on) { await loadContext(); shell(); } route(); } catch (e) { toast(e.message); } };
  if ($('#pd', page)) $('#pd', page).onclick = () => s81Cash(modal('تسجيل صرف الرواتب', field('من حساب', `<select name="acc">${opt('1120', 'البنك')}${opt('1110', 'الصندوق')}</select>`) + (new Date(Date.UTC(run.year, run.month, 0)).toISOString().slice(0, 10) > today() ? `<p class="small muted">${esc(tr('مصروف الرواتب يُقيّد بتاريخ آخر الشهر. إذا سجلت الصرف اليوم فالقوائم المالية قبل ذلك اليوم تعرض ما دُفع ولا تعرض المصروف بعد.'))}</p>` : ''), { ok: 'تسجيل', onOk: async f => { await db.rpc('payroll_mark_paid', { p_run: id, p_account: f.acc }); toast('سُجل الصرف'); route(); } }), sum('net'), HS81.noIban(lines, em), em);
  if ($('#wps', page)) $('#wps', page).onclick = () => wpsFile(run, lines, em);
  if (typeof soloPayBtn === 'function') soloPayBtn(page, run, em);   // 0293: the sole owner approves in one step
  if ($('#bkf', page)) $('#bkf', page).onclick = () => bankFile(run, lines, em);
  $('#gos', page).onclick = () => gosiReport(run, em).catch(er => toast(er.message));
}
// Saudi IBAN: SA + 22 digits with a valid ISO 13616 check (mod 97); digits 5–6 are the bank (SARIE codes)
const SA_BANKS = { '05': ['INMA', 'مصرف الإنماء'], '10': ['NCBK', 'البنك الأهلي السعودي'], '15': ['ALBI', 'بنك البلاد'], '20': ['RIBL', 'بنك الرياض'], '30': ['ARNB', 'البنك العربي الوطني'],
  '40': ['SAMB', 'البنك الأهلي السعودي (سامبا سابقا)'], '45': ['SABB', 'البنك السعودي الأول'], '50': ['AAAL', 'البنك السعودي الأول (الأول سابقا)'], '55': ['BSFR', 'البنك السعودي الفرنسي'],
  '60': ['BJAZ', 'بنك الجزيرة'], '65': ['SIBC', 'البنك السعودي للاستثمار'], '80': ['RJHI', 'مصرف الراجحي'] };
const ibanOk = v => { const s = String(v || '').replace(/\s/g, '').toUpperCase(); return /^SA\d{22}$/.test(s) && IMP66.ibanOk(s); };
const nidOk = v => /^[12]\d{9}$/.test(String(v || '')) && IMP66.nidOk(String(v));
const lineOther = l => r2(n0(l.transport) + n0(l.allowances) + n0(l.arrears) + n0(l.overtime) + n0(l.bonus));
const lineDed = l => r2(n0(l.gosi) + n0(l.absence) + n0(l.att_absence) + n0(l.late_deduction) + n0(l.sick_deduction) + n0(l.deductions) + n0(l.penalty_fine) + n0(l.damages) + n0(l.advance) + n0(l.leave_paid) + n0(l.housing_paid) + n0(l.carry_in));
// the bank's own salary-upload layout (Al Rajhi «تبادل» and others): the company uploads the bank's sample file once and maps
// its columns; every payroll then exports in exactly that layout (0119)
const BANK_F = { '': '— فارغ —', national_id: 'رقم الهوية / الإقامة', name: 'اسم الموظف', name_en: 'اسم الموظف بالإنجليزي', emp_no: 'الرقم الوظيفي', iban: 'الآيبان', account: 'رقم الحساب (من الآيبان)',
  bank_code: 'رمز البنك', basic: 'الراتب الأساسي', housing: 'بدل السكن', other: 'الدخل الآخر', deductions: 'الاستقطاعات', gross: 'الإجمالي', net: 'صافي الراتب', month: 'الشهر (YYYY-MM)', pay_date: 'تاريخ الصرف', currency: 'العملة (SAR)', remarks: 'البيان' };
const bankGuess = h => { h = String(h || '').toLowerCase();
  return /iban|آيبان|ايبان/.test(h) ? 'iban' : /account|حساب/.test(h) ? 'account' : /national|iqama|هوية|إقامة|اقامة|id ?no|civil/.test(h) ? 'national_id' : /bank|بنك|swift/.test(h) ? 'bank_code'
    : /name|اسم/.test(h) ? (/\ben\b|[_(]en\b|english|إنجليزي/.test(h) ? 'name_en' : 'name') : /basic|أساسي|اساسي/.test(h) ? 'basic' : /hous|سكن/.test(h) ? 'housing' : /other|آخر|اخرى|أخرى|allow/.test(h) ? 'other'
    : /deduct|استقطاع|خصم/.test(h) ? 'deductions' : /net|صافي|amount|المبلغ/.test(h) ? 'net' : /gross|إجمالي|اجمالي/.test(h) ? 'gross' : /emp|وظيفي|staff/.test(h) ? 'emp_no' : /curr|عملة/.test(h) ? 'currency'
    : /month|شهر|period/.test(h) ? 'month' : /date|تاريخ/.test(h) ? 'pay_date' : /remark|desc|بيان|ملاحظ/.test(h) ? 'remarks' : ''; };
// a file layout of an outside party (bank, Mudad, insurer): its sample uploaded once, each column matched with Waad's data (0119, 0305)
function fileTplBox({ title, tpl, fields, guess, need, done, key, extra = '', save }) {
  const d = modal(tr(title), `<p class="small" style="margin-top:0">${esc(tr('ارفع النموذج كما نزّلته من الجهة مرة واحدة، وطابق كل عمود مع بيانات وعد. بعدها يصدر الملف بالترتيب نفسه دائما.'))}</p>${extra}
      <label class="btn" style="margin:0">${esc(tr('اختيار النموذج (Excel أو CSV)'))}<input type="file" id="bkt" accept=".xlsx,.csv" hidden></label>${tpl && key ? ` <button type="button" class="btn sm danger" id="bkx">${esc(tr('حذف القالب'))}</button>` : ''}<div id="bkm" style="margin-top:10px"></div>`, { wide: true });
  const put = save || (t => db.rpc('file_tpl_set', { p_company: S.cid, p_key: key, p_tpl: t }).then(() => { const f = S.company.file_tpls = Object.assign({}, S.company.file_tpls); if (t) f[key] = t; else delete f[key]; }));
  const draw = (headers, map, ext) => { $('#bkm', d).innerHTML = `<div class="tw"><table><thead><tr><th>${esc(tr('عمود النموذج'))}</th><th>${esc(tr('من وعد'))}</th></tr></thead><tbody>${headers.map((h, i) => `<tr><td>${esc(h)}</td><td><select data-bi="${i}">${Object.entries(fields).map(([k, t]) => opt(k, tr(t), map[i] || '')).join('')}</select></td></tr>`).join('')}</tbody></table></div>
      <button type="button" class="btn pri" id="bks" style="margin-top:8px">${esc(tr('حفظ القالب'))}</button>`;
    $('#bks', d).onclick = async () => { const m = headers.map((h, i) => d.querySelector('[data-bi="' + i + '"]').value), ok = need(m); if (ok !== true) { toast(ok); return; }
      try { await put({ headers, map: m, ext }, d); d.close(); toast(tr('تم الحفظ')); done(); } catch (e) { toast(e.message); } }; };
  if (tpl) draw(tpl.headers, tpl.map, tpl.ext);
  if ($('#bkx', d)) $('#bkx', d).onclick = async () => { try { await put(null, d); d.close(); done(); } catch (e) { toast(e.message); } };
  $('#bkt', d).onchange = async ev => { const file = ev.target.files[0]; if (!file) return; try { const sf = await readSheetFile(file); const headers = sf.hdr.map(h => String(h == null ? '' : h).trim());
    draw(headers, headers.map(guess), /\.csv$/i.test(file.name) ? 'csv' : 'xlsx'); } catch (e) { toast(e.message); } };
  return d;
}
const fileTplBlob = (t, rows) => t.ext === 'csv' ? new Blob(['\ufeff' + [t.headers, ...rows].map(r => r.map(v => typeof v === 'number' ? v.toFixed(2) : '"' + String(csvSafe(v)).replace(/"/g, '""') + '"').join(',')).join('\r\n')], { type: 'text/csv;charset=utf-8' }) : templateXlsx([t.headers, ...rows]);
function fileTplDownload(t, rows, name) { const a = document.createElement('a'); a.href = URL.createObjectURL(fileTplBlob(t, rows)); a.download = name + (t.ext === 'csv' ? '.csv' : '.xlsx'); a.click(); }
const estabs = async () => cache.estabs || (cache.estabs = await db.get('establishments', { company_id: 'eq.' + S.cid, order: 'name' }).catch(() => []));
// one payroll line in the names of a salary file
function payCell(k, l, e, run) {
  const ym = run.year + '-' + String(run.month).padStart(2, '0'), iban = String(e.iban || '').replace(/\s/g, '').toUpperCase(), bank = SA_BANKS[iban.slice(4, 6)];
  return { national_id: e.national_id || '', name: e.full_name || '', name_en: e.full_name_en || e.full_name || '', emp_no: e.emp_no || '', iban, account: iban.slice(6).replace(/^0+/, ''), bank_code: bank ? bank[0] : '',
    basic: r2(l.basic), housing: r2(l.housing), other: lineOther(l), deductions: lineDed(l), gross: r2(n0(l.basic) + n0(l.housing) + lineOther(l)), net: r2(l.net), month: ym, pay_date: run.pay_date || '', currency: 'SAR',
    remarks: tr('رواتب') + ' ' + ym, mol_no: l._mol || '', '': '' }[k];
}
async function bankFile(run, lines, em) {
  if (fpFileStop('iban', 'id', 'pay')) return;
  accessNote('bank_file', { ref: run.id, label: 'ملف البنك ' + run.month + '/' + run.year });
  const co = S.company || {}, tpls = () => (co.file_tpls || {}).banks || (co.bank_file ? [co.bank_file] : []), again = () => bankFile(run, lines, em);
  const saveAll = list => db.rpc('file_tpl_set', { p_company: S.cid, p_key: 'banks', p_tpl: list }).then(() => { co.file_tpls = Object.assign({}, co.file_tpls, { banks: list }); });
  const setup = i => { const t = tpls()[i], used = new Set(tpls().flatMap((x, j) => j === i ? [] : x.codes || []));
    fileTplBox({ title: 'ملف البنك', tpl: t, fields: BANK_F, guess: bankGuess, done: again,
      need: m => m.includes('net') && (m.includes('iban') || m.includes('account')) || tr('طابق عمود صافي الراتب وعمود الآيبان أو رقم الحساب على الأقل'),
      extra: `<div class="fg">${field('اسم البنك', inp('bk', t && t.bank || '', 'maxlength="60" placeholder="' + esc(tr('مصرف الراجحي، تبادل')) + '"'))}</div>
        <details${t && (t.codes || []).length ? ' open' : ''}><summary class="small">${esc(tr('حسابات الموظفين التي تُصرف من هذا البنك (اتركها فارغة لكل البنوك الباقية)'))}</summary><div class="row" style="gap:10px;flex-wrap:wrap;margin:8px 0">${Object.entries(SA_BANKS).map(([k, [, n]]) => `<label class="row small" style="gap:4px"><input type="checkbox" data-bc="${k}" style="width:auto"${t && (t.codes || []).includes(k) ? ' checked' : ''}${used.has(k) ? ' disabled' : ''}> ${esc(tr(n))}</label>`).join('')}</div></details>`,
      save: async (nt, d) => { const list = tpls().slice(), x = Object.assign(nt, { bank: d.querySelector('[name=bk]').value.trim(), codes: $$('[data-bc]:checked', d).map(c => c.dataset.bc) });
        if (!x.codes.length && list.some((y, j) => j !== i && !(y.codes || []).length)) throw new Error(tr('يوجد قالب آخر لكل البنوك الباقية: حدد بنوك هذا القالب'));
        if (i == null) list.push(x); else list[i] = x; await saveAll(list); } }); };
  if (!tpls().length) return setup(null);
  const ym = run.year + '-' + String(run.month).padStart(2, '0'), nib = HS81.noIban(lines, em), groups = HRC.bankSplit(lines.filter(l => n0(l.net) > 0 && !nib.includes(l)).map(l => ({ bank: String((em[l.employee_id] || {}).iban || '').replace(/\s/g, '').slice(4, 6), net: n0(l.net), l })), tpls());
  const noEn = tpls().some(x => (x.map || []).includes('name_en')) ? lines.filter(l => n0(l.net) > 0 && !(em[l.employee_id] || {}).full_name_en) : [];
  const d = modal(tr('ملف البنك'), `${nib.length ? `<div class="err" id="nib">${esc(tr('بلا آيبان، فلا يدخلون الملف. اصرف لهم بطريقة أخرى أو أكمل آيبانهم'))}: <b class="num">${nib.length}</b> · <span class="num">${money(nib.reduce((a, l) => a + n0(l.net), 0))}</span> · ${nib.slice(0, 10).map(l => esc(uT((em[l.employee_id] || {}).full_name) || '')).join('، ')}</div>` : ''}${groups.length ? groups.map((g, k) => g.tpl ? `<div class="card" style="margin:0 0 10px;padding:12px"><p style="margin-top:0">${esc(g.tpl.bank || tr('البنك'))}: <b class="num">${g.rows.length}</b> ${esc(tr('موظف'))} · ${esc(tr('الإجمالي'))} <b class="num">${money(g.total)}</b></p>
        <div class="row"><a class="btn pri"${k ? '' : ' id="bkd"'} data-bkd="${k}" download="${esc('salaries-' + ym + '-' + (g.tpl.bank || 'bank').replace(/[^\w\u0600-\u06FF-]+/g, '_'))}.${g.tpl.ext === 'csv' ? 'csv' : 'xlsx'}">${esc(tr('تنزيل الملف'))}</a><button type="button" class="btn"${k ? '' : ' id="bkc"'} data-bkc="${g.i}">${esc(tr('تعديل قالب البنك'))}</button>${tpls().length > 1 ? `<button type="button" class="btn sm danger" data-bkr="${g.i}">${esc(tr('حذف القالب'))}</button>` : ''}</div></div>`
      : `<div class="err">${esc(tr('موظفون لا يشملهم أي قالب بنك'))}: <b class="num">${g.rows.length}</b> · ${g.rows.slice(0, 10).map(r => esc(uT((em[r.l.employee_id] || {}).full_name) || '')).join('، ')}</div>`).join('') : `<p class="muted">${esc(tr('لا يوجد صافي للصرف'))}</p>`}${noEn.length ? `<div class="err" id="nen">${esc(tr('بلا اسم بالإنجليزية يطلبه البنك وكُتب اسمهم بالعربي'))}: <b class="num">${noEn.length}</b> · ${noEn.slice(0, 10).map(l => esc(uT((em[l.employee_id] || {}).full_name) || '')).join('، ')}</div>` : ''}
    <button type="button" class="btn sm" id="bkn">+ ${esc(tr('قالب لبنك آخر'))}</button>
    <p class="muted small">${esc(tr('راجع الملف قبل رفعه في بوابة البنك، والمسؤولية في صحة البيانات على المنشأة.'))}</p>`);
  $$('[data-bkd]', d).forEach(a => { const g = groups[+a.dataset.bkd]; a.href = URL.createObjectURL(fileTplBlob(g.tpl, g.rows.map(r => g.tpl.map.map(k => payCell(k, r.l, em[r.l.employee_id] || {}, run))))); });
  $$('[data-bkc]', d).forEach(b => b.onclick = () => { d.close(); setup(+b.dataset.bkc); });
  $$('[data-bkr]', d).forEach(b => b.onclick = async () => { try { await saveAll(tpls().filter((x, j) => j !== +b.dataset.bkr)); d.close(); again(); } catch (e) { toast(e.message); } });
  $('#bkn', d).onclick = () => { d.close(); setup(null); };
}
// the Mudad file: checked line by line, one file per establishment, in the company's own Mudad template when it uploaded one (0305)
async function wpsFile(run, lines, em) {
  if (fpFileStop('iban', 'id', 'pay')) return;
  accessNote('bank_file', { ref: 'wps:' + run.id, label: 'ملف حماية الأجور ' + run.month + '/' + run.year });
  const en = LANG === 'en', es = await estabs(), esm = Object.fromEntries(es.map(x => [x.id, x])), ids = {}, ibs = {};
  lines.forEach(l => { const e = em[l.employee_id] || {}; if (e.national_id) ids[e.national_id] = (ids[e.national_id] || 0) + 1; const i = String(e.iban || '').replace(/\s/g, '').toUpperCase(); if (i) ibs[i] = (ibs[i] || 0) + 1; });
  const rows = lines.map(l => { const e = em[l.employee_id] || {}, iban = String(e.iban || '').replace(/\s/g, '').toUpperCase(), bank = SA_BANKS[iban.slice(4, 6)], probs = [], nid = e.national_id || '';
    if (!/^[12]\d{9}$/.test(nid)) probs.push(tr('رقم الهوية/الإقامة مفقود أو غير صحيح'));
    else { if (!nidOk(nid)) probs.push(tr('رقم الهوية/الإقامة لا يجتاز رقم التحقق')); if ((nid[0] === '1') !== !!e.is_saudi) probs.push(tr('رقم الهوية لا يطابق الجنسية: السعودي يبدأ بـ 1 وغيره بـ 2')); if (ids[nid] > 1) probs.push(tr('رقم الهوية مكرر لموظفين')); }
    if (!iban) probs.push(tr('لا يوجد آيبان')); else if (!ibanOk(iban)) probs.push(tr('الآيبان غير صحيح (رقم التحقق لا يطابق)')); else if (!bank) probs.push(tr('البنك غير معروف من الآيبان، أكمل رمزه يدويا')); else if (ibs[iban] > 1) probs.push(tr('الآيبان مكرر لموظفين'));
    if (n0(l.net) < 0) probs.push(tr('الصافي سالب'));
    if (es.length && !esm[e.establishment_id]) probs.push(tr('غير مرتبط بمنشأة في مدد'));
    if (Math.abs(r2(n0(l.basic) + n0(l.housing) + lineOther(l) - lineDed(l)) - r2(l.net)) > 0.01) probs.push(tr('الصافي لا يساوي الأساسي + السكن + الأخرى − الاستقطاعات'));
    return { l: Object.assign({}, l, { _mol: (esm[e.establishment_id] || {}).mol_no }), e, iban, bank, probs, est: esm[e.establishment_id] ? e.establishment_id : null }; });
  const bad = rows.filter(x => x.probs.length), total = rows.reduce((a, x) => a + n0(x.l.net), 0), tpl = ((S.company || {}).file_tpls || {}).wps;
  const std = ['national_id', en ? 'name_en' : 'name', 'bank_code', 'iban', 'basic', 'housing', 'other', 'deductions', 'net'];
  const T = tpl || { headers: en ? ['National ID / Iqama', 'Employee name', 'Bank code', 'IBAN', 'Basic salary', 'Housing allowance', 'Other earnings', 'Deductions', 'Net salary']
    : ['رقم الهوية / الإقامة', 'اسم الموظف', 'رمز البنك', 'رقم الآيبان', 'الراتب الأساسي', 'بدل السكن', 'الدخل الآخر', 'الاستقطاعات', 'صافي الراتب'], map: std };
  const ym = run.year + '-' + String(run.month).padStart(2, '0'), groups = es.length ? HRC.estSplit(rows) : [{ est: null, rows }];
  const urls = groups.map(g => { const data = g.rows.map(x => T.map.map(k => payCell(k, x.l, x.e, run))); return ['xlsx', 'csv'].map(ext => URL.createObjectURL(fileTplBlob({ headers: T.headers, ext }, data))); });
  const nm = g => 'mudad-wps-' + ym + (g.est ? '-' + String(esm[g.est].mol_no).replace(/[^\w-]+/g, '_') : es.length ? '-none' : '');
  const d = modal('ملف حماية الأجور (مدد)', `<p class="small">${esc(tr('الحقول المعتمدة في نظام حماية الأجور: الهوية، الاسم، البنك، الآيبان، الأساسي، السكن، الدخل الآخر، الاستقطاعات، الصافي.'))} <span class="muted">${esc(tr('الدخل الآخر = النقل والبدلات والمستحقات السابقة والإضافي والمكافآت. الاستقطاعات تشمل حصة الموظف في التأمينات.'))}</span></p>
    <div class="row" style="gap:16px;margin:8px 0"><span>${esc(tr('عدد الموظفين'))}: <b class="num">${rows.length}</b></span><span>${esc(tr('إجمالي الصافي'))}: <b class="num">${money(total)}</b></span></div>
    ${bad.length ? `<div class="err">${esc(tr('يحتاج تصحيحا قبل الرفع'))}: <span class="num">${bad.length}</span></div><div class="tw" style="max-height:220px;overflow:auto"><table><tbody>${bad.map(x => `<tr><td>${esc(uT(x.e.full_name) || '')} <span class="muted num">${esc(x.e.emp_no || '')}</span></td><td class="small">${x.probs.map(esc).join('<br>')}</td></tr>`).join('')}</tbody></table></div>`
      : `<div class="note">${esc(tr('كل السطور سليمة: الهوية والآيبان ورقم التحقق ومطابقة الصافي.'))}</div>`}
    ${groups.map((g, k) => `${es.length ? `<p style="margin:12px 0 4px"><b data-nt>${esc(g.est ? esm[g.est].name + ' · ' + esm[g.est].mol_no : tr('بلا منشأة'))}</b> · <span class="num">${g.rows.length}</span> ${esc(tr('موظف'))} · <span class="num">${money(g.rows.reduce((a, x) => a + n0(x.l.net), 0))}</span></p>` : ''}<div class="row" style="margin-top:10px"><a class="btn pri"${k ? '' : ' id="wx"'} download="${nm(g)}.xlsx" href="${urls[k][0]}">${esc(tr('تنزيل Excel'))}</a><a class="btn" download="${nm(g)}.csv" href="${urls[k][1]}">${esc(tr('تنزيل CSV'))}</a></div>`).join('')}
    <p class="muted small">${esc(tr(tpl ? 'الملف بترتيب قالب مدد الذي رفعته منشأتك.' : 'ترتيب الأعمدة في قالب مدد قد يختلف حسب البنك وإصدار المنصة؛ قارن مع القالب المنزّل من حسابك في مدد قبل الرفع.'))} <button type="button" class="btn sm" id="wpt">${esc(tr(tpl ? 'تعديل قالب مدد' : 'رفع قالب مدد'))}</button>${isHR() ? ` <a class="btn sm" href="#/estabs" data-ia="dlgx">${esc(tr('منشآت مدد'))}</a>` : ''}</p>`);
  $('#wpt', d).onclick = () => { d.close(); fileTplBox({ title: 'قالب مدد', key: 'wps', tpl, fields: Object.assign({}, BANK_F, { mol_no: 'رقم المنشأة (مدد)' }), guess: h => /establish|منشأة|molsa|mol/i.test(h) ? 'mol_no' : bankGuess(h),
    need: m => m.includes('net') && m.includes('national_id') && m.includes('iban') || tr('طابق أعمدة الهوية والآيبان وصافي الراتب على الأقل'), done: () => wpsFile(run, lines, em) }); };
  return d;
}
async function gosiReport(run, em) {
  accessNote('report', { ref: 'gosi:' + run.id, label: 'تقرير التأمينات ' + run.month + '/' + run.year });
  const rows = (await db.rpc('gosi_report', { p_run: run.id })).sort((a, b) => String((em[a.employee_id] || {}).emp_no).localeCompare(String((em[b.employee_id] || {}).emp_no))), daily = Object.values(em).some(e => e.pay_basis === 'daily' && !e.end_date);
  const st = { new: ['مشترك جديد، سجّله في التأمينات', 'info'], left: ['انتهت خدمته، استبعده من التأمينات', 'wait'], settled: ['انتهت خدمته وأجره في مخالصته، استبعده من التأمينات', 'wait'] };
  const chg = x => x.prev_base != null && r2(x.prev_base) !== r2(x.base);
  const sum = k => rows.reduce((a, x) => a + n0(x[k]), 0), todo = rows.filter(x => x.status || chg(x));
  const body = `<div id="gsr"><p class="small muted">${esc(tr('الأجر الخاضع للاشتراك = الأساسي + السكن (حد أدنى 1,500 وأعلى 45,000). غير السعودي: 2% أخطار مهنية على المنشأة فقط، وحده الأدنى 400 ريال (لائحة التسجيل والاشتراكات م19).'))}${(S.company || {}).gosi_inkind_months != null ? ' ' + esc(tr('السكن العيني يدخل بعدد الأشهر الذي أدخلته المنشأة (للتحقق)')) + ' <a href="#/inkind">' + esc(tr('السكن العيني والتأمينات')) + '</a>.' : ''} <a href="https://awareness.gosi.gov.sa/journey3.html" target="_blank" rel="noopener">${esc(tr('مصدر النسب: المنصة التوعوية للتأمينات الاجتماعية'))}</a>. ${esc(tr('الاشتراك بعدد أيام العمل في الشهر (الشهري ÷ 30 × الأيام) للمنضم والمغادر.'))}${daily ? ' ' + esc(tr('عمال اليومية ليسوا في هذه القائمة ولا في مجموعها.')) : ''}</p>
    <div class="grid" style="margin:8px 0"><div class="card kpi"><div class="muted small">${esc(tr('حصة الموظفين'))}</div><div class="v num">${money(sum('employee_share'))}</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('حصة المنشأة'))}</div><div class="v num">${money(sum('employer_share'))}</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('الإجمالي المستحق للتأمينات'))}</div><div class="v num">${money(sum('employee_share') + sum('employer_share'))}</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('يحتاج تحديثا في التأمينات'))}</div><div class="v num ${todo.length ? 'bad' : ''}">${todo.length}</div></div></div>
    ${tbl([{ t: 'الموظف', h: x => esc(uT((em[x.employee_id] || {}).full_name) || '') + ` <span class="muted num small">${esc((em[x.employee_id] || {}).national_id || '')}</span>` },
      { t: 'الجنسية', h: x => x.is_saudi ? esc(tr('سعودي')) + (x.new_regime ? ' <span class="badge">' + esc(tr('النظام الجديد')) + '</span>' : '') : esc(tr('غير سعودي')) },
      { t: 'الأجر الخاضع', r: 1, h: x => money(x.base) + ((em[x.employee_id] || {}).housing_in_kind ? ` <span class="badge info">${esc(tr('سكن عيني'))}</span>` : '') + (chg(x) ? ` <span class="small muted">(${esc(tr('كان'))} ${money(x.prev_base)})</span>` : '') },
      { t: 'حصة الموظف', r: 1, h: x => money(x.employee_share) }, { t: 'حصة المنشأة', r: 1, h: x => money(x.employer_share) },
      { t: 'الإجراء', h: x => x.status ? `<span class="badge ${st[x.status][1]}">${esc(tr(st[x.status][0]))}</span>` : chg(x) ? `<span class="badge bad">${esc(tr('تغيّر الأجر، حدّثه في التأمينات'))}</span>` : '' }], rows, { empty: 'لا توجد بيانات' })}</div>
    <div class="row" style="margin:12px 0 16px"><button type="button" class="btn" id="gsp">طباعة</button></div>`;
  const d = modal(tr('تقرير التأمينات الاجتماعية') + ' ' + run.month + '/' + run.year, body, { wide: true });
  $('#gsp', d).onclick = () => printBlock($('#gsr', d), tr('تقرير التأمينات الاجتماعية') + ' ' + run.month + '/' + run.year);
}

/* ===== end of service ===== */
// EOS_REASONS, the reasons of leaving: core.js (the archive of former employees names them too)
// 0369: the reason is chosen, never assumed; «marriage or birth» (Art. 87) is offered to women only and asks which of the two and its date. The server checks all of it (eos_rule)
const eosOpts = (sel, gender) => `<option value="">${esc(tr('اختر السبب'))}</option>` + Object.entries(EOS_REASONS).filter(([k]) => k !== 'resignw' || gender !== 'm' || sel === k).map(([k, t]) => opt(k, tr(t), sel)).join('');
const eosEvent = () => `<div data-ev hidden>${field('ما الذي حدث؟ (م87)', `<select name="ev"><option value="">—</option>${opt('marriage', tr('عقد زواجها'))}${opt('birth', tr('الوضع'))}</select>`)}</div><div data-ev hidden>${field('تاريخ عقد الزواج أو الوضع', '<input type="date" name="evd">')}</div>`;
function eosReason(root, sel, genderOf) { const evs = () => $$('[data-ev]', root).forEach(x => x.hidden = sel.value !== 'resignw'); sel.addEventListener('change', evs); evs();
  return () => { const v = sel.value, g = genderOf(); sel.innerHTML = eosOpts(v === 'resignw' && g === 'm' ? '' : v, g); evs(); }; }
VIEWS['#/eos'] = async (page, arg, q) => {
  accessNote('report', { ref: 'eos', label: 'مكافأة نهاية الخدمة' });
  const em = await employeesMap();
  page.innerHTML = `<div class="head"><div><h1>مكافأة نهاية الخدمة والمخالصة</h1><div class="muted">المواد 77 و84 إلى 88 و111 و116 من نظام العمل</div></div></div><div class="card"><form id="ef" class="fg" novalidate>
    ${field('الموظف', `<select name="e"><option value="">— إدخال يدوي —</option>${Object.values(em).map(e => opt(e.id, uT(e.full_name) + ' (' + e.emp_no + ')')).join('')}</select>`)}
    <div data-m="manual">${field('الأجر الفعلي الشهري', inp('w', '', 'type="number" step="0.01" min="0"'))}</div><div data-m="manual">${field('تاريخ المباشرة', '<input type="date" name="s">')}</div>
    ${field('آخر يوم عمل', `<input type="date" name="t" value="${today()}">`)}
    ${field('سبب انتهاء العلاقة', `<select name="r">${eosOpts('')}</select>`)}${eosEvent()}
    <div data-m="manual">${field('أيام إجازة غير مستخدمة', inp('l', '0', 'type="number" min="0" step="0.5"'))}</div>
    <div data-m="emp">${field('نهاية العقد محدد المدة (إن وجد)', '<input type="date" name="ce">')}</div>
    <div data-m="emp">${field('تاريخ الإشعار الكتابي بالإنهاء (م75)', '<input type="date" name="nd">')}<label class="row small" style="gap:6px"><input type="checkbox" name="nn" style="width:auto"> ${esc(tr('لم يُعطَ إشعار مكتوب'))}</label></div>
    <div class="wide"><button class="btn pri" id="eb">احسب</button>${has('owner', 'admin') ? ` <button type="button" class="btn sm" id="ecm">${esc(tr('العمولات في أجر المكافأة'))}</button>` : ''} <a class="btn sm" href="#/dues">${esc(tr('مستحقات نهاية الخدمة'))}</a></div></form><div id="er"></div></div>`;
  new MutationObserver(() => { const x = $('#er .tw', page); if (x) x.scrollIntoView({ behavior: 'smooth', block: 'start' }); }).observe($('#er', page), { childList: true });
  $('#ef', page).insertAdjacentHTML('beforeend', '<input type="hidden" name="nw">');   // 0370: who let go of the notice (eosDraft)
  const f = $('#ef', page);
  const mode = () => { const m = f.e.value ? 'emp' : 'manual'; $$('[data-m]', page).forEach(d => d.hidden = d.dataset.m !== m); };
  const reasons = eosReason(f, f.r, () => (em[f.e.value] || {}).gender);
  f.addEventListener('change', () => { f.nw.value = ''; });
  f.e.onchange = () => { mode(); const x = em[f.e.value]; f.r.value = ''; f.ev.value = ''; f.evd.value = ''; if (x && x.end_date) { f.t.value = x.end_date; if (x.end_reason && EOS_REASONS[x.end_reason]) f.r.value = x.end_reason; } reasons(); }; mode();
  const evOf = v => v.r === 'resignw' ? { p_event: blank(v.ev), p_event_on: blank(v.evd) } : {};
  const row = (t, v) => `<tr><td>${t}</td><td class="r num">${v}</td></tr>`;
  if (q && q.get('e') && em[q.get('e')]) { f.e.value = q.get('e'); f.e.onchange(); setTimeout(() => f.requestSubmit(), 0); }
  if ($('#ecm', page)) $('#ecm', page).onclick = () => { const c = S.company || {}; modal(tr('العمولات في أجر المكافأة'), `<p class="small" style="margin-top:0">${esc(tr('العمولة جزء من الأجر الفعلي (م2)، وتدخل في أجر المكافأة إلا إذا اتُّفق مع العامل على استبعادها (م86).'))}</p><div class="fg">${field('العمولات', `<select name="m">${opt('include', tr('تدخل في أجر المكافأة'), c.eos_commission)}${opt('exclude', tr('مستبعدة باتفاق في العقد (م86)'), c.eos_commission)}</select>`)}
      ${field('المتوسط على آخر كم شهر (للتحقق)', inp('n', c.eos_commission_months || 12, 'type="number" min="1" max="24" required'))}</div><p class="small muted">${esc(tr('لا يحدد النظام مدة المتوسط لمن أجره أساسي وعمولة، فاختر ما تعتمده منشأتك وراجعه مع مختص.'))}</p>`,
    { onOk: async g => { await db.rpc('eos_commission_set', { p_company: S.cid, p_mode: g.m, p_months: +g.n }); Object.assign(S.company, { eos_commission: g.m, eos_commission_months: +g.n }); toast(tr('تم الحفظ')); } }); };
  f.onsubmit = async ev => { ev.preventDefault(); const v = formData(f);
    if (!v.r) return showErr($('#er', page), tr('اختر سبب انتهاء العلاقة'));
    if (v.nn) v.nd = v.t;   // 0337: no written notice = notice on the last day (the whole period is due, Art. 76)
    try {
      if (v.e) {
        if (await eosFixed(page, v, em)) return;   // 0370: an approved settlement is shown as approved
        const x = await db.rpc('settlement_calc', Object.assign({ p_emp: v.e, p_end: v.t, p_reason: v.r, p_contract_end: blank(v.ce), p_notice_on: blank(v.nd), ...eosWaive(v) }, evOf(v))), L = x.last || {}, N = x.notice || {}, tk = x.tickets;
        const clr = await db.rpc('clearance_status', { p_emp: v.e }).catch(() => []), open = clr.filter(r => !r.ok && r.step !== 'advance');
        const [fs] = await db.get('final_settlements', { employee_id: 'eq.' + v.e, status: 'neq.cancelled' }).catch(() => []);
        const e = em[v.e], due = x.due_on, grand = n0(x.grand), nd = N.auto && !N.accepted ? `<div class="note info" style="margin-top:10px">${esc(tr('تاريخ الإشعار مأخوذ من طلب الاستقالة في وعد'))}: <span class="num">${esc(N.on || '')}</span></div>` : N.required && N.given == null ? `<div class="note" style="margin-top:10px">${esc(tr('العقد غير محدد المدة ومهلة الإشعار'))} <b class="num">${N.required}</b> ${esc(tr('يوما (م75). اكتب تاريخ الإشعار ليُحسب مقابل المهلة إن لم تُراعَ (م76). الاستقالة المقبولة قبل تمام المهلة لا يلزم عنها مقابل.'))}</div>` : '';
        $('#er', page).innerHTML = `<div class="tw" style="margin-top:14px"><table><tbody>${row('الأجر الأخير', money(x.wage))}${n0(x.commission) ? row(tr('منه متوسط العمولات الشهري') + (n0(x.award_wage) !== n0(x.wage) ? ' (' + tr('مستبعد من المكافأة بالاتفاق، م86') + ')' : ' (' + tr('م2') + ')'), money(x.commission)) : ''}${row('مدة الخدمة', (+x.years).toFixed(2) + ' سنة (' + x.service_days + ' يوم)')}${+x.excluded_days ? row('مستبعد: إجازات بدون أجر تجاوزت 20 يوما (م116)', x.excluded_days + ' يوم') : ''}
          ${row('المكافأة الكاملة (م84)', money(x.full_award))}${row('النسبة المستحقة', Math.round(x.fraction * 100) + '%')}${row('رصيد الإجازة السنوية (م111)', (+x.leave_days).toFixed(2) + ' يوم')}
          ${L.covered ? row(tr('أجر أيام الشهر الأخير'), esc(tr('دخل في مسير الشهر المعتمد'))) : ''}${tk && tk.amount == null ? row(tr('تذاكر سفر مستحقة لم تُستخدم، حسب العقد') + ' (' + tk.n + ' × ' + n0(tk.persons) + ')', tr('حدد قيمة التذكرة في ملف الموظف')) : ''}
          ${HT75.settleRows(x).map(([t, v, q, u]) => row(esc(tr(t)) + (q ? ` <span class="muted small">(<span class="num">${r2(q)}</span> ${esc(tr(u))})</span>` : ''), (v < 0 ? '−' : '') + money(Math.abs(v)))).join('')}</tbody>
          <tfoot><tr><td>الإجمالي</td><td class="r num">${money(grand)}</td></tr></tfoot></table></div>${s81Left(x)}${nd}${(x.notes || []).map(t => `<div class="note" style="margin-top:10px">${esc(tr(t))}</div>`).join('')}
          ${open.length ? `<div class="note" style="margin-top:10px">${esc(tr('إخلاء الطرف غير مكتمل'))}: ${open.map(r => esc(tr(CLR_T[r.step]))).join('، ')} · <a href="#/docs/${v.e}">${esc(tr('افتح ملف الموظف'))}</a></div>` : ''}
          ${fs ? `<div class="note" style="margin-top:10px">${esc(tr('المخالصة المحفوظة'))}: <b>${esc(tr({ draft: 'مسودة', approved: 'معتمدة', paid: 'مصروفة' }[fs.status]))}</b> · <span class="num">${money(fs.total)}</span> · <a href="#/dues">${esc(tr('مستحقات نهاية الخدمة'))}</a></div>` : ''}
          <div class="row" style="margin-top:10px">${isHR() && (!fs || fs.status === 'draft') ? `<button type="button" class="btn pri" id="esave">${esc(tr(fs ? 'تحديث المخالصة المحفوظة' : 'حفظ المخالصة'))}</button>` : ''}<button type="button" class="btn" id="eprint">${esc(tr('طباعة المخالصة النهائية'))}</button></div>
          <p class="muted small">يُصرف خلال ${v.r.startsWith('resign') ? 'أسبوعين' : 'أسبوع'} من انتهاء العلاقة، أي حتى ${due} (م88)، ويجوز حسم الديون المستحقة بسبب العمل كرصيد السلف. ${esc(tr('أجر الشهر الأخير على أساس 30 يوما كما في المسير. تقدير استرشادي؛ راجع الحالات الخاصة مع مختص.'))}</p>`;
        if ($('#esave', page)) $('#esave', page).onclick = () => busy($('#esave', page), async () => { try { await db.rpc('settlement_save', Object.assign({ p_emp: v.e, p_end: v.t, p_reason: v.r, p_contract_end: blank(v.ce), p_notice_on: blank(v.nd), ...eosWaive(v) }, evOf(v))); toast(tr('حُفظت المخالصة')); f.requestSubmit(); } catch (er) { toast(er.message); } });
        $('#eprint', page).onclick = () => { const n = document.createElement('div');
          n.innerHTML = `<p>${esc(tr('الموظف'))}: <b>${esc(uT(e.full_name))}</b> · ${esc(tr('الرقم الوظيفي'))} <span class="num">${esc(e.emp_no)}</span></p><p>${esc(tr('آخر يوم عمل'))}: <span class="num">${esc(v.t)}</span> · ${esc(tr(EOS_REASONS[v.r] || ''))}</p>`
            + $('#er .tw', page).outerHTML
            + `<p>${esc(tr('أقر أنا الموقع أدناه باستلامي جميع مستحقاتي المبينة أعلاه، وأنه لا توجد لي أي مطالبات أخرى لدى المنشأة.'))}</p>`
            + `<div class="row" style="justify-content:space-between;margin-top:14mm">${['الموظف: الاسم والتوقيع والتاريخ', 'الموارد البشرية', 'المالية'].map(t => `<div style="min-width:52mm"><div>${esc(tr(t))}</div><div style="border-bottom:1px dotted #777;height:12mm"></div></div>`).join('')}</div>`;
          printBlock(n, tr('مخالصة نهائية')); };
        eosDraft(page, v, x, fs);
        return;
      }
      if (!(+v.w > 0) || !v.s || !v.t) return showErr($('#er', page), 'أكمل الأجر والتواريخ');
      const chk = await db.rpc('eos_rule', { p_reason: v.r, p_end: v.t, f: { event: blank(v.ev), event_on: blank(v.evd), cal: (S.company || {}).contract_calendar || 'g' } }); if (chk.err) return showErr($('#er', page), tr(chk.err));
      const [x] = await db.rpc('eos_calc', { p_wage: +v.w, p_start: v.s, p_end: v.t, p_reason: v.r, p_unused_leave: +v.l || 0, p_cal: (S.company || {}).contract_calendar || 'g' });
      $('#er', page).innerHTML = `<div class="tw" style="margin-top:14px"><table><tbody>${row('مدة الخدمة', (+x.years).toFixed(2) + ' سنة')}${row('المكافأة الكاملة', money(x.full_award))}${row('النسبة المستحقة', Math.round(x.fraction * 100) + '%')}${row('المكافأة المستحقة', money(x.award))}${row('بدل الإجازات', money(x.leave_pay))}</tbody><tfoot><tr><td>الإجمالي</td><td class="r num">${money(x.total)}</td></tr></tfoot></table></div><p class="muted small">تقدير استرشادي؛ اختر الموظف من القائمة لحساب المخالصة كاملة من بياناته.</p>` + (chk.notes || []).map(t => `<div class="note">${esc(tr(t))}</div>`).join('');
    } catch (e) { showErr($('#er', page), e); } };
};

/* ===== users & invitations ===== */
const INVITABLE = () => has('owner') ? ['employee', 'manager', 'hr', 'finance', 'accountant', 'storekeeper', 'itadmin', 'admin'] : has('admin') ? ['employee', 'manager', 'hr', 'finance', 'accountant', 'storekeeper', 'itadmin']
  : has('hr') ? ['employee', 'manager', 'finance', 'accountant', 'storekeeper'] : has('finance') ? ['accountant', 'storekeeper'] : has('itadmin') ? ['employee', 'manager'] : [];   // 0340: the IT manager
const ROLE_DESC = { employee: 'خدماته الذاتية: الطلبات وقسائم الراتب وملفه', manager: 'اعتماد طلبات فريقه ومتابعة حضورهم', hr: 'الموظفون والرواتب والحضور والمستندات وصلاحيات الموظفين',
  finance: 'كل المالية واعتماد المسير والقيود', accountant: 'المالية حسب الصلاحيات المحددة له تحت', storekeeper: 'المخزون والأصناف حسب الصلاحيات المحددة له تحت', admin: 'كل شيء عدا ملكية المنشأة', itadmin: 'المستخدمون والدخول وتقنية المعلومات، دون الرواتب وبيانات الأقسام' };
const ACCESS_TPL = { employee: [['employee'], []], manager: [['employee', 'manager'], []], accountant: [['employee', 'accountant'], ['dash', 'sales', 'price', 'purch', 'je', 'ledger', 'reports', 'vat']],
  storekeeper: [['employee', 'storekeeper'], ['stock', 'stockadj', 'items', 'price']], sales: [['employee', 'accountant'], ['sales', 'mkt', 'items']], purch: [['employee', 'accountant'], ['purch', 'items', 'stock', 'price']],
  marketing: [['employee', 'accountant'], ['mkt']], projects: [['employee', 'accountant'], ['proj']],
  finance: [['employee', 'finance'], []], hr: [['employee', 'hr'], []] };
const ACCESS_TPL_NAME = { employee: 'موظف', manager: 'مدير قسم', accountant: 'محاسب', storekeeper: 'أمين مستودع', sales: 'مندوب / مسؤول مبيعات', purch: 'مسؤول مشتريات', marketing: 'التسويق', projects: 'المشاريع', finance: 'مدير مالي', hr: 'موارد بشرية' };
const rolesOf = m => [m.role, ...(m.extra_roles || [])];
// the quick template a member matches exactly (same roles and same personal permissions), to name his job
const jobOf = (m, perms) => { const r = rolesOf(m).slice().sort().join(','), p = perms.slice().sort().join(',');
  return ['sales', 'purch', 'marketing', 'projects', 'storekeeper'].find(k => ACCESS_TPL[k][0].slice().sort().join(',') === r && ACCESS_TPL[k][1].slice().sort().join(',') === p) || null; };
function accessDialog(m, who, myPerms) {
  const can2 = INVITABLE(), cur = rolesOf(m), order = ['employee', 'manager', 'hr', 'finance', 'accountant', 'storekeeper', 'itadmin', 'admin'];
  const d = modal('صلاحيات ' + who, `<div class="row" style="gap:6px;align-items:center"><span class="small muted">${esc('قالب سريع')}:</span><select id="atpl" style="width:auto"><option value="">—</option>${Object.keys(ACCESS_TPL).filter(k => ACCESS_TPL[k][0].every(r => can2.includes(r) || cur.includes(r))).map(k => opt(k, ACCESS_TPL_NAME[k])).join('')}</select></div>
    <h3 style="margin:12px 0 6px;font-size:15px">${esc('الأدوار (يمكن اختيار أكثر من دور)')}</h3>
    <div class="acc-roles">${order.map(r => { const off = !can2.includes(r) && !cur.includes(r) || (!can2.includes(r) && cur.includes(r));
      return `<label class="acc-r${off ? ' off' : ''}"><input type="checkbox" name="r_${r}" ${cur.includes(r) ? 'checked' : ''} ${off ? 'disabled' : ''}><span><b>${esc(ROLES[r])}</b><br><span class="small muted">${esc(ROLE_DESC[r])}</span></span></label>`; }).join('')}</div>
    <div id="aperms"><h3 style="margin:14px 0 6px;font-size:15px">${esc('صلاحيات المالية والمخزون لهذا الشخص')}</h3><p class="muted small" style="margin:0 0 6px">${esc('هذه قائمته الكاملة: ما تحدده هنا وحده يُطبّق عليه بدل صلاحيات وظيفته، وننبّهك قبل الحفظ إن سقطت صلاحية من وظيفته.')}</p>
      <div class="acc-perms">${Object.entries(FPERMS).map(([p, t]) => `<label class="row small" style="gap:6px"><input type="checkbox" name="p_${p}" ${myPerms.includes(p) ? 'checked' : ''}> ${esc(t)}</label>`).join('')}</div></div>
    <p class="muted small">${esc('المالك له كل الصلاحيات دائما. صلاحيات الموارد البشرية ومدير النظام يمنحها المالك. كل تغيير يُحفظ في سجل التدقيق.')}</p>`, {
    wide: true, ok: 'حفظ الصلاحيات', onOk: async f => {
      const roles = order.filter(r => f['r_' + r]); let perms = Object.keys(FPERMS).filter(p => f['p_' + p]);
      if (!roles.length) throw new Error('اختر صلاحية واحدة على الأقل');
      // 0303: the list shown is the person's whole list. Same as the job's → nothing personal is kept (the job's later changes reach him);
      // different → it replaces the job's list, and the job permissions left out are named before saving
      const jobP = roleDef(roles), same = perms.length === jobP.size && perms.every(p => jobP.has(p)), lost = [...jobP].filter(p => !perms.includes(p));
      if (same && !touched && !myPerms.length) perms = [];
      else if (lost.length && !tpl && !await confirmBox(tr('صلاحيات ستُسحب'), tr('هذه صلاحيات وظيفته ولن تبقى له') + ': ' + lost.map(p => tr(FPERMS[p] || p)).join('، '), tr('حفظ'))) return;
      await db.rpc('set_member_access', { p_company: S.cid, p_user: m.user_id, p_roles: roles, p_perms: perms }); toast('حُفظت الصلاحيات'); route(); } });
  // the job's permissions of the chosen roles (finance_permissions); a person without a personal list sees them ticked
  let FP = [], touched = false, tpl = false; const roleDef = rs => new Set(FP.filter(x => rs.includes(x.role)).map(x => x.perm));
  $$('input[name^=p_]', d).forEach(x => x.addEventListener('change', () => { touched = true; })); $('#atpl', d).addEventListener('change', () => { touched = true; tpl = true; });   // a quick template is a deliberate full list
  db.get('finance_permissions', { company_id: 'eq.' + S.cid, select: 'role,perm' }).then(r => { FP = r || []; const f = $('#mform', d); if (!f || myPerms.length || touched) return;
    const def = roleDef(order.filter(r => f['r_' + r] && f['r_' + r].checked)); Object.keys(FPERMS).forEach(p => { if (f['p_' + p]) f['p_' + p].checked = def.has(p); });
    const n = $('#aperms p', d); if (n) n.textContent = tr('هذه صلاحيات وظيفته الحالية. اتركها كما هي ليبقى تابعا لوظيفته، أو غيّرها لتصبح قائمته الخاصة كاملة.'); }).catch(() => {});
  const sync = () => { const f = $('#mform', d); $('#aperms', d).hidden = ['admin', 'hr', 'finance'].some(r => f['r_' + r] && f['r_' + r].checked);   /* every other job can get personal permissions (0112) */ };
  $$('input[type=checkbox]', d).forEach(x => x.addEventListener('change', sync)); sync();
  $('#atpl', d).onchange = ev => { const t = ACCESS_TPL[ev.target.value]; if (!t) return; const f = $('#mform', d);
    order.forEach(r => { if (!f['r_' + r].disabled) f['r_' + r].checked = t[0].includes(r); }); Object.keys(FPERMS).forEach(p => f['p_' + p].checked = t[1].includes(p)); sync(); };
}
VIEWS['#/users'] = async page => {
  if (!has('owner', 'admin', 'hr', 'itadmin')) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة للمالك والموارد البشرية.'))}</div>`; return; }
  // one round (speed review 2026-12-19: activity, permissions and branches came one after the other after it)
  const [mem0, inv0, em, act0, mpr, br0, sc0] = await Promise.all([db.get('members', { company_id: 'eq.' + S.cid, order: 'created_at' }), db.get('invites', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), employeesMap(),
    db.rpc('members_activity', { p_company: S.cid }).catch(() => []), isHR() ? db.get('member_perms', { company_id: 'eq.' + S.cid }).catch(() => []) : [],
    typeof branchesList === 'function' ? branchesList() : [], brScope()]);
  // limited to branches: only the accounts of the people he sees (the others would be nameless rows, and every button refuses them)
  const seen = x => !sc0.limited || !!(x.employee_id && em[x.employee_id]), mem = mem0.filter(m => m.user_id === S.session.user.id || seen(m)), inv = inv0.filter(seen);
  const mail = {}; inv.forEach(i => { if (i.accepted_by) mail[i.accepted_by] = i.email; }); mail[S.session.user.id] = S.session.user.email;
  const act = {}; act0.forEach(x => { act[x.user_id] = x; if (x.email && !/@staff\.|@admin\.waad\.app$/.test(x.email)) mail[x.user_id] = x.email; });
  const ended = m => m.employee_id && em[m.employee_id] && em[m.employee_id].end_date && em[m.employee_id].end_date < today();
  const stOf = m => ended(m) ? `<span class="badge">${esc(tr('انتهت خدمته'))}</span>` : m.must_change_password ? `<span class="badge wait">${esc(tr('لم يغيّر كلمة المرور المؤقتة'))}</span>`
    : act[m.user_id] && act[m.user_id].last_sign_in_at ? `<span class="badge ok">${esc(tr('نشط'))}</span>` : `<span class="badge wait">${esc(tr('لم يدخل بعد'))}</span>`;
  const pending = inv.filter(i => !i.accepted_at);
  const admin = has('owner', 'admin');
  const mp = {}; mpr.forEach(x => (mp[x.user_id] = mp[x.user_id] || []).push(x.perm));
  // 0340: HR never touches HR, admins or IT managers; the IT manager (without HR) only employees and department managers
  const canAcc = m => (isHR() || has('itadmin')) && m.user_id !== S.session.user.id && m.role !== 'owner' && (has('owner', 'admin') || (isHR() ? !rolesOf(m).some(r => ['hr', 'admin', 'itadmin'].includes(r)) : rolesOf(m).every(r => ['employee', 'manager'].includes(r))));
  const brs = br0.filter(b => b.active);
  page.innerHTML = `<div class="head"><div><h1>المستخدمون والدعوات</h1><div class="muted small">${esc('المالك يملك كل الصلاحيات، ويعيّن الموارد البشرية. الموارد البشرية تحدد صلاحيات كل موظف من زر «الصلاحيات».')}</div></div><button class="btn pri" id="ni">دعوة مستخدم</button></div>
    <h2>الدعوات المعلّقة</h2>${tbl([{ t: 'البريد', h: i => `<span class="num">${esc(i.email)}</span>` }, { t: 'الدور', h: i => esc(ROLES[i.role]) }, { t: 'سجل الموظف', h: i => esc(i.employee_id && em[i.employee_id] ? uT(em[i.employee_id].full_name) : '—') }, { t: 'رمز الدعوة', h: i => `<span class="code">${esc(i.code)}</span>` }, { t: '', h: i => `<button class="btn sm danger" data-rv="${i.id}">سحب</button>` }], pending, { empty: 'لا توجد دعوات معلّقة', onRow: true })}
    <div style="height:18px"></div><h2>المستخدمون</h2>${tbl([{ t: 'البريد / الدخول', h: m => mail[m.user_id] ? `<span class="num">${esc(mail[m.user_id])}</span>` : m.employee_id && em[m.employee_id] ? `<span class="muted small">${esc('بالرقم الوظيفي')}</span> <span class="num">${esc(em[m.employee_id].emp_no)}</span>` : '—' },
      { t: 'الصلاحيات', h: m => { const job = jobOf(m, mp[m.user_id] || []); return job ? `<span class="badge info">${esc(tr(ACCESS_TPL_NAME[job]))}</span>` : rolesOf(m).map(r => `<span class="badge${r === 'owner' ? ' info' : ''}">${esc(ROLES[r] || r)}</span>`).join(' ') + (mp[m.user_id] ? ` <span class="small muted">${mp[m.user_id].length} ${esc('صلاحية مخصصة')}</span>` : ''); } },
      { t: 'سجل الموظف', h: m => esc(m.employee_id && em[m.employee_id] ? uT(em[m.employee_id].full_name) : '—') },
      { t: 'الحالة', h: m => stOf(m) }, { t: 'آخر دخول', h: m => act[m.user_id] && act[m.user_id].last_sign_in_at ? `<span class="num">${esc(saT(act[m.user_id].last_sign_in_at))}</span>` : '—' },
      ...(brs.length ? [{ t: 'الفرع', h: m => `<select data-mbr="${m.user_id}" style="width:auto"><option value="">—</option>${brs.map(b => opt(b.id, b.code + ' · ' + brName(b), m.branch_id)).join('')}</select>`
        + `<div class="small" style="margin-top:4px"><a href="#" data-mbrs="${m.user_id}">${esc(brAll(m) ? tr('يرى كل الفروع') : m.branches && m.branches.length ? tr('مقيّد بـ') + ' ' + m.branches.map(id => (brs.find(b => b.id === id) || {}).code || '?').join('، ') : tr('كل الفروع'))}</a></div>` }] : []),
      { t: '', h: m => (canAcc(m) && !ended(m) ? `<button class="btn sm pri" data-acc="${m.user_id}">${esc('الصلاحيات')}</button> ` : '') + (admin && (m.role !== 'owner' || has('owner')) ? `<button class="btn sm" data-ed="${m.user_id}">تعديل</button>` : '') }], mem)}`;
  bindRows(page, pending, inviteBox);
  if (admin || has('itadmin')) {   // 0201: two-step verification, compulsory for management when the owner says so (0340: the IT manager too; switching it off is the owner's)
    const mf = {}; (await db.rpc('members_mfa', { p_company: S.cid }).catch(() => [])).forEach(x => mf[x.user_id] = x.mfa);
    const mgmt = mem.filter(m => m.user_id in mf), on = mgmt.filter(m => mf[m.user_id]).length, req = !!(S.company && S.company.mfa_required);
    page.insertAdjacentHTML('beforeend', `<div class="card" id="mfac" style="margin-top:18px"><h2>${esc(tr('التحقق بخطوتين للإدارة'))}</h2>
      <p class="small muted">${esc(tr('مع التحقق بخطوتين لا تكفي كلمة المرور وحدها: يُطلب رمز من تطبيق المصادقة في الجوال عند الدخول. عند جعله إلزاميا لا يرى أي مستخدم غير الموظف العادي شيئا حتى يفعّله، ويفتح له وعد خطوات التفعيل أول ما يدخل. الموظفون لا يتأثرون.'))}</p>
      <label class="row small" style="gap:6px;margin:8px 0"><input type="checkbox" id="mfreq" style="width:auto"${req ? ' checked' : ''}${req && !has('owner') ? ' disabled' : ''}> <b>${esc(tr('إلزامي لكل من له صلاحيات غير الموظف'))}</b></label>${req && !has('owner') ? `<p class="small muted">${esc(tr('إلغاء الإلزام للمالك فقط.'))}</p>` : ''}
      <p class="small">${esc(tr('فعّله'))} <b class="num">${on}</b> ${esc(trOf())} <b class="num">${mgmt.length}</b>${mgmt.length > on ? ': ' + esc(tr('لم يفعّله')) + ' ' + mgmt.filter(m => !mf[m.user_id]).map(m => esc(mail[m.user_id] || (m.employee_id && em[m.employee_id] ? uT(em[m.employee_id].full_name) : ROLES[m.role] || m.role))).join('، ') : ''}</p>
      ${on ? `<details class="small"><summary>${esc(tr('ضاع جوال أحدهم؟ إعادة ضبط التحقق بخطوتين'))}</summary><p class="muted">${esc(tr('يُحذف تطبيق المصادقة المربوط بحسابه، فيدخل بكلمة المرور ويفعّله من جديد على جواله الجديد. يُسجَّل ذلك في سجل الوصول.'))}</p>
        ${mgmt.filter(m => mf[m.user_id] && m.user_id !== S.session.user.id).map(m => `<div class="row" style="gap:8px;margin:4px 0"><span>${esc(mail[m.user_id] || (m.employee_id && em[m.employee_id] ? uT(em[m.employee_id].full_name) : ROLES[m.role] || m.role))}</span><button type="button" class="btn sm" data-mfr="${m.user_id}">${esc(tr('إعادة ضبط'))}</button></div>`).join('')}</details>` : ''}</div>`);
    $$('[data-mfr]', page).forEach(b => b.onclick = async () => { if (!await confirmBox(tr('إعادة ضبط التحقق بخطوتين'), tr('سيدخل هذا المستخدم بكلمة المرور وحدها حتى يفعّله من جديد. متأكد؟'))) return;
      try { await db.rpc('member_mfa_reset', { p_company: S.cid, p_user: b.dataset.mfr }); toast(tr('أُعيد الضبط')); route(); } catch (er) { toast(er.message); } });
    $('#mfreq', page).onchange = async e => { const c = e.target;
      try { await db.rpc('mfa_policy_set', { p_company: S.cid, p_on: c.checked }); if (S.company) S.company.mfa_required = c.checked; toast(tr(c.checked ? 'صار التحقق بخطوتين إلزاميا للإدارة' : 'لم يعد إلزاميا')); }
      catch (er) { c.checked = !c.checked; toast(er.message); } };
    // 0210: sign out after idle time, for every user of the company
    const im = S.company && S.company.idle_minutes || '', isc = S.company && S.company.idle_scope || 'all';
    page.insertAdjacentHTML('beforeend', `<div class="card" id="idlec" style="margin-top:18px"><h2>${esc(tr('الخروج التلقائي عند عدم الاستخدام'))}</h2>
      <p class="small muted">${esc(tr('إذا تُرك الجهاز دون استخدام هذه المدة يخرج المستخدم تلقائيا ويدخل من جديد. يبدأ تلقائيا بعد 30 دقيقة لحسابات الإدارة، ولك تغييره أو إيقافه.'))}</p>
      <div class="row" style="gap:8px;flex-wrap:wrap"><select id="idlem" style="width:auto" aria-label="${esc(tr('المدة'))}">${[['', 'لا يخرج تلقائيا'], [15, '15 دقيقة'], [30, '30 دقيقة'], [60, 'ساعة'], [120, 'ساعتان'], [240, '4 ساعات']].map(([v, t]) => opt(v, tr(t), im)).join('')}</select>
      <select id="idles" style="width:auto" aria-label="${esc(tr('يشمل'))}">${opt('mgmt', tr('حسابات الإدارة فقط'), isc)}${opt('all', tr('كل مستخدمي المنشأة'), isc)}</select></div>
      <p class="small muted" style="margin-bottom:0">${esc(tr('«حسابات الإدارة فقط» لا يُخرج شاشة نقطة البيع والمطبخ وشاشة العميل، ولا الجهاز الذي يُفتح بالبصمة أو الوجه، ولا جهازا انقطع عنه الإنترنت.'))}</p></div>`);
    const idSave = async e => { const v = $('#idlem', page).value ? +$('#idlem', page).value : null, sc = $('#idles', page).value;
      try { await db.rpc('idle_policy_set', { p_company: S.cid, p_minutes: v, p_scope: sc }); if (S.company) { Object.assign(S.company, { idle_minutes: v, idle_scope: sc }); idleRule(S.company); } toast(tr(v ? 'تم: يخرج المستخدم تلقائيا بعد المدة' : 'أُلغي الخروج التلقائي')); }
      catch (er) { const c = S.company || {}; $('#idlem', page).value = c.idle_minutes || ''; $('#idles', page).value = c.idle_scope || 'all'; toast(er.message); } };
    $('#idlem', page).onchange = idSave; $('#idles', page).onchange = idSave;
    // 0426: the reason of an edit, kept in the change log
    if (admin) { const er0 = S.company && S.company.edit_reason || 'off';
    page.insertAdjacentHTML('beforeend', `<div class="card" id="whyc" style="margin-top:18px"><h2>${esc(tr('سبب التعديل'))}</h2>
      <p class="small muted">${esc(tr('عند تعديل سجل محفوظ يكتب الموظف سبب تعديله، ويظهر في سجل تغييرات الحقول بجانب القيمة السابقة والجديدة.'))}</p>
      <select id="whym" style="width:auto" aria-label="${esc(tr('سبب التعديل'))}">${[['off', 'لا يُطلب'], ['key', 'للسجلات المهمة'], ['all', 'لكل تعديل في السجلات المحفوظة في سجل التغييرات']].map(([v, t]) => opt(v, tr(t), er0)).join('')}</select>
      <p class="small muted" style="margin-bottom:0">${esc(tr('السجلات المهمة: الموظفون والعقود والبدلات والأصناف وأسعارها والعملاء والموردون والحسابات والأصول والفروع والمستودعات والصلاحيات وبيانات المنشأة. والإلغاء وإعادة الفتح في العمليات الحساسة يُطلب سببهما في كل الأحوال.'))}</p></div>`);
    $('#whym', page).onchange = async e => { try { await db.rpc('edit_reason_set', { p_company: S.cid, p_mode: e.target.value }); if (S.company) S.company.edit_reason = e.target.value; toast(tr('تم الحفظ')); } catch (x) { e.target.value = (S.company || {}).edit_reason || 'off'; toast(x.message); } }; }
    // 0248: team chat in each reader's language (only the message text goes to Microsoft Translator); the company may turn it off
    if (admin) { const ct = !(S.company && S.company.chat_translate === false);
    page.insertAdjacentHTML('beforeend', `<div class="card" style="margin-top:18px"><h2>${esc(tr('ترجمة رسائل المحادثة'))}</h2>
      <p class="small muted">${esc(tr('تُعرض رسالة الزميل بلغة القارئ تلقائيا. يُرسل نص الرسالة فقط إلى خدمة الترجمة من Microsoft، ولا شيء غيره. أطفئها إن كانت سياستكم تمنع ذلك.'))} ${esc(tr('تبدأ مطفأة للمنشآت على باقة «مؤسسات»، ويشغّلها المالك أو مدير النظام عند الحاجة. Microsoft مذكورة في سياسة الخصوصية وحزمة المشتريات جهةً تعالج نص الرسالة.'))}</p>
      <label class="row" style="gap:8px"><input type="checkbox" id="chtr" style="width:auto"${ct ? ' checked' : ''}> <span>${esc(tr('ترجمة رسائل المحادثة'))}</span></label></div>`);
    $('#chtr', page).onchange = async e => { const c = e.target;
      try { await db.rpc('chat_translate_set', { p_company: S.cid, p_on: c.checked }); if (S.company) S.company.chat_translate = c.checked; toast(tr(c.checked ? 'صارت ترجمة المحادثة مفعّلة' : 'أُطفئت ترجمة المحادثة')); }
      catch (er) { c.checked = !c.checked; toast(er.message); } }; }
  }
  $$('[data-rv]', page).forEach(b => b.addEventListener('click', ev => ev.stopPropagation()));
  $('#ni', page).onclick = () => {
    const linked = new Set(mem.map(m => m.employee_id).filter(Boolean));
    modal('دعوة مستخدم', `<div class="fg">${field('البريد الإلكتروني', inp('email', '', 'type="email" dir="ltr" required'))}${field('الدور', `<select name="role">${INVITABLE().map(r => opt(r, ROLES[r])).join('')}</select>`)}
      ${field('ربطه بسجل موظف', `<select name="emp"><option value="">—</option>${Object.values(em).filter(e => !linked.has(e.id)).map(e => opt(e.id, uT(e.full_name) + ' (' + e.emp_no + ')')).join('')}</select>`, 'wide')}</div>
      <p class="muted small">بعد الحفظ يظهر رمز دعوة. أرسله للشخص مع رابط النظام؛ ينشئ حسابا بنفس البريد ثم يُدخل الرمز.</p>`, {
      ok: 'إنشاء الدعوة', onOk: async f => { const id = await db.rpc('invite_member', { p_company: S.cid, p_email: f.email, p_role: f.role, p_employee: blank(f.emp) }); const [i] = await db.get('invites', { id: 'eq.' + id }); route(); setTimeout(() => inviteBox(i), 60); }
    });
  };
  $$('[data-rv]', page).forEach(b => b.onclick = async () => { try { await db.rpc('revoke_invite', { p_id: b.dataset.rv }); route(); } catch (e) { toast(e.message); } });
  $$('[data-acc]', page).forEach(b => b.onclick = () => { const m = mem.find(x => x.user_id === b.dataset.acc);
    accessDialog(m, mail[m.user_id] || (m.employee_id && em[m.employee_id] ? em[m.employee_id].full_name : ''), mp[m.user_id] || []); });
  $$('[data-mbrs]', page).forEach(a => a.onclick = ev => { ev.preventDefault(); const m = mem.find(x => x.user_id === a.dataset.mbrs) || {}, rs = [m.role, ...(m.extra_roles || [])];
    if (rs.includes('owner') || rs.includes('admin')) return toast(tr('المالك ومدير النظام يريان كل الفروع دائما'));
    if (rs.includes('hr') || rs.includes('finance')) return has('owner', 'admin') ? strictBranches(m, brs) : toast(tr('فروع الموارد البشرية والمالية يحددها المالك أو مدير النظام'));   // 0366: choosing the branches here is what limits them
    const cur = new Set(m.branches || []);
    modal(tr('الفروع المسموحة'), `<p class="muted small" style="margin-top:0">${esc(tr('اترك الكل بلا تحديد ليرى كل الفروع. عند التحديد يرى موظفي هذه الفروع ومستنداتها فقط، وسجله هو دائما.'))}</p>
      ${brs.map(b => `<label class="row small" style="gap:6px;margin:6px 0"><input type="checkbox" name="b_${b.id}" style="width:auto"${cur.has(b.id) ? ' checked' : ''}> <b class="num">${esc(b.code)}</b> ${esc(brName(b))}</label>`).join('')}`, {
      onOk: async f => { await db.rpc('member_branches_set', { p_company: S.cid, p_user: m.user_id, p_branches: brs.filter(b => f['b_' + b.id]).map(b => b.id) }); toast(tr('تم الحفظ')); route(); } }); });
  $$('[data-mbr]', page).forEach(x => x.onchange = async () => { try { await db.rpc('member_branch_set', { p_company: S.cid, p_user: x.dataset.mbr, p_branch: blank(x.value) }); toast(tr('تم الحفظ')); } catch (er) { toast(er.message); } });
  $$('[data-ed]', page).forEach(b => b.onclick = () => {
    const m = mem.find(x => x.user_id === b.dataset.ed); const linked = new Set(mem.filter(x => x !== m).map(x => x.employee_id).filter(Boolean));
    const roles = Object.keys(ROLES).filter(r => r !== 'owner' || has('owner'));
    const d = modal('تعديل مستخدم', `<p class="num">${esc(mail[m.user_id] || '')}</p><div class="fg">${field('الدور', `<select name="role">${roles.map(r => opt(r, ROLES[r], m.role)).join('')}</select>`)}${field('سجل الموظف', `<select name="emp"><option value="">—</option>${Object.values(em).filter(e => !linked.has(e.id)).map(e => opt(e.id, uT(e.full_name), m.employee_id)).join('')}</select>`)}</div>
      ${m.user_id !== S.session.user.id ? '<button type="button" class="btn danger sm" id="rm" style="margin-top:12px">إزالة من المنشأة</button>' : ''}`, {
      onOk: async f => { await db.upd('members', { company_id: 'eq.' + S.cid, user_id: 'eq.' + m.user_id }, { role: f.role, employee_id: blank(f.emp) }); if (m.user_id === S.session.user.id) { await loadContext(); shell(); } cache.emps = null; toast('تم الحفظ'); route(); }
    });
    if ($('#rm', d)) $('#rm', d).onclick = async () => { try { await db.del('members', { company_id: 'eq.' + S.cid, user_id: 'eq.' + m.user_id }); d.close(); toast('أُزيل المستخدم'); route(); } catch (e) { showErr($('#merr', d), e); } };
  });
};

function inviteBox(i) {
  if (!i) return;
  const link = location.origin + location.pathname;
  const msg = 'دعوة للانضمام إلى ' + S.company.name + ' في نظام وعد:\n1) افتح ' + link + '\n2) اختر «حساب جديد بالبريد» وسجّل بالبريد ' + i.email + '\n3) أدخل رمز الدعوة: ' + i.code;
  const d = modal('رمز الدعوة', `<p class="muted small">أرسل الرمز والرابط إلى <b class="num">${esc(i.email)}</b> (${esc(ROLES[i.role])}). يسجّل بنفس البريد ثم يُدخل الرمز.</p>
    <div style="text-align:center;margin:14px 0"><span class="code" id="ic" style="font-size:28px;padding:6px 16px">${esc(i.code)}</span></div>
    <div class="row" style="justify-content:center"><button type="button" class="btn pri" id="cpc">نسخ الرمز</button><button type="button" class="btn" id="cpm">نسخ رسالة جاهزة</button>${waBtn('', tr(msg))}${navigator.share ? '<button type="button" class="btn" id="shm">مشاركة</button>' : ''}</div>`);
  const copy = async (t, b) => { try { await navigator.clipboard.writeText(t); b.textContent = 'نُسخ ✓'; } catch (e) { toast('انسخه يدويا: ' + t); } };
  $('#cpc', d).onclick = e => copy(i.code, e.target);
  $('#cpm', d).onclick = e => copy(tr(msg), e.target);
  if ($('#shm', d)) $('#shm', d).onclick = () => navigator.share({ text: tr(msg) }).catch(() => {});
}

/* ===== company settings & finance permissions ===== */
const FPERMS = { mkt: 'التسويق والحملات والفرص', proj: 'المشاريع وجداول الوقت', dash: 'لوحة المالية', sales: 'المبيعات والعملاء', purch: 'المشتريات والموردون', stock: 'عرض المخزون', stockadj: 'تسوية المخزون', items: 'إدارة الأصناف', price: 'تعديل أسعار البيع', void: 'الإلغاء والإشعارات الدائنة', je: 'عرض القيود', jepost: 'ترحيل القيود اليدوية', ledger: 'دفتر الأستاذ', reports: 'القوائم المالية', vat: 'إقرار الضريبة', coa: 'دليل الحسابات', payroll: 'قيود الرواتب', settings: 'إعدادات المالية',
  hr_emp: 'عرض ملفات الموظفين والمستندات والعقود', hr_att: 'عرض الحضور وتقويم الإجازات', hr_att_edit: 'تصحيح الحضور واعتماد الإضافي', hr_pay: 'عرض مسيرات الرواتب', hr_pay_prep: 'إعداد مسير الرواتب وتعديله', hr_disc: 'عرض الجزاءات وتقييم الأداء',
  hr_recruit: 'التوظيف وخطة القوى العاملة', hr_train: 'التدريب وخطته السنوية', hr_ann: 'الإعلانات الداخلية والاستبيانات', hr_cdocs: 'مستندات المنشأة والسيارات', hr_safety: 'السلامة المهنية وجولات التفتيش' };
// «الربط مع فاتورة» (ZATCA Phase 2): the owner / an admin pastes the OTP from the Fatoora portal; the server does the rest
async function zatcaCard(el) {
  const co = S.company || {}, [z] = await db.get('zatca_settings', { company_id: 'eq.' + S.cid }).catch(() => []);
  const docs = z && z.enabled ? await db.get('zatca_docs', { company_id: 'eq.' + S.cid, select: 'status', limit: 5000 }).catch(() => []) : [];
  const cnt = st => docs.filter(d => d.status === st).length, envN = { simulation: 'بيئة المحاكاة (تجريبي)', production: 'الإنتاج (فعلي)', sandbox: 'بيئة المطوّرين' };
  const missing = [!/^3\d{13}3$/.test(co.vat_no || '') && tr('الرقم الضريبي (15 رقما يبدأ وينتهي بـ 3)'), !(co.street && co.bld_no && co.district && co.city && co.postal_code) && tr('العنوان الوطني كاملا')].filter(Boolean);
  el.innerHTML = `<h2>${esc(tr('الربط مع فاتورة (زاتكا، المرحلة الثانية)'))}</h2>
    ${z && z.enabled ? `<p><span class="badge ok">${esc(tr('مربوطة'))}</span> ${esc(tr(envN[z.env] || z.env))}${z.onboarded_at ? ' · ' + esc(tr('منذ')) + ' ' + fdate(saT(z.onboarded_at).slice(0, 10)) : ''} · ${esc(tr('آخر تسلسل'))} <span class="num">${z.icv}</span></p>
      <p class="small">${esc(tr('أُبلغت أو اعتُمدت'))} <b class="num">${cnt('reported') + cnt('cleared') + cnt('warning')}</b> · ${esc(tr('بانتظار الإرسال'))} <b class="num">${cnt('pending') + cnt('error')}</b> · ${esc(tr('مرفوضة'))} <b class="num">${cnt('rejected')}</b>${cnt('failed') ? ` · <span class="bad">${esc(tr('تعذّر بناؤها لزاتكا، لن يُعاد إرسالها'))}</span> <b class="num">${cnt('failed')}</b>` : ''}</p>
      <p class="muted small">${esc(tr('كل فاتورة مبيعات وإشعار دائن أو مدين يُرسل تلقائيا بعد ترحيله. الفاتورة الضريبية (لعميل له رقم ضريبي) تُعتمد قبل تسليمها، والمبسطة تُبلَّغ خلال 24 ساعة. لا تُلغى الفواتير بعد الربط؛ التصحيح بإشعار دائن.'))}</p>`
    : `<p class="muted small">${esc(xT('اربط منشأتك ببوابة «فاتورة» لتُرسل فواتير المبيعات إلى زاتكا تلقائيا كما تشترط المرحلة الثانية من الفوترة الإلكترونية.', 'Link your company to the Fatoora portal so sales invoices go to ZATCA automatically, as Phase 2 of e-invoicing requires.'))}</p>
      <ol class="small" style="margin:0 0 8px;padding-inline-start:18px"><li>${esc(tr('ادخل بوابة فاتورة fatoora.zatca.gov.sa بحساب المنشأة.'))}</li><li>${esc(tr('اختر «تسجيل وحدة حلول فوترة إلكترونية جديدة» واطلب رمز OTP (صالح لمدة قصيرة).'))}</li><li>${esc(tr('الصق الرمز هنا واضغط «ربط». نُكمل الباقي: الشهادة واختبارات الامتثال الستة وشهادة الإنتاج.'))}</li></ol>`}
    ${missing.length ? `<p class="small" style="color:var(--gold)">${esc(tr('أكمل أولا في «بيانات المنشأة»'))}: ${missing.map(esc).join('، ')}</p>` : ''}
    ${!co.cr_no ? `<p class="small muted">${esc(tr('يُفضّل إضافة السجل التجاري في «بيانات المنشأة»: زاتكا تقبل الفاتورة بدونه لكن مع ملاحظة.'))}</p>` : ''}
    ${z && z.last_error ? `<p class="small" style="color:var(--bad)" data-nt>${esc(tr('آخر محاولة'))}: ${esc(z.last_error)}</p>` : ''}
    <form id="zf" class="fg" style="margin-top:8px">${field('البيئة', `<select name="env">${opt('simulation', tr('بيئة المحاكاة (تجريبي)'), z && z.env)}${opt('production', tr('الإنتاج (فعلي)'), z && z.env)}</select>`)}
      ${field('رمز OTP من بوابة فاتورة', '<input name="otp" inputmode="numeric" pattern="\\d{6}" maxlength="6" dir="ltr" placeholder="123456" required>')}
      <div class="wide"><div id="zerr"></div><button class="btn ${z && z.enabled ? '' : 'pri'}" id="zb" ${missing.length ? 'disabled' : ''}>${esc(tr(z && z.enabled ? 'إعادة الربط (تجديد الشهادة أو الانتقال للإنتاج)' : 'ربط'))}</button>
      <p class="muted small">${esc(tr('قد يستغرق الربط دقيقة. بعد الربط لا تُلغى فواتير المبيعات، وتُصحّح بإشعار دائن.'))} ${esc(tr('فواتير بيئة المحاكاة للتجربة ولا يُعتدّ بها؛ للربط الفعلي اختر «الإنتاج».'))}</p></div></form>`;
  $('#zf', el).onsubmit = async e => { e.preventDefault(); const f = formData(e.target);
    try { await busy($('#zb', el), async () => {
      if (!/^\d{6}$/.test((f.otp || '').trim())) throw new Error('رمز OTP من 6 أرقام');
      await fnCall('zatca', { action: 'onboard', company: S.cid, env: f.env, otp: f.otp.trim() });
      S.zatcaOn = true; toast(tr('تم الربط مع فاتورة')); route(); }); }
    catch (er) { showErr($('#zerr', el), er); }
  };
  zatcaUnits(el, z, missing).catch(() => {});
}
// a ZATCA e-invoicing unit per branch (0139): its own certificate, counter and chain; a branch without one uses the company's unit
async function zatcaUnits(el, z, missing) {
  const brs = (await branchesList()).filter(b => b.active);
  if (!brs.length) return;
  const units = await db.get('zatca_units', { company_id: 'eq.' + S.cid }).catch(() => []), um = {}; units.forEach(u => um[u.branch_id] = u);
  const envN = { simulation: 'بيئة المحاكاة (تجريبي)', production: 'الإنتاج (فعلي)', sandbox: 'بيئة المطوّرين' }, on = id => um[id] && um[id].enabled;
  const box = document.createElement('div'); box.id = 'zunits'; box.style.marginTop = '14px';
  box.innerHTML = `<h3 style="margin:0 0 4px">${esc(tr('وحدة فوترة لكل فرع'))}</h3>
    <p class="muted small" style="margin:0 0 6px">${esc(tr('لكل فرع أن يُربط كوحدة مستقلة في بوابة فاتورة: شهادة وعدّاد وسلسلة خاصة به، فلا يتعطل فرع بسبب فرع آخر. الفرع غير المربوط تُرسل فواتيره عبر وحدة المنشأة.'))}</p>
    ${tbl([{ t: 'الفرع', h: b => `<b class="num">${esc(b.code)}</b> <span data-nt>${esc(brName(b))}</span>${b.cr_sub ? `<div class="small muted num">${esc(b.cr_sub)}</div>` : ''}` },
      { t: 'الحالة', h: b => on(b.id) ? `<span class="badge ok">${esc(tr('مربوطة'))}</span> <span class="small">${esc(tr(envN[um[b.id].env] || um[b.id].env))}</span>`
          : `<span class="badge">${esc(tr(z && z.enabled ? 'عبر وحدة المنشأة' : 'غير مربوطة'))}</span>` },
      { t: 'آخر تسلسل', r: 1, h: b => `<span class="num">${on(b.id) ? um[b.id].icv : '—'}</span>` },
      { t: '', h: b => `${um[b.id] && um[b.id].last_error ? `<div class="small" style="color:var(--bad)" data-nt>${esc(um[b.id].last_error)}</div>` : ''}<button type="button" class="btn sm${on(b.id) ? '' : ' pri'}" data-zub="${b.id}" ${missing.length ? 'disabled' : ''}>${esc(tr(on(b.id) ? 'إعادة الربط' : 'ربط الفرع'))}</button>${on(b.id) ? ` <button type="button" class="btn sm" data-zuo="${b.id}">${esc(tr('إيقاف'))}</button>` : ''}` }], brs, {})}`;
  el.appendChild(box);
  $$('[data-zub]', box).forEach(x => x.onclick = () => { const b = brs.find(r => r.id === x.dataset.zub), u = um[b.id];
    modal(tr('ربط الفرع مع فاتورة') + ' · ' + brName(b), `<ol class="small" style="margin:0 0 8px;padding-inline-start:18px"><li>${esc(tr('ادخل بوابة فاتورة fatoora.zatca.gov.sa بحساب المنشأة.'))}</li><li>${esc(tr('اطلب رمز OTP لوحدة جديدة لهذا الفرع.'))}</li><li>${esc(tr('الصق الرمز هنا. نُكمل الباقي: الشهادة واختبارات الامتثال الستة وشهادة الإنتاج.'))}</li></ol>
      <div class="fg">${field('البيئة', `<select name="env">${opt('simulation', tr('بيئة المحاكاة (تجريبي)'), u && u.env)}${opt('production', tr('الإنتاج (فعلي)'), u && u.env)}</select>`)}
      ${field('رمز OTP من بوابة فاتورة', '<input name="otp" inputmode="numeric" pattern="\\d{6}" maxlength="6" dir="ltr" placeholder="123456" required>')}</div>
      <p class="muted small">${esc(tr('فواتير الفرع الجديدة تبدأ سلسلته من رقم 1، والمرسلة قبل الربط تبقى في سلسلة المنشأة.'))}</p>`, {
      ok: 'ربط', onOk: async f => { if (!/^\d{6}$/.test((f.otp || '').trim())) throw new Error('رمز OTP من 6 أرقام');
        await fnCall('zatca', { action: 'onboard', company: S.cid, branch: b.id, env: f.env, otp: f.otp.trim() });
        S.zatcaOn = true; toast(tr('تم الربط مع فاتورة')); route(); } }); });
  $$('[data-zuo]', box).forEach(x => x.onclick = () => { const b = brs.find(r => r.id === x.dataset.zuo);
    modal(tr('إيقاف وحدة الفرع'), `<p>${esc(tr('تُرسل فواتير الفرع الجديدة عبر وحدة المنشأة. يمكنك ربطه مرة أخرى لاحقا.'))}</p><p><b data-nt>${esc(brName(b))}</b></p>`, {
      ok: 'إيقاف', onOk: async () => { await db.rpc('zatca_unit_off', { p_company: S.cid, p_branch: b.id }); toast(tr('تم الحفظ')); route(); } }); });
}
VIEWS['#/settings'] = async page => {
  const co = S.company; const admin = has('owner', 'admin');
  const [fp, sd0, he0] = await Promise.all([can('settings') ? db.get('finance_permissions', { company_id: 'eq.' + S.cid }) : [],   // one round (speed review 2026-12-19)
    admin ? db.get('demo_seeds', { company_id: 'eq.' + S.cid, select: 'company_id' }).catch(() => []) : [], admin ? db.get('employees', { company_id: 'eq.' + S.cid, select: 'id', limit: 1 }).catch(() => []) : [1]]);
  const seeded = admin && sd0.length > 0, hasEmps = !admin || he0.length > 0;
  const on = (r, p) => fp.some(x => x.role === r && x.perm === p);
  page.innerHTML = `<div class="head"><div><h1>إعدادات المنشأة</h1></div></div>
   ${admin ? `<div class="card"><h2>بيانات المنشأة</h2><p>رمز المنشأة لدخول الموظفين: <span class="code">${esc(co.code || '')}</span> <button type="button" class="btn sm" id="ccb">إرسال الرمز لبريدي / مشاركته</button></p><form id="cf" class="fg" novalidate>${field('الاسم', inp('name', co.name))}${field('الاسم بالإنجليزية', inp('name_en', co.name_en, 'dir="ltr"'))}${field('الرقم الضريبي', inp('vat_no', co.vat_no, 'dir="ltr" inputmode="numeric" maxlength="15"'))}${field('السجل التجاري', inp('cr_no', co.cr_no, 'dir="ltr" inputmode="numeric" maxlength="10"'))}${profileFields(co, false)}
     ${field('الرقم الموحد للمنشأة', inp('unified_no', co.unified_no, 'dir="ltr" inputmode="numeric" maxlength="10" placeholder="7XXXXXXXXX"'))}${field('رقم المنشأة في الموارد البشرية (قوى)', inp('mhrsd_no', co.mhrsd_no, 'dir="ltr" placeholder="1-123456"'))}${field('رقم المنشأة في التأمينات', inp('gosi_no', co.gosi_no, 'dir="ltr" inputmode="numeric"'))}
     <h3 class="wide" style="margin:8px 0 0">${esc(tr('العنوان الوطني'))}</h3><p class="wide muted small" style="margin:0">${esc(tr('يظهر في الفواتير الضريبية والخطابات، من سبل (العنوان الوطني).'))}</p>${addrFields(co)}
     ${co.address && !co.city ? field('العنوان (نص حر)', inp('address', co.address), 'wide') : ''}
     <h3 class="wide" style="margin:8px 0 0">${esc(tr('التواصل والبنك'))}</h3>${field('الهاتف', inp('phone', co.phone, 'dir="ltr"'))}${field('البريد الإلكتروني', inp('email', co.email, 'type="email" dir="ltr"'))}
     ${field('الآيبان (يظهر في فواتير المبيعات)', inp('iban', co.iban, 'dir="ltr" maxlength="34" id="cibn"') + `<div class="small muted" id="cibk">${esc(ibanBank(co.iban))}</div>`)}
     <div class="wide" id="rptbox"></div>
     <div class="wide"><div id="cerr"></div><button class="btn pri" id="cb">حفظ</button></div></form></div>
   <div class="card" id="logocard"><h2>شعار المنشأة</h2><div class="row"><div class="logo-prev">${co.logo ? `<img src="${esc(co.logo)}" alt="">` : '<span class="muted small">لا يوجد شعار</span>'}</div>
     <label class="btn sm pri">${co.logo ? 'تغيير الشعار' : 'رفع الشعار'}<input type="file" id="lgf" accept="image/*" hidden></label>${co.logo ? '<button type="button" class="btn sm" id="lgd">إزالة الشعار</button>' : ''}</div>
     <div id="lgerr"></div><p class="muted small">يظهر أعلى الخطابات المطبوعة. يفضّل PNG بخلفية شفافة؛ نصغّر الصورة تلقائيا.</p></div>` : ''}
   ${admin && S.sub ? `<div class="card"><h2>${esc(tr('الاشتراك'))}</h2><p>${esc(tr('الباقة'))}: <b>${esc(S.sub.plan === 'trial' ? tr('تجريبية') : S.sub.plan)}</b> · <span class="badge ${subState(S.sub)[1]}">${esc(tr(subState(S.sub)[0]))}</span>${S.sub.status === 'trial' && S.sub.trial_ends ? ` · ${esc(tr('تنتهي التجربة'))} <span class="num">${esc(S.sub.trial_ends)}</span>` : ''}${S.sub.status === 'active' && S.sub.sub_ends ? ` · ${esc(tr('ينتهي الاشتراك'))} <span class="num">${esc(S.sub.sub_ends)}</span>` : ''}${S.sub.max_users ? ` · ${esc(tr('الحد الأعلى للمستخدمين'))} <span class="num">${S.sub.max_users}</span>` : ''}${S.sub.max_employees ? ` · ${esc(tr('الحد الأعلى للموظفين'))} <span class="num">${S.sub.max_employees}</span>` : ''}</p>
     <p>${Object.entries(MODULES).map(([k, t]) => `<span class="badge ${modOn(k) ? 'ok' : ''}">${esc(tr(t))}${modOn(k) ? '' : ' · ' + esc(tr('غير مفعّل')) + (IN_APP ? '' : ` · <a href="#" data-sask="${esc(tr('طلب تفعيل') + ': ' + tr(t))}">${esc(tr('اطلب تفعيله'))}</a>`)}</span>`).join(' ')}</p>${IN_APP ? '' : `<p class="muted small">${esc(tr('لتغيير الباقة أو فتح قسم تواصل مع إدارة وعد.'))}</p><div class="row" style="gap:6px;flex-wrap:wrap"><button type="button" class="btn sm" id="subask">${esc(tr('راسلنا'))}</button>${S.plan && +S.plan.included ? `<button type="button" class="btn sm" id="seatask">${esc(tr('زيادة عدد الموظفين'))}</button>` : ''}<button type="button" class="btn sm pri" id="cardpay">${esc(tr('ادفع اشتراكك بالبطاقة'))}</button></div>`}${has('owner') ? '<div id="mycontract"></div>' : ''}</div>` : ''}
   ${admin && S.sub && S.sub.bill_mode === 'instalments' && !DEMO ? '<div class="card" id="instc"></div>' : ''}  ${has('owner', 'admin') && !IN_APP ? '<div class="card" id="fitc"></div>' : ''}${has('owner', 'admin') && (S.company || {}).group_id ? '<div class="card" id="gvwc" hidden></div>' : ''}${has('owner') && !IN_APP ? '<div class="card" id="ownc"></div><div class="card" id="grpc"></div>' : ''}
   ${admin && !IN_APP ? '<div class="card" id="refc"></div>' : ''}
   ${has('owner') ? '<div class="card" id="myexp" hidden></div>' : ''}${admin ? '<div class="card" id="mystore"></div>' : ''}${has('owner') && !IN_APP ? '<div class="card" id="myref"></div>' : ''}${admin && !IN_APP ? '<div class="card" id="winvs"></div>' : ''}
   ${admin && (modOn('finance') || modOn('sales')) ? '<div class="card" id="zcard"></div>' : ''}
   ${admin ? '<div class="card" id="apic"></div><div class="card" id="whc"></div>' : ''}${has('owner', 'admin', 'finance') && modOn('sales') ? '<div class="card" id="lyc"></div>' : ''}
   ${admin && seeded ? `<div class="card"><h2>${esc(tr('بيانات تجريبية'))}</h2>
     ${seeded
       ? `<p class="muted small">${esc(tr('منشأتك تحتوي بيانات تجريبية. يمكنك مسحها لتبدأ بإدخال بياناتك الحقيقية.'))}</p><button type="button" class="btn danger" id="democlear">${esc(tr('مسح البيانات التجريبية'))}</button>`
       : hasEmps
         ? `<p class="muted small">${esc(tr('تُضاف البيانات التجريبية فقط لمنشأة جديدة بلا موظفين، لحماية بياناتك الحقيقية.'))}</p>`
         : ''}
     <div id="demoerr"></div></div>` : ''}
   ${has('owner') ? `<div class="card"><h2>${esc(tr('تصدير بيانات المنشأة'))}</h2><p class="muted small">${esc(tr('نسخة كاملة من كل بيانات منشأتك لحفظها لديك أو نقلها. للمالك فقط، ويُسجَّل كل تصدير في سجل التدقيق.'))}</p>
     <div class="row" style="gap:8px;flex-wrap:wrap"><button type="button" class="btn pri" id="exx">${esc(tr('ملفات Excel لكل قسم مع المرفقات (ZIP)'))}</button><button type="button" class="btn" id="exj">${esc((xT('ملف JSON كامل (مع المرفقات)', 'Full JSON file (with attachments)')))}</button></div><div id="exprog" hidden></div><div id="exerr"></div></div>` : ''}
`;
  if ($('#cf', page)) $('#cf', page).onsubmit = async e => { e.preventDefault(); const f = formData(e.target);
    try { await busy($('#cb', page), async () => { const pe = profileErr(f, false); if (pe) throw new Error(pe); await db.upd('companies', { id: 'eq.' + S.cid }, Object.assign({ name: f.name, name_en: blank((f.name_en || '').trim()), vat_no: blank(f.vat_no), cr_no: blank(f.cr_no), unified_no: blank(f.unified_no), mhrsd_no: blank(f.mhrsd_no), gosi_no: blank(f.gosi_no),
      phone: blank(f.phone), email: blank(f.email), iban: blank(f.iban) }, profileRow(f), Object.fromEntries(SA_ADDR.map(([k]) => [k, blank(f[k])])), 'address' in f ? { address: blank(f.address) } : {})); await loadContext(); shell(); toast('تم الحفظ'); route(); }); } catch (er) { showErr($('#cerr', page), er); } };
  const setLogo = async v => { try { await db.upd('companies', { id: 'eq.' + S.cid }, { logo: v }); await loadContext(); toast('تم الحفظ'); route(); } catch (er) { showErr($('#lgerr', page), er); } };
  if ($('#lgf', page)) $('#lgf', page).onchange = async ev => { const f = ev.target.files[0]; if (!f) return; try { await setLogo(await imgToLogo(f)); } catch (er) { showErr($('#lgerr', page), er); } };
  if ($('#lgd', page)) $('#lgd', page).onclick = () => setLogo(null);
  if ($('#rptbox', page) && typeof reportsBox === 'function') { if (S.premium) reportsBox($('#rptbox', page), co); else $('#rptbox', page).innerHTML = premiumNote('تقارير الإدارة بالإيميل (من اليومي إلى السنوي) وإرسالها للمديرين متاحة في باقة «ريادة».'); }   // periodic reports (0170)
  if ($('#mycontract', page) && !DEMO) db.rpc('my_contract', { p_company: S.cid }).then(k => { if (k) $('#mycontract', page).innerHTML = `<p class="small" style="margin:8px 0 0">${esc(tr('عقد الاشتراك الموقّع'))}: <b class="num" dir="ltr">${esc(k.contract_no)}</b>${k.signed_on ? ` · ${esc(tr('وُقّع في'))} <span class="num">${esc(k.signed_on)}</span>` : ''} · ${esc(tr('من'))} <span class="num">${esc(k.starts_on)}</span>${k.ends_on ? ` ${esc(tr('إلى'))} <span class="num">${esc(k.ends_on)}</span>` : ''}</p>`; }).catch(() => {});   // 0300: read-only, the owner only
  if ($('#zcard', page)) zatcaCard($('#zcard', page));
  if ($('#instc', page) && typeof instCard === 'function') instCard($('#instc', page));   // 0314: instalments of the yearly contract
  if ($('#ownc', page)) ownedCard($('#ownc', page)).catch(() => {});
  if ($('#gvwc', page) && typeof viewersCard === 'function') viewersCard($('#gvwc', page)).catch(() => {});   // 0384
  if ($('#fitc', page) && typeof fitCard === 'function') fitCard($('#fitc', page)).catch(() => {});   // 0293: menu, one-step approval, training copy
  if ($('#grpc', page)) { if (S.premium) groupCard($('#grpc', page)).catch(() => {}); else $('#grpc', page).remove(); }
  if ($('#apic', page)) { if (S.premium) apiCard($('#apic', page)).catch(() => {}); else $('#apic', page).innerHTML = premiumNote('الربط البرمجي (API) والإشعارات الآلية (Webhooks) متاحة في باقة «ريادة».'); }
  if ($('#whc', page) && typeof webhooksCard === 'function') { if (S.premium) webhooksCard($('#whc', page)).catch(() => $('#whc', page).remove()); else $('#whc', page).remove(); }
  if ($('#lyc', page) && typeof loyaltyCard === 'function') loyaltyCard($('#lyc', page));
  // «زائدة» 2026-12-22: a company on a signed contract in force (0300) does not see the free-month referral offer
  if ($('#refc', page)) Promise.all([db.rpc('my_referrals', { p_company: S.cid }).catch(() => null), DEMO ? null : db.rpc('my_contract', { p_company: S.cid }).catch(() => null)]).then(([r, k]) => { const el = $('#refc', page); if (!el) return; if (!r || !r.code || (k && (!k.ends_on || k.ends_on >= today()))) { el.remove(); return; }
    const link = SITE_URL + '?ref=' + r.code, msg = tr('أستخدم «وعد» لإدارة الموارد البشرية والمالية في منشأتي، جرّبه 14 يوما مجانا:') + ' ' + link;
    el.innerHTML = `<h2>${esc(tr('ادعُ منشأة واحصل على شهر مجاني'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('أرسل رابطك لمنشأة تعرفها. إذا سجّلت منه ثم اشتركت، يُضاف لاشتراكك شهر مجاني (30 يوما) عن كل منشأة.'))}</p>
      <div class="row" style="gap:8px;flex-wrap:wrap;align-items:center"><input readonly value="${esc(link)}" dir="ltr" style="flex:1;min-width:220px" aria-label="${esc(tr('رابط الدعوة'))}"><button class="btn" id="refcp">${esc(tr('نسخ الرابط'))}</button><a class="btn pri" target="_blank" rel="noopener" href="https://wa.me/?text=${encodeURIComponent(msg)}">${esc(tr('أرسل بالواتساب'))}</a></div>
      <p class="small" style="margin-bottom:0">${esc(tr('سجّلت من رابطك'))}: <b class="num">${r.joined}</b> · ${esc(tr('اشتركت'))}: <b class="num">${r.paid}</b> · ${esc(tr('أيام مجانية حصلت عليها'))}: <b class="num">${r.days}</b>${r.waiting ? ` · ${esc(tr('بانتظار التفعيل'))}: <b class="num">${r.waiting}</b>` : ''}</p>`;
    $('#refcp', el).onclick = () => { try { navigator.clipboard.writeText(link); toast(tr('نُسخ الرابط')); } catch (e) { toast(link); } }; });
  // 0206: the company's file space, used against its plan (+ any extra); more space is asked for here and the team adds it
  if ($('#mystore', page)) db.rpc('my_storage', { p_company: S.cid }).then(x => { const el = $('#mystore', page); if (!el || !x) return;
    const usedMb = n0(x.bytes) / 1048576, lim = n0(x.limit_mb), pc = lim ? Math.min(100, Math.round(usedMb / lim * 100)) : 0, gb = v => String(+(v / 1024).toFixed(v >= 1024 ? 1 : 2));
    // number and unit apart, so the number stays before the unit in Arabic
    const sz = mb => mb >= 1024 ? `<b class="num">${gb(mb)}</b> ${esc(tr('جيجابايت'))}` : `<b class="num">${+mb.toFixed(1)}</b> ${esc(tr('ميجابايت'))}`;
    const msg = encodeURIComponent(tr('السلام عليكم، أرغب في زيادة مساحة ملفات منشأة') + ' «' + (S.company.name || '') + '» ' + tr('(رمز المنشأة') + ' ' + (S.company.code || '') + ').');
    el.innerHTML = `<h2>${esc(tr('مساحة الملفات'))}</h2>
      <p class="small muted" style="margin-top:0">${esc(tr('مرفقات منشأتك: العقود والإقامات والفواتير والسير الذاتية وغيرها.'))}${x.plan_gb ? ' ' + esc(tr('باقتك فيها')) + ' <b class="num">' + x.plan_gb + '</b> ' + esc(tr('جيجابايت')) + (n0(x.extra_gb) ? ' + <b class="num">' + x.extra_gb + '</b> ' + esc(tr('إضافية')) : '') + '.' : ''}</p>
      <div style="height:10px;background:var(--line);border-radius:6px;overflow:hidden"><div style="height:100%;width:${lim ? pc : 0}%;background:${pc >= 90 ? 'var(--bad)' : pc >= 70 ? '#d4a017' : 'var(--ok)'}"></div></div>
      <p class="small" style="margin:6px 0 10px">${esc(tr('المستهلك'))} ${sz(usedMb)}${lim ? ` ${esc(tr('من أصل'))} ${sz(lim)} <span class="muted num">(${pc}%)</span>` : ''}${n0(x.companies) > 1 ? `<br><span class="muted">${esc(tr('مساحة واحدة مشتركة بين منشآت المجموعة'))} (<span class="num">${x.companies}</span>)، ${esc(tr('منها لهذه المنشأة'))}</span> ${sz(n0(x.own_bytes) / 1048576)}` : ''}</p>
      ${IN_APP ? '' : `<a class="btn sm" target="_blank" rel="noopener" href="https://wa.me/__WAAD_PHONE__?text=${msg}">${esc(tr('اطلب مساحة إضافية'))}</a> <span class="small muted">${esc(tr('كل 50 جيجابايت بـ 49 ريالا شهريا شامل الضريبة'))}</span>`}`; }).catch(() => { const el = $('#mystore', page); if (el) el.remove(); });
  if ($('#myref', page) && typeof referenceCard === 'function') referenceCard($('#myref', page));
  if ($('#myexp', page) && typeof exportRequestsCard === 'function') exportRequestsCard($('#myexp', page)).then(() => { if (location.hash.includes('exp=1') && !$('#myexp', page).hidden) $('#myexp', page).scrollIntoView({ block: 'start' }); });
  if ($('#cardpay', page)) { $('#cardpay', page).onclick = () => cardPayOpen();   // 0230
    // 0340: a company with a paper contract in force renews by a new contract: no card button
    if (!DEMO) db.rpc('card_plans', { p_company: S.cid }).then(x => { const b = $('#cardpay', page); if (b && x && (x.contract || !x.on)) b.hidden = true; }).catch(() => {}); }
  if ($('#seatask', page)) { $('#seatask', page).onclick = seatsOpen; if (/[?&]seats=1/.test(location.hash)) { history.replaceState(null, '', '#/settings'); seatsOpen(); } }
  if ($('#subask', page)) $('#subask', page).onclick = () => salesAsk(tr('طلب تغيير الباقة أو فتح قسم'));   // 0302: the subscription card's «message us» = a sales request inside the system (never the marketing site)
  if ($('#winvs', page) && !IN_APP && !DEMO) { $('#winvs', page).insertAdjacentHTML('beforebegin', '<div data-seats></div>');   // 0426; its own place: an empty list of invoices answers first and removes #winvs
    db.rpc('my_seat_bills', { p_company: S.cid }).then(b => { const el = $('[data-seats]', page); if (el && b.length) el.outerHTML = seatBillsCard(b); }).catch(() => {}); }
  if ($('#winvs', page)) db.rpc('my_waad_invoices', { p_company: S.cid }).catch(() => []).then(inv => { const el = $('#winvs', page); if (!el) return; if (!inv.length) { el.remove(); return; }
    el.innerHTML = `<h2>${esc(tr('فواتير اشتراك وعد'))}</h2>` + tbl([{ t: 'رقم الفاتورة', h: x => `<span class="num">${esc(x.inv_no || '')}</span>` }, { t: 'التاريخ', h: x => `<span class="num">${esc(x.paid_on)}</span>` },
      { t: 'الباقة', h: x => esc(x.plan || '—') }, { t: 'المبلغ', r: 1, h: x => money(x.amount) }, { t: '', h: x => `<button class="btn sm" data-winv="${x.id}"${+x.amount < 0 ? ' data-cr="1"' : ''}>${esc(tr('طباعة'))}</button>` }], inv);
    $$('[data-winv]', el).forEach(b => b.onclick = () => waadInvoicePrint(b.dataset.winv, b.dataset.cr).catch(e => toast(e.message))); });
  if ($('#ccb', page)) $('#ccb', page).onclick = () => companyCodeBox(false);
  ['exx', 'exj'].forEach(k => { const b = $('#' + k, page); if (b) b.onclick = async () => { const bs = ['#exx', '#exj'].map(x => $(x, page)); $('#exerr', page).innerHTML = ''; bs.forEach(x => { x.disabled = true; }); try { await exportCompany(k === 'exj'); } catch (er) { expSay($('#exprog', page)).stop('own:' + S.cid + S.session.user.id); showErr($('#exerr', page), er); } finally { bs.forEach(x => { x.disabled = false; }); } }; });
  if ($('#cibn', page)) $('#cibn', page).oninput = e => { $('#cibk', page).textContent = ibanBank(e.target.value); };
  if ($('#democlear', page)) $('#democlear', page).onclick = () => modal(tr('مسح البيانات التجريبية'),
    `<p>${esc(tr('سيُحذف كل ما في أقسام الموظفين والعملاء والحملات والمشاريع. هذا الإجراء لا يمكن التراجع عنه.'))}</p>`,
    { ok: 'مسح', onOk: async () => { await db.rpc('demo_clear', { p_company: S.cid }); cache.emps = null; toast(tr('مُسحت البيانات التجريبية')); route(); } });
  $$('input[data-p]', page).forEach(c => c.onchange = async () => { try { await db.rpc('set_finance_permission', { p_company: S.cid, p_role: c.dataset.r, p_perm: c.dataset.p, p_allowed: c.checked }); toast('تم'); } catch (e) { c.checked = !c.checked; toast(e.message); } });
};

/* ===== full company export (owner): Excel without attachments, or complete JSON ===== */
async function exportCompany(json) {
  const say = expSay($('#exprog')), base = 'waad-' + (S.company.code || 'company') + '-' + today(), name = S.company.name, d = await exportFetch('own:' + S.cid + S.session.user.id, () => db.rpc('company_export_start', { p_company: S.cid, p_files: true }), say.rows); say.pack();
  // the complete JSON carries the attachments too: files moved to storage (0198) have only a path in their row, so their bytes are
  // fetched and put back as base64 (security review WAD-27: the JSON copy had none of them); a file that cannot be read is named
  if (json) { for (const [t, rows] of Object.entries(d.tables || d)) if (Array.isArray(rows)) for (const r of rows) if (r && r.path && !r.data && 'file_name' in r) {
      try { const u = (await fileBytes(t, r.id, r)).u; let b = ''; for (let i = 0; i < u.length; i += 0x8000) b += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000)); r.data = btoa(b); }
      catch (e) { r.data_missing = true; } }
    anSave(exportJson(d), base + '.json'); }
  else anSave(await exportZip(d, name, (t, r) => fileBytes(t, r.id, r).then(x => x.u)), base + '.zip');
  say.end(); toast(tr('تم التصدير'));
}

/* ===== Nitaqat (Saudization) estimate: weights by registered wage; band thresholds entered by HR from Qiwa ===== */
const NIT_BANDS = [['plat', 'بلاتيني', 'ok'], ['high', 'أخضر مرتفع', 'ok'], ['mid', 'أخضر متوسط', 'ok'], ['low', 'أخضر منخفض', 'info']];
// the official rule in force today (decisions 61706 / 88444, hrcalc.js) with the company's own figures where it entered them (0299)
const nitRule = () => HRC.nitRuleOn(today(), (S.company && S.company.nit_rules) || {});
const nitW = (e, r) => HRC.nitWeight(!!e.is_saudi, n0(e.basic) + n0(e.housing), e.nit_cat || null, r || nitRule());
function nitBand(pct, th) { for (const [k, t, c] of NIT_BANDS) if (th[k] != null && pct >= th[k]) return [t, c, k]; return th.low != null ? ['أحمر', 'bad', 'red'] : ['—', '', '']; }
const nitNeed = (W, T, thr) => { const f = thr / 100; if (T > 0 && W / T >= f) return 0; return Math.max(0, Math.ceil((f * T - W) / (1 - f) - 1e-9)); };
// who counts in Nitaqat, one rule for this page, the compliance card and the talent dashboard («زائدة» 2026-12-22): staff in service,
// and staff on another sponsor only by the company's choice (0169)
const nitPool = (list, td) => list.filter(e => (!e.end_date || e.end_date >= (td || today())) && !(e.hire_date > (td || today())) && (e.is_saudi || (S.company && S.company.nit_other_sponsor) || !['other', 'ajeer', 'family'].includes(e.sponsorship)));
const nitPct = list => { const p = nitPool(list); return p.length ? p.reduce((a, e) => a + nitW(e), 0) / p.length * 100 : 0; };
// «نطاقات: المتوسط والخطة» (#/nitaqatplus, hrx.js) is the second tab of this page; its old address lands here (core.js ROUTE_MOVED)
const nitTabs = cur => `<nav class="tabs" style="margin-bottom:12px;flex-wrap:wrap">${[['now', 'النسبة الحالية وماذا لو'], ['plan', 'المتوسط على 26 أسبوعا والخطط']].map(([k, t]) => `<a href="#/nitaqat${k === 'now' ? '' : '?t=' + k}" class="${k === cur ? 'on' : ''}"${k === cur ? ' aria-current="page"' : ''}>${esc(tr(t))}</a>`).join('')}</nav>`;
VIEWS['#/nitaqat'] = async (page, arg, q) => {
  if (!isHR()) { page.innerHTML = '<div class="note">هذه الصفحة للموارد البشرية.</div>'; return; }
  if (q && q.get && q.get('t') === 'plan') { await VIEWS['#/nitaqatplus'](page); if (page.isConnected) page.insertAdjacentHTML('afterbegin', nitTabs('plan')); return; }
  const em = await employeesMap(true), td = today(), act = nitPool(Object.values(em), td);
  const th = (S.company && S.company.nitaqat) || {};
  const nr = nitRule(), nn = HRC.nitNext(today());
  const sa = act.filter(e => e.is_saudi), W = act.reduce((a, e) => a + nitW(e), 0), T = act.length, pct = T ? W / T * 100 : 0;
  const [bt, bc, bk] = nitBand(pct, th), under = sa.filter(e => nitW(e) < 1).sort((a, b) => (n0(b.basic) + n0(b.housing)) - (n0(a.basic) + n0(a.housing)));
  const order = ['low', 'mid', 'high', 'plat'], next = order.find(k => th[k] != null && pct < th[k]);
  const nm = { low: 'أخضر منخفض', mid: 'أخضر متوسط', high: 'أخضر مرتفع', plat: 'بلاتيني' };
  page.innerHTML = `${nitTabs('now')}<div class="head"><div><h1>نطاقات والتوطين</h1><div class="muted">${esc(tr('تقدير داخلي من بيانات الموظفين، التصنيف الرسمي في منصة قوى'))}</div></div></div>
    <div class="grid" style="margin-bottom:16px">
      <div class="card kpi"><div class="muted small">${esc(tr('نسبة التوطين المحتسبة'))}</div><div class="v num">${r2(pct)}%</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('النطاق المتوقع'))}</div><div class="v"><span class="badge ${bc}" style="font-size:16px">${esc(tr(bt))}</span></div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('السعوديون المحتسبون'))}</div><div class="v num">${r2(W)} / ${sa.length}</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('إجمالي العاملين'))}</div><div class="v num">${T}</div></div></div>
    ${next ? `<div class="note">${esc(tr('للوصول إلى'))} <b>${esc(tr(nm[next]))}</b> (${th[next]}%): ${esc(tr('توظيف'))} <b class="num">${nitNeed(W, T, th[next])}</b> ${esc(tr('سعودي بأجر'))} <span class="num">${money(nr.full)}</span> ${esc(tr('فأكثر'))}${under.length ? ` · ${esc(tr('أو رفع أجور السعوديين المحتسبين جزئيا'))}` : ''}.</div>` : th.low == null ? `<div class="note">${esc(tr('أدخل نسب النطاقات من منصة قوى لمعرفة النطاق والمطلوب.'))}</div>` : ''}
    ${(() => { const c = HNB.nitCaps(sa.length, sa.filter(e => e.nit_cat === 'disabled').length, sa.filter(e => e.nit_cat === 'student').length); return c.disOver || c.stuOver ? `<div class="note" id="nitcap">${esc(tr('من 25 أبريل 2027 (القرار 88444):'))} ${c.disOver ? esc(tr('ذوو الإعاقة الزائدون عن 10% من السعوديين يحتسب كل منهم كأي سعودي آخر، والزائد عندك:')) + ` <b class="num">${c.disOver}</b>. ` : ''}${c.stuOver ? esc(tr('طلاب التدريب التعاوني الزائدون عن 4% من السعوديين لا يحتسبون، والزائد عندك:')) + ` <b class="num">${c.stuOver}</b>. ` : ''}${esc(tr('النسبة هنا قبل هذا السقف.'))}</div>` : ''; })()}
    <div class="card"><h2>${esc(tr('ماذا لو؟'))}</h2><div class="fg" id="nwf">
      ${field('توظيف سعوديين (عدد)', '<input name="ns" type="number" min="0" value="0">')}${field('بأجر (أساسي + سكن)', '<input name="nw" type="number" min="0" value="' + nr.full + '">')}
      ${field('توظيف غير سعوديين (عدد)', '<input name="nf" type="number" min="0" value="0">')}${field('خروج غير سعوديين (عدد)', '<input name="xf" type="number" min="0" value="0">')}</div>
      <p id="nwr" style="margin:8px 0 0"></p></div>
    <div class="card"><h2>${esc(tr('سعوديون لا يُحتسبون كاملا'))}</h2>
      ${tbl([{ t: 'الموظف', h: e => esc(uT(e.full_name)) + ` <span class="muted num small">${esc(e.emp_no)}</span>` }, { t: 'أساسي + سكن', r: 1, h: e => money(n0(e.basic) + n0(e.housing)) },
        { t: 'يُحتسب', r: 1, h: e => String(nitW(e)) }, { t: 'للاحتساب كاملا', h: e => `${esc(tr('رفع الأجر'))} <b class="num">${money(nr.full - n0(e.basic) - n0(e.housing))}</b>` }], under, { empty: 'كل السعوديين يُحتسبون كاملا' })}</div>
    <div class="card"><h2>${esc(tr('نسب النطاقات لمنشأتك'))}</h2><p class="muted small">${esc(tr('تختلف النسب حسب النشاط وعدد العاملين، انسخها من منصة قوى (نطاقات ← تفاصيل النطاق).'))}</p>
      <form id="ntf" class="fg" novalidate>${order.map(k => field(nm[k] + ' %', `<input name="${k}" type="number" step="0.01" min="0" max="100" value="${th[k] ?? ''}">`)).join('')}<div class="wide"><button class="btn pri" id="nts">حفظ</button></div><div id="nterr" class="wide"></div></form></div>
    <p class="muted small">${esc(tr('طريقة الاحتساب: السعودي بأجر'))} <span class="num">${money(nr.full)}</span> ${esc(tr('فأكثر = 1، ومن'))} <span class="num">${money(nr.half)}</span> ${esc(tr('إلى أقل منه = نصف، وأقل من ذلك لا يُحتسب. الأجر = المسجل في التأمينات (أساسي + سكن)، ويُشترط توثيق العقد في قوى.'))}
      ${esc(tr('المصدر: القرار الوزاري'))} <a href="${esc(nr.url)}" target="_blank" rel="noopener" class="num">${esc(nr.ref)}</a>${nn ? ` · ${esc(tr('من'))} <span class="num">${fdate(nn.from)}</span> ${esc(tr('يصبح الحد'))} <span class="num">${money(nn.full)}</span> ${esc(tr('للاحتساب الكامل (القرار'))} <span class="num">${esc(nn.ref)}</span>)` : ''}. ${esc(tr('الفئات الخاصة وأوزان منشأتك في «نطاقات: المتوسط والخطة».'))}</p>`;
  const f = $('#nwf', page), calc = () => { const v = n => Math.max(0, +f.querySelector(`[name=${n}]`).value || 0), ns = v('ns'), w = v('nw'), nf = v('nf'), xf = Math.min(v('xf'), T - sa.length);
    const W2 = W + ns * HRC.nitWeight(true, w, null, nr), T2 = T + ns + nf - xf, p2 = T2 ? W2 / T2 * 100 : 0, [b2, c2] = nitBand(p2, th);
    $('#nwr', page).innerHTML = `${esc(tr('النسبة بعد التغيير'))}: <b class="num">${r2(p2)}%</b> · <span class="badge ${c2}">${esc(tr(b2))}</span>`; };
  $$('input', f).forEach(x => x.oninput = calc); calc();
  $('#nts', page).onclick = ev => { ev.preventDefault(); busy(ev.target, async () => { const v = formData($('#ntf', page));
    try { await db.rpc('nitaqat_set', { p_company: S.cid, p_bands: v }); await loadContext(); toast('تم الحفظ'); route(); } catch (e) { showErr($('#nterr', page), e); } }); };
};

/* ----- approval delegation (0135): an approver hands their approvals to a colleague for a period ----- */
async function delegDialog() {
  const boss = has('owner', 'admin', 'hr');
  const [rows, people] = await Promise.all([db.get('approval_delegations', { company_id: 'eq.' + S.cid, order: 'from_date.desc', limit: 30 }).catch(() => []), db.rpc('delegation_people', { p_company: S.cid }).catch(() => [])]);
  const nm = {}; people.forEach(p => nm[p.user_id] = p.name); const me = S.session && S.session.user && S.session.user.id, td = today();
  const live = g => g.to_date >= td;
  const m = modal(tr('تفويض الاعتمادات'), `<p class="muted small" style="margin-top:0">${esc(tr('عند غيابك يعتمد زميلك كل ما كان سيصلك من طلبات خلال المدة، ويُسجَّل باسمه في مسار الطلب. حتى 90 يوما.'))}</p>
    ${tbl([{ t: 'من', h: g => esc(nm[g.from_user] || '—') }, { t: 'إلى', h: g => esc(nm[g.to_user] || '—') }, { t: 'المدة', h: g => `<span class="num">${esc(g.from_date)} – ${esc(g.to_date)}</span>` },
      { t: '', h: g => live(g) && (g.from_user === me || boss) ? `<button type="button" class="btn sm" data-dend="${esc(g.id)}">${esc(tr('إنهاء'))}</button>` : (live(g) ? '' : `<span class="muted small">${esc(tr('منتهٍ'))}</span>`) }], rows, { empty: 'لا يوجد تفويض' })}
    <h3 style="margin:14px 0 6px">${esc(tr('تفويض جديد'))}</h3><div class="fg">
      ${boss ? field('عن', `<select name="who">${opt('', tr('أنا'), '')}${people.filter(p => p.user_id !== me).map(p => opt(p.user_id, uN(p.name), '')).join('')}</select>`) : ''}
      ${field('إلى الزميل', `<select name="to" required><option value="">—</option>${people.filter(p => p.user_id !== me).map(p => opt(p.user_id, uN(p.name), '')).join('')}</select>`)}
      ${field('من تاريخ', `<input type="date" name="from" value="${td}">`)}${field('إلى تاريخ', `<input type="date" name="until" value="${addDaysU(td, 7)}">`)}
      ${field('ملاحظة (اختياري)', inp('note', '', 'maxlength="300"'), 'wide')}</div>`, {
    ok: tr('حفظ التفويض'), onOk: async f => { if (!f.to) throw new Error(tr('اختر الزميل'));
      await db.rpc('delegation_set', { p_company: S.cid, p_to: f.to, p_from: f.from, p_until: f.until, p_note: blank(f.note), p_for: blank(f.who) }); toast(tr('حُفظ التفويض')); route(); } });
  $$('[data-dend]', m).forEach(b => b.onclick = async () => { try { await db.rpc('delegation_end', { p_id: b.dataset.dend }); toast(tr('انتهى التفويض')); m.close(); route(); } catch (e) { toast(e.message); } });
}

// «الربط البرمجي (API)» (0146): read-only keys for another system; the key is shown once, only its hash is kept
const API_SCOPES = { hr: 'الموارد البشرية (الموظفون والأقسام)', sales: 'المبيعات (العملاء وفواتير المبيعات)', purch: 'المشتريات (الموردون وفواتير المشتريات)', stock: 'المخزون (الأصناف والرصيد)', finance: 'المالية (المدفوعات والحسابات وميزان المراجعة)' , audit: 'سجلات الأمن (audit) لنظام المراقبة SIEM'};
const API_RES = 'employees, departments, customers, suppliers, items, sales_invoices, purchase_bills, payments, accounts, trial_balance';
async function apiCard(el) {
  const keys = await db.get('api_keys', { company_id: 'eq.' + S.cid, order: 'created_at.desc', select: 'id,name,prefix,scopes,expires_at,created_at,last_used_at,uses,revoked_at,can_write' }).catch(() => []);
  const live = k => !k.revoked_at && (!k.expires_at || k.expires_at > new Date().toISOString());
  el.innerHTML = `<div class="row" style="justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap"><h2 style="margin:0">${esc(tr('الربط البرمجي (API)'))}</h2>
      <div class="row" style="gap:6px"><button type="button" class="btn sm" id="apd">${esc(tr('طريقة الربط'))}</button><button type="button" class="btn sm" id="appbi">${esc(tr('Power BI و Excel'))}</button><button type="button" class="btn sm pri" id="apn">${esc(tr('+ مفتاح'))}</button></div></div>
    <p class="muted small">${esc(tr('لربط نظام آخر (متجر إلكتروني، أداة تقارير، نظام محاسبة) بقراءة بيانات منشأتك. المفتاح للقراءة، ويضيف فقط إن سمحت له بالإضافة، ويرى ما تحدده من صلاحيات فقط، ولا تظهر فيه رواتب الموظفين أو هوياتهم أو حساباتهم البنكية.'))}</p>
    ${tbl([{ t: 'الاسم', h: k => `<b data-nt>${esc(k.name)}</b><div class="small muted num" dir="ltr">${esc(k.prefix)}…</div>` }, { t: 'الصلاحيات', h: k => k.scopes.map(s => `<span class="badge">${esc(tr((API_SCOPES[s] || s).split(' (')[0]))}</span>`).join(' ') },
      { t: 'آخر استخدام', h: k => k.last_used_at ? `<span class="num">${esc(saT(k.last_used_at))}</span> · <span class="num">${k.uses}</span>` : '—' },
      { t: 'الحالة', h: k => k.revoked_at ? `<span class="badge">${esc(tr('ملغى'))}</span>` : !live(k) ? `<span class="badge bad">${esc(tr('منتهي'))}</span>` : `<span class="badge ok">${esc(tr('فعّال'))}</span>${k.expires_at ? ` <span class="small muted">${esc(tr('حتى'))} ${fdate(saT(k.expires_at).slice(0, 10))}</span>` : ''}` },
      { t: 'الكتابة', h: k => live(k) ? `<label class="row small" style="gap:4px"><input type="checkbox" data-apw="${k.id}" style="width:auto" ${k.can_write ? 'checked' : ''}${!k.can_write && !has('owner') ? ` disabled title="${esc(tr('السماح لمفتاح بالكتابة في البيانات للمالك فقط'))}"` : ''}> ${esc(tr('يسمح بالإضافة'))}</label>` : (k.can_write ? '✓' : '—') },
      { t: '', h: k => live(k) ? `<button type="button" class="btn sm danger" data-apr="${k.id}">${esc(tr('إلغاء'))}</button>` : '' }], keys, { empty: 'لا توجد مفاتيح' })}`;
  $('#apn', el).onclick = () => modal(tr('مفتاح ربط جديد'), `<div class="fg">${field('اسم يدلّ على النظام المرتبط', inp('n', '', 'required maxlength="80" placeholder="' + esc(tr('مثال: المتجر الإلكتروني')) + '"'), 'wide')}
      <div class="wide">${Object.entries(API_SCOPES).map(([k, t]) => `<label class="row small" style="gap:6px;margin:4px 0"><input type="checkbox" name="s_${k}" style="width:auto"> ${esc(tr(t))}</label>`).join('')}</div>
      ${field('المدة (يوم)', inp('d', '365', 'type="number" min="1" max="730" required'))}</div>`, {
    ok: 'إنشاء', onOk: async f => { const sc = Object.keys(API_SCOPES).filter(k => f['s_' + k]); if (!sc.length) throw new Error(tr('اختر صلاحية واحدة على الأقل'));
      const r = await db.rpc('api_key_create', { p_company: S.cid, p_name: f.n, p_scopes: sc, p_days: +f.d });
      setTimeout(() => { const d = modal(tr('انسخ المفتاح الآن'), `<p class="small">${esc(tr('يظهر المفتاح هذه المرة فقط. احفظه في النظام المرتبط، ولا ترسله في رسالة أو بريد.'))}</p>
        <div class="row" style="gap:6px"><input id="apk" readonly dir="ltr" value="${esc(r.key)}" style="flex:1;font-family:monospace"><button type="button" class="btn" id="apc">${esc(tr('نسخ'))}</button></div>`, { ok: 'تم' });
        $('#apc', d).onclick = () => { navigator.clipboard && navigator.clipboard.writeText(r.key); toast(tr('نُسخ')); };
        d.addEventListener('close', () => apiCard(el), { once: true }); }, 50); } });
  $('#apd', el).onclick = () => modal(tr('طريقة الربط'), `<p class="small">${esc(tr('طلب POST إلى العنوان التالي، مع المفتاح العام للخدمة في الترويسة apikey، ومفتاحك في جسم الطلب:'))}</p>
    <pre dir="ltr" style="white-space:pre-wrap;font-size:12px;background:var(--bg2,#f4f4f5);padding:10px;border-radius:8px">curl -X POST '${esc(CFG.url)}/rest/v1/rpc/api_get' \\
  -H 'apikey: ${esc(CFG.key)}' -H 'Content-Type: application/json' \\
  -d '{"p_key": "waad_…", "p_resource": "customers", "p_since": null, "p_limit": 100, "p_offset": 0}'</pre>
    <p class="small">${esc(tr('الموارد'))}: <span dir="ltr" class="num">${esc(API_RES)}</span></p>
    <p class="small">${esc(tr('التوثيق الكامل بصيغة OpenAPI'))}: <a href="${SITE_URL}api/openapi.json" target="_blank" rel="noopener" dir="ltr">openapi.json</a></p>
    <p class="small">${esc(tr('الرد: count و data و next_offset للصفحة التالية. p_since يعيد ما أُنشئ بعد تاريخ معيّن. الحد 500 سجل في الطلب و1000 طلب في الساعة لكل مفتاح.'))}</p>
    <h3>${esc(tr('الإضافة (للمفاتيح المسموح لها بالإضافة)'))}</h3><pre dir="ltr" style="white-space:pre-wrap;font-size:12px;background:var(--bg2,#f4f4f5);padding:10px;border-radius:8px">curl -X POST '${esc(CFG.url)}/rest/v1/rpc/api_post' \\
  -H 'apikey: ${esc(CFG.key)}' -H 'Content-Type: application/json' \\
  -d '{"p_key": "waad_…", "p_action": "sales_orders", "p_body": {"external_id": "ORDER-1001", "customer": "&lt;id&gt;", "lines": [{"item": "&lt;id&gt;", "qty": 2, "price": 50}]}}'</pre>
    <p class="small">${esc(tr('العمليات'))}: <span dir="ltr" class="num">customers, suppliers, items, leads, sales_orders</span>. ${esc(tr('تمر كل إضافة بفحوصات النظام نفسها وتُسجَّل باسم من أنشأ المفتاح. external_id يمنع التكرار عند إعادة المحاولة. لا تعديل ولا حذف عبر الربط.'))}</p>`, { ok: 'تم', wide: true });
  // 0304: a ready Power Query for Power BI and Excel (Get Data → Blank Query → Advanced Editor): it reads every page of one resource with a read key
  $('#appbi', el).onclick = () => { const res = API_RES.split(', ');
    const d = modal(tr('Power BI و Excel'), `<p class="small">${esc(tr('أنشئ مفتاحا للقراءة فقط، ثم في Power BI أو Excel: «الحصول على البيانات» ← «استعلام فارغ» ← «المحرر المتقدم»، والصق الاستعلام وضع مفتاحك مكان waad_PASTE_YOUR_KEY. يقرأ كل الصفحات ويحدّث بضغطة «تحديث».'))}</p>
      ${field('البيانات', `<select id="pbr">${res.map(x => opt(x, x)).join('')}</select>`)}
      <pre id="pbq" dir="ltr" style="white-space:pre-wrap;font-size:12px;background:var(--bg2,#f4f4f5);padding:10px;border-radius:8px;max-height:300px;overflow:auto"></pre>
      <div class="row" style="gap:6px"><button type="button" class="btn" id="pbc">${esc(tr('نسخ'))}</button><button type="button" class="btn" id="pbd">${esc(tr('تنزيل ملف .pq'))}</button></div>
      <p class="small muted">${esc(tr('لا يوجد موصل معتمد من مايكروسوفت باسم وعد في قائمة Power BI؛ هذا الاستعلام يعمل بالطريقة الرسمية للربط بواجهة برمجية. المفتاح يرى ما حددته له من صلاحيات فقط.'))}</p>`, { ok: 'تم' });
    const draw = () => { $('#pbq', d).textContent = RPX.pqScript(CFG.url.replace(/\/?$/, '/'), CFG.key, $('#pbr', d).value); };
    $('#pbr', d).onchange = draw; draw();
    $('#pbc', d).onclick = () => { navigator.clipboard && navigator.clipboard.writeText($('#pbq', d).textContent); toast(tr('نُسخ')); };
    $('#pbd', d).onclick = () => anSave(new Blob([$('#pbq', d).textContent], { type: 'text/plain;charset=utf-8' }), 'waad-' + $('#pbr', d).value + '.pq'); };
  $$('[data-apw]', el).forEach(c => c.onchange = async () => { try { await db.rpc('api_key_write_set', { p_id: c.dataset.apw, p_on: c.checked }); toast(tr('تم الحفظ')); } catch (e) { c.checked = !c.checked; toast(e.message); } });
  $$('[data-apr]', el).forEach(b => b.onclick = () => modal(tr('إلغاء المفتاح'), `<p>${esc(tr('يتوقف النظام المرتبط بهذا المفتاح عن القراءة فورا.'))}</p>`, {
    ok: 'إلغاء المفتاح', onOk: async () => { await db.rpc('api_key_revoke', { p_id: b.dataset.apr }); toast(tr('أُلغي المفتاح')); apiCard(el); } }));
}

/* ===== ملف الموظف الشامل (#/emp/<id>, 0149): profile, pay, contract, attendance (30 days), leave balance, requests, penalties,
   reviews, custody and documents on one page — for HR, the employee himself and his manager (pay never to the manager) ===== */
VIEWS['#/emp'] = async (page, id, q) => {
  const r = await db.rpc('employee_360', { p_company: S.cid, p_emp: id || S.emp }), p = r.profile, c = r.can;
  // «زائدة» 2026-12-22: the job history of this employee is a tab of his file for HR (was the screen #/jobhistory/<id>)
  const jt = c.hr && isHR() && !c.self, jobs = jt && q && q.get && q.get('t') === 'jobs';
  const etabs = jt ? `<nav class="tabs" style="max-width:420px;margin-bottom:12px"><a href="#/emp/${esc(p.id)}" class="${jobs ? '' : 'on'}">${esc(tr('الملف'))}</a><a href="#/emp/${esc(p.id)}?t=jobs" class="${jobs ? 'on' : ''}">${esc(tr('السجل الوظيفي'))}</a></nav>` : '';
  const kpi = (t, v, cls = '', s = '') => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${cls}">${v}</div>${s ? `<div class="muted small">${s}</div>` : ''}</div>`;
  const td = today(), soon = addDays(td, 60), docSt = d => !d.expiry ? '' : d.expiry < td ? `<span class="badge bad">${esc(tr('منتهي'))}</span>` : d.expiry <= soon ? `<span class="badge wait">${esc(tr('ينتهي قريبا'))}</span>` : '';
  const at = r.attendance || {}, pay = r.pay, gross = pay ? n0(pay.basic) + n0(pay.housing) + n0(pay.transport) + n0(pay.allowances) : 0;
  page.innerHTML = `<div class="head"><div>${c.hr ? `<a href="#/employees" class="small back">${esc(tr('الموظفون'))}</a>` : ''}<h1 data-nt>${esc((LANG === 'en' && p.name_en) || p.name)} <span class="muted num" style="font-size:.6em">${esc(p.emp_no)}</span>${p.end_date ? ` <span class="badge">${esc(tr('انتهت خدمته'))}</span>` : ''}</h1>
      <div class="muted">${[(LANG === 'en' && p.job_en) || uN(p.job), p.department, p.branch].filter(Boolean).map(esc).join(' · ')}</div>
      <div class="small" style="margin-top:4px">${esc(tr('المدير'))}: ${p.manager ? `<span data-nt>${esc(p.manager.name)}</span>` : '—'} · ${esc(tr('تاريخ المباشرة'))} ${fdate(p.hire_date)} (${+p.years >= 1 ? `<span class="num">${p.years}</span> ${esc(tr('سنة'))}` : esc(tr('أقل من سنة'))})${p.team ? ` · ${esc(tr('فريقه'))} <span class="num">${p.team}</span>` : ''}${p.phone ? ` · <span class="num" dir="ltr">${esc(p.phone)}</span>` : ''}</div></div>
      <div class="row" style="gap:6px;flex-wrap:wrap">${c.hr ? `<button class="btn pri" id="eedit">${esc(tr('تعديل البيانات'))}</button>` : ''}${!c.self && !p.end_date ? `<button class="btn" id="emove">${esc(tr('طلب نقل أو ترقية'))}</button>` : ''}${!p.end_date && (c.hr || c.self || (p.manager && p.manager.id === S.emp)) ? `<a class="btn" href="#/mypath${c.self ? '' : '/' + esc(p.id)}">${esc(tr('المسار الوظيفي'))}</a>` : ''}${c.hr ? `<a class="btn" href="#/docs/${p.id}">${esc(tr('المستندات والعقود والخطابات'))}</a>` : ''}</div></div>
    ${etabs}${jobs ? '<div id="ejobs"></div>' : ''}${jobs ? '' : `${p.end_date ? '<div id="eclr" style="margin-bottom:14px"></div>' : ''}
    <div class="grid" style="margin-bottom:14px">${pay ? kpi('إجمالي الراتب الشهري', money(gross), '', `${esc(tr('الأساسي'))} ${money(pay.basic)}`) : ''}
      ${kpi('رصيد الإجازة السنوية', r.leave_balance == null ? '—' : String(+n0(r.leave_balance).toFixed(1)), '', esc(tr('يوم')))}
      ${kpi('الحضور آخر 30 يوما', String(at.days || 0), '', `${esc(tr('ساعات العمل'))} <span class="num">${at.worked_hours || 0}</span>`)}
      ${kpi('أيام التأخير', String(at.late_days || 0), at.late_days ? 'bad' : '', `<span class="num">${at.late_min || 0}</span> ${esc(tr('دقيقة'))}`)}
      ${kpi('العمل الإضافي (ساعة)', String(at.ot_hours || 0))}
      ${r.contract ? kpi('العقد', esc(tr(r.contract.type === 'fixed' ? 'محدد المدة' : r.contract.type === 'indefinite' ? 'غير محدد المدة' : r.contract.type || '—')), '', r.contract.end ? `${esc(tr('ينتهي'))} ${fdate(r.contract.end)}` : '') : ''}
      ${p.probation_end && p.probation_end >= td ? kpi('نهاية التجربة', fdate(p.probation_end), 'bad') : ''}</div>
    ${pay ? `<div class="card"><h2>${esc(tr('آخر مسيرات الراتب'))}</h2>${tbl([{ t: 'الشهر', h: x => `<span class="num">${x.month}/${x.year}</span>` }, { t: 'الإجمالي', r: 1, h: x => money(x.gross) }, { t: 'الاستقطاعات', r: 1, h: x => money(x.deductions) },
        { t: 'الصافي', r: 1, h: x => `<b>${money(x.net)}</b>` }, { t: 'الحالة', h: x => badge(x.status) }], pay.slips, { empty: 'لا توجد مسيرات' })}</div>` : ''}
    <div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(min(340px,100%),1fr))">
      <div class="card"><h2>${esc(tr('آخر الطلبات'))}</h2>${tbl([{ t: 'الطلب', h: x => esc(tr(KIND[x.kind] || x.kind)) }, { t: 'الفترة', h: x => x.from_date ? fdate(x.from_date) + (x.to_date && x.to_date !== x.from_date ? ' – ' + fdate(x.to_date) : '') : fdate(saT(x.created_at).slice(0, 10)) },
        { t: 'المدة / المبلغ', r: 1, h: x => x.days ? `<span class="num">${x.days}</span> ${esc(tr('يوم'))}` : x.amount ? money(x.amount) : '—' }, { t: 'الحالة', h: x => badge(x.status) }], r.requests, { empty: 'لا توجد طلبات' })}</div>
      <div class="card"><h2>${esc(tr('العهد المسلّمة للموظف'))}</h2>${tbl([{ t: 'العهدة', h: x => `<span data-nt>${esc(x.name)}</span>${x.serial ? ` <span class="small muted num">${esc(x.serial)}</span>` : ''}` }, { t: 'منذ', h: x => fdate(x.issued_on) },
        { t: 'القيمة', r: 1, h: x => x.value != null ? money(x.value) : '—' }], r.custody, { empty: 'لا توجد عهد' })}</div></div>
    <div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(min(340px,100%),1fr))">
      <div class="card"><h2>${esc(tr('المستندات'))}</h2>${tbl([{ t: 'المستند', h: x => `<span data-nt>${esc(x.title || tr(DOC_T[x.type] || x.type))}</span>${x.no ? ` <span class="small muted num">${esc(x.no)}</span>` : ''}` },
        { t: 'ينتهي', h: x => x.expiry ? fdate(x.expiry) + ' ' + docSt(x) : '—' }], r.documents, { empty: 'لا توجد مستندات' })}</div>
      <div class="card"><h2>${esc(tr('تقييم الأداء'))}</h2>${tbl([{ t: 'الدورة', h: x => `<span data-nt>${esc(x.cycle || '—')}</span>` }, { t: 'التقييم', r: 1, h: x => x.overall != null ? `<b class="num">${x.overall}</b>` : '—' }, { t: 'الحالة', h: x => badge(x.status) }], r.reviews, { empty: 'لا توجد تقييمات' })}
        ${r.penalties ? `<h2 style="margin-top:14px">${esc(tr('الجزاءات'))}</h2>${tbl([{ t: 'التاريخ', h: x => fdate(x.occurred_on) }, { t: 'الإجراء', h: x => esc(typeof penLabel === 'function' ? penLabel(x.action) : x.action) },
          { t: 'الغرامة', r: 1, h: x => n0(x.fine) ? money(x.fine) : '—' }, { t: 'الحالة', h: x => typeof penBadge === 'function' ? penBadge(x.status) : badge(x.status) }], r.penalties, { empty: 'لا توجد جزاءات' })}` : ''}</div></div>`}`;
  if ($('#emove', page)) $('#emove', page).onclick = () => moveRequest(p);
  if ($('#eedit', page)) $('#eedit', page).onclick = async () => { const e = (await employeesMap(true))[p.id]; if (e) employeeForm(e); };
  if (jobs) return empJobs($('#ejobs', page), p.id);
  if (c.hr) { page.insertAdjacentHTML('beforeend', `<div class="card" id="echg"><div class="row" style="justify-content:space-between"><h2>${esc(tr('سجل التغييرات'))}</h2><button type="button" class="btn sm" id="echb">${esc(tr('عرض السجل'))}</button></div>
      <p class="muted small" style="margin:0">${esc(tr('من غيّر ماذا ومتى في ملف الموظف وعقوده ومستنداته وبدلاته وتأمينه. لا يُعدّل ولا يُحذف.'))}</p><div id="echl"></div></div>`);
    $('#echb', page).onclick = () => busy($('#echb', page), () => empChanges($('#echl', page), p.id).catch(er => toast(er.message))); }
  if ($('#eclr', page) && typeof clearanceCard === 'function') clearanceCard($('#eclr', page), { id: p.id, end_date: p.end_date, full_name: p.name }).catch(() => $('#eclr', page).remove());
  if (!c.self && typeof accessNote === 'function') accessNote('employee', { emp: p.id, label: 'ملف الموظف' });
};
// «زائدة» 2026-12-22: the job history (0297: job_history, scheduled job_changes) of one employee, a tab of his file. The company-wide list of
// scheduled changes stays at #/jobhistory (a tab of «هيكل الوظائف»), where a change is scheduled («جدولة تغيير» opens it for this employee).
const EJ_F = { department_id: 'القسم', job_title: 'المسمى', grade_id: 'الدرجة', manager_id: 'المدير المباشر', branch_id: 'الفرع', cost_center_id: 'مركز التكلفة', position_id: 'المنصب', jd_id: 'الوصف الوظيفي' };
async function empJobs(box, id) {
  const g = (t, o) => db.get(t, Object.assign({ company_id: 'eq.' + S.cid }, o)).catch(() => []);
  const [hist, due, ds, grades, brs, ccs, pos, em] = await Promise.all([g('job_history', { employee_id: 'eq.' + id, order: 'effective_on.desc,created_at.desc' }),
    g('job_changes', { employee_id: 'eq.' + id, status: 'eq.scheduled', order: 'effective_on' }), g('departments', { select: 'id,name' }), g('job_grades', { select: 'id,name' }),
    g('branches', { select: 'id,name' }), g('cost_centers', { select: 'id,name' }), g('positions', { select: 'id,code,title' }), employeesMap()]);
  const m = l => Object.fromEntries(l.map(x => [x.id, x.name])), nm = { department_id: m(ds), grade_id: m(grades), branch_id: m(brs), cost_center_id: m(ccs),
    position_id: Object.fromEntries(pos.map(x => [x.id, x.code + ' · ' + x.title])), manager_id: Object.fromEntries(Object.values(em).map(e => [e.id, e.full_name])) };
  const val = (k, v) => v == null || v === '' ? '—' : esc((nm[k] && nm[k][v]) || v);
  const desc = n => Object.entries(n || {}).map(([k, v]) => esc(tr(EJ_F[k] || k)) + ': ' + val(k, v)).join(' · ');
  box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('السجل الوظيفي والتغييرات المجدولة'))}</h2><a class="btn pri" id="ejnew" href="#/jobhistory?new=${esc(id)}">${esc(tr('جدولة تغيير'))}</a></div>
      ${tbl([{ t: 'من تاريخ', h: h => fdate(h.effective_on) }, { t: 'النوع', h: h => esc(tr({ hire: 'التعيين', baseline: 'الوضع عند بدء السجل', change: 'تغيير' }[h.kind] || h.kind)) },
        { t: 'ما تغيّر', h: h => (h.changed || []).map(k => esc(tr(EJ_F[k] || k)) + ': ' + val(k, h[k])).join(' · ') || `${val('department_id', h.department_id)} · ${esc(uN(h.job_title) || '')}` },
        { t: 'السبب', h: h => esc(uN(h.reason) || '') }], hist, { empty: 'لا يوجد سجل' })}</div>
    <div class="card"><h2>${esc(tr('تغييرات مجدولة'))}</h2>${tbl([{ t: 'تاريخ النفاذ', h: c => fdate(c.effective_on) }, { t: 'التغيير', h: c => desc(c.new) }, { t: 'السبب', h: c => esc(uN(c.reason) || '') }], due, { empty: 'لا توجد تغييرات مجدولة' })}</div>`;
}
// the change history of one employee (0305), 300 entries at a time
const ECH_E = { employees: 'ملف الموظف', contracts: 'العقد', employee_documents: 'المستند', employee_allowances: 'البدل', insurance_members: 'التأمين الطبي' }, ECH_A = { insert: 'إضافة', update: 'تعديل', delete: 'حذف' };
async function empChanges(box, id, rows = []) {
  const last = rows[rows.length - 1], add = await db.rpc('employee_changes', { p_emp: id, p_before: last ? last.id : null, p_limit: 300 }), all = rows.concat(add);
  const lab = typeof UPD_LABEL !== 'undefined' ? UPD_LABEL : {}, F = Object.assign({ basic: 'الراتب الأساسي', housing: 'بدل السكن', transport: 'بدل النقل', department_id: 'القسم', manager_id: 'المدير المباشر', end_date: 'تاريخ انتهاء الخدمة', end_reason: 'سبب الانتهاء', hire_date: 'تاريخ المباشرة', grade_id: 'الدرجة الوظيفية', branch_id: 'الفرع', shift_id: 'الوردية', gosi_new: 'نظام التأمينات' }, lab);
  box.innerHTML = tbl([{ t: 'الوقت', h: x => `<span class="num">${esc(saT(x.at))}</span>` }, { t: 'من', h: x => `<span data-nt>${esc(x.actor)}</span>` }, { t: 'السجل', h: x => `${esc(tr(ECH_E[x.entity] || x.entity))} <span class="badge">${esc(tr(ECH_A[x.action] || x.action))}</span>` },
      { t: 'الحقل', h: x => x.field ? esc(F[x.field] ? tr(F[x.field]) : x.field) : '—' }, { t: 'القيمة السابقة', h: x => `<span data-nt>${esc(x.old_value == null ? '—' : x.old_value)}</span>` }, { t: 'القيمة الجديدة', h: x => `<span data-nt>${esc(x.new_value == null ? '—' : x.new_value)}</span>` }], all, { empty: 'لا توجد تغييرات مسجلة' })
    + (new Set(add.map(x => x.id)).size >= 300 ? `<button type="button" class="btn sm" id="echm">${esc(tr('أقدم'))}</button>` : '');
  if ($('#echm', box)) $('#echm', box).onclick = () => empChanges(box, id, all).catch(er => toast(er.message));
}
/* ----- transfer / promotion (0151): raised about an employee by his direct manager or HR, applied on the final approval ----- */
const MOVE_T = { transfer: 'نقل', promotion: 'ترقية', title: 'تغيير المسمى', raise: 'زيادة في الأجر' };
// pre: an internal application (0394): { cand, title, title_en, dept, jd }: the new job is filled in and the request is tied to it
async function moveRequest(p, pre) {
  let o; try { o = await db.rpc('move_options', { p_company: S.cid, p_emp: p.id }); } catch (e) { toast(e.message); return; }
  const cur = o.current, sel = (name, list, v, none) => `<select name="${name}"><option value="">${esc(tr(none))}</option>${list.map(x => opt(x.id, uN(x.name) + (x.no ? ' · ' + x.no : ''), v || '')).join('')}</select>`;
  const [pj] = pre && pre.jd ? await db.get('job_descriptions', { id: 'eq.' + pre.jd, select: 'grade_id' }).catch(() => []) : [], pdep = pre && pre.dept !== cur.department_id ? pre.dept : '', pgr = pj && pj.grade_id !== cur.grade_id ? pj.grade_id : '';
  const nm = (list, id) => (list.find(x => x.id === id) || {}).name || '—';
  modal(tr('طلب نقل أو ترقية') + ' · ' + uN(cur.name), `<div class="fg">${field('نوع الطلب', `<select name="type">${Object.entries(MOVE_T).map(([k, t]) => opt(k, tr(t), 'promotion')).join('')}</select>`)}
    ${field('تاريخ السريان', `<input type="date" name="eff" value="${today()}">`)}
    ${field('الإدارة الجديدة', sel('dept', o.departments, pdep, 'بدون تغيير') + `<div class="muted small">${esc(tr('الحالية'))}: ${esc(nm(o.departments, cur.department_id))}</div>`)}
    ${field('المسمى الوظيفي الجديد', inp('job', pre ? pre.title : '', `maxlength="120" placeholder="${esc(uN(cur.job_title) || '')}"`))}
    ${field('المسمى بالإنجليزية', inp('job_en', (pre && pre.title_en) || '', `maxlength="120" dir="ltr" placeholder="${esc(cur.job_title_en || '')}"`))}
    ${field('المدير المباشر الجديد', sel('mgr', o.managers, '', 'بدون تغيير') + `<div class="muted small">${esc(tr('الحالي'))}: ${esc(nm(o.managers, cur.manager_id))}</div>`)}
    ${o.branches.length ? field('الفرع الجديد', sel('br', o.branches, '', 'بدون تغيير') + `<div class="muted small">${esc(tr('الحالي'))}: ${esc(nm(o.branches, cur.branch_id))}</div>`) : ''}
    ${o.grades.length ? field('الدرجة الجديدة', sel('gr', o.grades, pgr, 'بدون تغيير') + `<div class="muted small">${esc(tr('الحالية'))}: ${esc(nm(o.grades, cur.grade_id))}</div>`) : ''}
    ${field('الراتب الأساسي الجديد', `<input name="basic" type="number" step="0.01" min="${n0(cur.basic)}" placeholder="${moneyN(cur.basic)}">`)}
    ${field('بدل السكن الجديد', `<input name="housing" type="number" step="0.01" min="${n0(cur.housing)}" placeholder="${moneyN(cur.housing)}">`)}
    ${field('بدل النقل الجديد', `<input name="transport" type="number" step="0.01" min="${n0(cur.transport)}" placeholder="${moneyN(cur.transport)}">`)}
    ${field('سبب الطلب', `<textarea name="why" rows="2" maxlength="500">${pre ? esc(tr('تقدّم للوظيفة الداخلية') + ' «' + pre.title + '»') : ''}</textarea>`, 'wide')}
    <p class="muted small wide" style="margin:0">${esc(tr('اترك الحقل فارغا إذا لم يتغير. الطلب لا يخفض الأجر، ويمر على الموارد البشرية ثم الاعتماد حسب مسار المنشأة، ويُطبَّق على ملف الموظف عند الاعتماد النهائي.'))}</p></div>`,
    { ok: 'إرسال', onOk: async f => {
      if (!(f.why || '').trim()) throw new Error(tr('اكتب سبب الطلب'));
      const num = v => v === '' || v == null ? null : +v;
      const file = (from, payload) => pre ? db.rpc('internal_move', { p_cand: pre.cand, p_from: from, p_payload: payload }) : db.rpc('request_file', { p_company: S.cid, p_emp: p.id, p_kind: 'move', p_from: from, p_note: null, p_payload: payload });
      await file(f.eff, { type: f.type, department_id: blank(f.dept), job_title: blank(f.job), job_title_en: blank(f.job_en), manager_id: blank(f.mgr),
        branch_id: blank(f.br), grade_id: blank(f.gr), basic: num(f.basic), housing: num(f.housing), transport: num(f.transport), reason: f.why.trim() });
      toast(tr('أُرسل الطلب')); route(); } });
}
// the request detail: before → after
function moveBox(r) {
  const p = r.payload || {}, n = p.new || {}, o = p.old || {}, nm = p.names || {};
  const rows = [['department_id', 'الإدارة', nm.old_department, nm.department], ['job_title', 'المسمى الوظيفي', o.job_title, n.job_title], ['manager_id', 'المدير المباشر', nm.old_manager, nm.manager],
    ['branch_id', 'الفرع', nm.old_branch, nm.branch], ['grade_id', 'الدرجة', nm.old_grade, nm.grade], ['basic', 'الراتب الأساسي', money(o.basic), money(n.basic)],
    ['housing', 'بدل السكن', money(o.housing), money(n.housing)], ['transport', 'بدل النقل', money(o.transport), money(n.transport)]].filter(x => x[0] in n);
  return `<div class="card" style="margin:10px 0;padding:10px 12px"><b class="small">${esc(tr(MOVE_T[p.type] || 'نقل'))}</b> <span class="muted small">${esc(tr('تاريخ السريان'))} ${fdate(r.from_date)}${p.by ? ' · ' + esc(tr('رفعه')) + ' <span data-nt>' + esc(p.by) + '</span>' : ''}</span>
    <div class="tw"><table><thead><tr><th></th><th>${esc(tr('الحالي'))}</th><th>${esc(tr('الجديد'))}</th></tr></thead><tbody>${rows.map(([k, t, a, b]) => `<tr><td class="muted">${esc(tr(t))}</td><td${k === 'job_title' ? ' data-nt' : ''}>${['basic', 'housing', 'transport'].includes(k) ? a : esc(a || '—')}</td><td${k === 'job_title' ? ' data-nt' : ''}><b>${['basic', 'housing', 'transport'].includes(k) ? b : esc(b || '—')}</b></td></tr>`).join('')}</tbody></table></div>
    ${p.reason ? `<div class="small">${esc(tr('السبب'))}: <span data-nt>${esc(p.reason)}</span></div>` : ''}<div class="muted small">${esc(tr('يُطبَّق على ملف الموظف عند الاعتماد النهائي، ويُسجَّل تغيير الأجر في سجل الرواتب بتاريخ السريان.'))}</div></div>`;
}

// 0426: the claims for more employees that Waad approved (the company's owner and admins)
const seatBillsCard = b => `<div class="card" id="seatb"><h2>${esc(tr('مطالبات زيادة الموظفين'))}</h2>${tbl([{ t: 'الرقم', h: x => `<span class="num">${esc(x.no)}</span>` }, { t: 'التاريخ', h: x => `<span class="num">${esc(x.on)}</span>` },
  { t: 'الموظفون', r: 1, h: x => `<span class="num">${+x.employees}</span>` }, { t: 'الفرق شهريا', r: 1, h: x => money(x.month) }, { t: 'المطلوب', r: 1, h: x => x.status === 'applied' ? esc(tr('يضاف إلى الأقساط القادمة')) : `<b>${money(x.amount)}</b>` },
  { t: 'الحالة', h: x => `<span class="badge ${x.status === 'issued' ? 'wait' : 'ok'}">${esc(tr(x.status === 'issued' ? 'بانتظار السداد' : x.status === 'paid' ? 'مسددة' : 'معتمدة'))}</span>` }], b, { search: false })}
  <p class="small muted" style="margin-bottom:0">${esc(tr('المبلغ عن الأيام المتبقية من اشتراكك. بعد السداد تصدر الفاتورة برقمها وتظهر في فواتير اشتراك وعد.'))}</p></div>`;
// more employees than the plan covers: what it costs for the rest of the subscription, and the request to Waad in one step
function seatsOpen() {
  const p = S.plan, s = S.sub || {}, once = s.bill_mode !== 'instalments', days = s.sub_ends ? Math.round((new Date(s.sub_ends + 'T12:00:00Z') - new Date(today() + 'T12:00:00Z')) / 864e5) : 0;
  const d = modal(tr('زيادة عدد الموظفين'), `<p class="small">${esc(tr('موظفوك الآن'))}: <b class="num">${+p.employees}</b> · ${esc(tr('المشمول في الباقة'))}: <b class="num">${+p.included}</b>${+p.max ? ` · ${esc(tr('الحد الأعلى للموظفين'))}: <b class="num">${+p.max}</b>` : ''}</p>
    ${field('كم موظفا تريد إضافته؟', inp('add', 10, 'type="number" min="1" max="100000" required'))}<div id="seatout" class="card" style="margin:8px 0"></div>
    <p class="small muted">${esc(tr('تقدير قبل إصدار المطالبة. يصل طلبك إلى إدارة وعد برقم متابعة، وبعد اعتمادها تظهر المطالبة في الإعدادات.'))}</p>`, { ok: tr('أرسل الطلب'), onOk: async f => {
      const n = Math.floor(+f.add); if (!(n > 0)) throw new Error(tr('اكتب عدد الموظفين')); const c = seatCost(p, n, days, once);
      await db.rpc('seat_request', { p_company: S.cid, p_add: n, p_body: ['الموظفون الآن: ' + p.employees, 'الزيادة المطلوبة: ' + n, 'المشمول في الباقة: ' + p.included, c.over ? 'العدد الجديد أعلى من حد الباقة (' + p.max + ')' : 'تكلفة الزيادة شهريا: ' + c.month + ' ريال', c.over || !days ? '' : 'عن الأيام المتبقية (' + days + '): ' + c.left + ' ريال'].filter(Boolean).join('\n') }); toast(tr('وصل طلبك إلى إدارة وعد')); } });
  const draw = () => { const n = Math.floor(+$('#mform', d).elements.add.value) || 0, c = seatCost(p, Math.max(0, n), days, once);
    $('#seatout', d).innerHTML = c.over ? `<p class="bad">${esc(tr('العدد الجديد أعلى من حد باقتك، والأنسب الترقية إلى باقة أكبر.'))}</p>` : !c.more ? `<p>${esc(tr('العدد الجديد ضمن المشمول في باقتك: لا تكلفة إضافية.'))}</p>`
      : `<p>${esc(tr('فوق المشمول'))}: <b class="num">${c.more}</b> × ${money(p.extra)} = <b>${money(c.month)}</b> ${esc(tr('شهريا'))}</p>${days > 0 ? `<p>${esc(tr('عن الأيام المتبقية من اشتراكك'))} (<span class="num">${days}</span>): <b>${money(c.left)}</b></p>` : ''}`; };
  $('#mform', d).elements.add.oninput = draw; draw();
}
