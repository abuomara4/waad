void 'v';   // not strict, as inside the page
'use strict';
/* ===== 0358 (loaded when opened): who sees the national ID, the IBAN and pay (#/fieldprivacy, the owner decides, the database enforces),
   and the layout of the body of invoices and letters (#/doclayout). Rules: priv58pure.js; printing: letters.js dlApply ===== */
const P58_KINDS = [['id', 'رقم الهوية والإقامة'], ['iban', 'الآيبان'], ['pay', 'الأجور']];
const P58_ROLES = [['admin', 'مدير النظام', 'يدير إعدادات المنشأة وبريدها، فالإخفاء عنه يقلل الاطلاع ولا يمنع من يتعمده.'], ['hr', 'الموارد البشرية', 'إخفاء الأجور عنها يوقف لديها المسير ونهاية الخدمة والعروض الوظيفية.'],
  ['finance', 'المدير المالي', 'إخفاء الأجور أو الآيبان عنه يوقف لديه اعتماد المسير وملف البنك.'], ['payroll', 'من له صلاحية مسيرات الرواتب', 'محاسب أو غيره أُعطي عرض المسيرات أو إعدادها.'],
  ['other', 'غيرهم ممن يفتح ملفات الموظفين', 'مثل من أُعطي «عرض ملفات الموظفين»، والمدير المباشر في طلبات فريقه.'], ['branch', 'من حُصر في فروع محددة', 'مدير الفرع مثلا: لا يرى أكثر مما تختاره هنا، مهما كان دوره أو إذنه.']];
const P58_LV = [['full', 'يراه كاملا'], ['reveal', 'مخفي، ويُظهره لموظف واحد ويُسجَّل'], ['mask', 'مخفي']];
VIEWS['#/fieldprivacy'] = async page => {
  if (!has('owner', 'admin')) { page.innerHTML = `<div class="empty">${esc(tr('للمالك ومدير النظام فقط'))}</div>`; return; }
  const r = await db.rpc('field_privacy_get', { p_company: S.cid }), m = r.matrix || {}, val = (k, c) => (m[k] || {})[c] || 'full', dis = r.can ? '' : ' disabled';
  page.innerHTML = `<div class="head"><div><a href="#/secaudit?t=privacy" class="small back">${esc(tr('الأمان والتدقيق'))}</a><h1>${esc(tr('من يرى الهوية والآيبان والأجور'))}</h1>
      <div class="muted">${esc(tr('تُخفى القيمة في قاعدة البيانات نفسها: في ملفات الموظفين ومستنداتهم وطلباتهم والمسيرات والتقارير والتصدير. وما لا يشمله الإخفاء مكتوب أسفل الصفحة. المالك يرى كل شيء، وكل موظف يرى بياناته كاملة.'))}</div></div></div>
    ${r.can ? '' : `<div class="note" style="margin-bottom:12px">${esc(tr('يغيّر هذا الإعداد المالك وحده.'))}</div>`}
    <form id="fpf">${P58_ROLES.map(([c, t, d]) => `<div class="card"><h2 style="margin:0">${esc(tr(t))}</h2><p class="muted small" style="margin:4px 0 8px">${esc(tr(d))}</p>
      <div class="fg fpx">${P58_KINDS.map(([k, kt]) => field(kt, `<select name="${k}_${c}" aria-label="${esc(tr(kt) + ' · ' + tr(t))}"${dis}>${P58_LV.map(([v, lt]) => opt(v, tr(lt), val(k, c))).join('')}</select>`)).join('')}</div></div>`).join('')}
      <div class="card"><h2 style="margin:0">${esc(tr('قبل الحفظ'))}</h2><ul class="small" style="line-height:1.9;margin:8px 0">
        <li>${esc(tr('من أُخفي عنه بيان لا يجهز به ملفا كاملا: ملف حماية الأجور وملف البنك وتقارير الأجور تحتاج «يراه كاملا».'))}</li>
        <li>${esc(tr('يضيف موظفا جديدا ويكتب رقمه وآيبانه وأجره، ثم تُخفى عنه بعد الحفظ. وحفظ النموذج لا يغيّر الرقم المخفي.'))}</li>
        <li>${esc(tr('من أُخفي عنه بيان لا ينشئ دخولا لموظف، ولا يعيد كلمة مروره، ولا يعطي غيره صلاحية ترى أكثر منه: هذه للمالك أو لمن يرى كل البيانات.'))}</li>
        <li>${esc(tr('استثناء شخص بعينه: أعطه إذن «البيانات الحساسة» من تبويب الخصوصية والتصدير.'))}</li>
        <li>${esc(tr('لا يشمل الإخفاء: القيود المحاسبية والسندات والقوائم المالية ومنها مصروف الرواتب، والسلف والعمولات، والميزانيات والخطط، وتكلفة المخزون والمنتجات، وصور الهويات والعقود المرفقة، وما كُتب في الملاحظات.'))}</li>
        <li>${esc(tr('إذا غيّر بريد الموظف أو جواله من أُخفيت عنه الأجور، لا تصل إليه قسيمة ولا رابط خطاب ولا بيانات دخول حتى يؤكده الموظف أو المالك أو من يرى الأجور.'))}</li>
        <li>${esc(tr('عند إخفاء الأجور عن أحد تُمسح مبالغ الرواتب التي نُسخت إلى نتائج الأهداف، ولا تُنسخ إليها بعد ذلك. ويبقى مؤشر الرواتب نفسه لمن يرى الأجور.'))}</li>
        <li>${esc(tr('يُسجَّل كل إظهار لبيان مخفي. أما من يراه كاملا فلا يُسجَّل كل اطلاع له.'))}</li></ul>
        <div id="fpe"></div>${r.can ? `<div class="row" style="gap:8px"><button class="btn pri" id="fps">${esc(tr('حفظ'))}</button><button type="button" class="btn" id="fpr">${esc(tr('إظهار الكل كما كان'))}</button></div>` : ''}
        ${r.at ? `<p class="muted small" style="margin-bottom:0">${esc(tr('آخر تغيير'))}: ${fdate(r.at)} · ${esc(r.by || '')}</p>` : `<p class="muted small" style="margin-bottom:0">${esc(tr('لم يُخفَ شيء بعد: كل من له الصلاحية يرى كما كان.'))}</p>`}</div></form>`;
  const send = async mx => { await db.rpc('field_privacy_set', { p_company: S.cid, p_matrix: mx }); toast(tr('تم الحفظ. من هو داخل الآن يراه بعد تحديث الصفحة.')); route(); };
  if (r.can) $('#fpf', page).onsubmit = async ev => { ev.preventDefault(); const f = formData(ev.target), mx = {}; P58_KINDS.forEach(([k]) => { mx[k] = {}; P58_ROLES.forEach(([c]) => mx[k][c] = f[k + '_' + c]); });
    if (mx.pay.hr !== 'full' && mx.pay.finance !== 'full' && mx.pay.payroll !== 'full' && !await confirmBox(tr('لا أحد يجهز الرواتب'), tr('أخفيت الأجور عن الموارد البشرية والمالية ومن يعد المسير، فلا يجهز الرواتب إلا المالك. متابعة؟'), tr('حفظ'))) return;
    try { await busy($('#fps', page), () => send(mx)); } catch (e) { showErr($('#fpe', page), e); } };
  if ($('#fpr', page)) $('#fpr', page).onclick = async () => { if (!await confirmBox(tr('إظهار الكل كما كان'), tr('يعود كل من له الصلاحية يرى الهوية والآيبان والأجور كاملة.'), tr('إظهار الكل'))) return; try { await send({}); } catch (e) { showErr($('#fpe', page), e); } };
};

/* ---------- an address or a number changed by someone from whom pay is hidden: payslips and private links wait for a yes (mail_holds) ---------- */
VIEWS['#/mailholds'] = async page => {
  const r = await db.rpc('mail_holds_list', { p_company: S.cid }), mine = r.filter(x => x.mine), oth = r.filter(x => !x.mine);
  const btn = (x, i) => `<button type="button" class="btn sm pri" data-ok="${i}">${esc(tr(x.mine ? 'نعم، هذا لي' : 'صحيح'))}</button>`, ph = v => v ? (/^[1-9]\d{8}$/.test(v) ? '0' + v : v) : '';
  const two = (m, p) => [m, ph(p)].filter(Boolean).map(v => `<div class="num" dir="ltr" style="text-align:start">${esc(v)}</div>`).join('') || '—';
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('بريد وجوال بانتظار التأكيد'))}</h1><div class="muted">${esc(tr('حين يغيّر بريد الموظف أو جواله شخص أُخفيت عنه الأجور، لا تُرسل إليه قسيمة ولا تقرير ولا رابط خطاب ولا بيانات دخول حتى يؤكده الموظف أو المالك أو من يرى الأجور. وكذلك جوال المرشح قبل إرسال العرض.'))}</div></div></div>
    ${mine.map(x => `<div class="card"><p style="margin-top:0">${esc(tr('المسجل لك الآن'))} · ${fdate(x.at)}</p>${two(x.email, x.phone)}<p>${btn(x, r.indexOf(x))}</p><p class="muted small">${esc(tr('إن لم يكن لك فلا تؤكده، وأرسل الصحيح من «ملفي» ← طلب تعديل بيانات.'))}</p></div>`).join('')}
    ${oth.length ? `<div class="card" id="mhl">${tbl([{ t: 'الاسم', h: x => `<span data-nt>${esc(x.name || '')}</span> <span class="muted num small">${esc(x.no || '')}</span>${x.cand ? ' ' + bdg('مرشح', '') : ''}` }, { t: 'الجديد', h: x => two(x.email, x.phone) }, { t: 'السابق', h: x => two(x.old, x.old_phone) },
      { t: 'غيّره', h: x => `<span data-nt>${esc(x.by || '')}</span> <span class="small muted">${fdate(x.at)}</span>` }, { t: '', h: x => btn(x, r.indexOf(x)) }], oth, {})}<p class="muted small">${esc(tr('إن كان خطأ فصححه في ملف الموظف أو المرشح.'))}</p></div>` : ''}
    ${r.length ? '' : `<div class="empty">${esc(tr('لا يوجد بريد أو جوال ينتظر التأكيد'))}</div>`}`;
  $$('[data-ok]', page).forEach(b => b.onclick = async () => { const x = r[+b.dataset.ok]; try { await busy(b, () => db.rpc('mail_hold_ok', { p_emp: x.emp, p_seen: [x.email, x.phone].filter(Boolean) })); toast(tr('تم التأكيد')); route(); if (typeof drawBell === 'function') drawBell(); } catch (e) { toast(e.message); } });
};

/* ---------- the layout designer ---------- */
// sample documents, used until the company has one of its own (marked as an example)
const p58Letter = en => ({ company_id: S.cid, kind: 'salary', lang: en ? 'en' : 'ar', ref_no: 'HR-0001', addressee: null, verify_token: null, data: { date: today(), company: S.company || {}, en: { name: 'Example Employee', job: 'Accountant' },
  employee: { full_name: 'موظف للمثال', job_title: 'محاسب', gender: 'm', is_saudi: true, national_id: '1000000000', hire_date: '2022-01-01' }, wage: { basic: 6000, housing: 1500, transport: 500, other: 0, gross: 8000 } } });
async function p58Doc(kind, en, many) {
  if (kind === 'letter') { const [l] = await db.get('letters', { company_id: 'eq.' + S.cid, lang: 'eq.' + (en ? 'en' : 'ar'), order: 'issued_at.desc', limit: 1 }).catch(() => []); return { real: !!l && !(l.fp_hidden || []).length, html: lay => dlApply('letter', p58Std(() => letterHtml(l && !(l.fp_hidden || []).length ? l : p58Letter(en), {})), { lay, en }) }; }
  if (typeof salesSet === 'function') await salesSet().catch(() => null);
  const [d] = await db.get('sales_invoices', { company_id: 'eq.' + S.cid, status: 'eq.posted', order: 'date.desc,no.desc', limit: 1 }).catch(() => []);
  let a = null;
  if (d) { const [lines, [party], items, acc] = await Promise.all([db.get('sales_invoice_lines', { invoice_id: 'eq.' + d.id, order: 'id' }).catch(() => []), db.get('parties', { id: 'eq.' + d.party_id }).catch(() => []), db.get('items', { company_id: 'eq.' + S.cid, select: 'id,code,name,name_en' }).catch(() => []), db.get('accounts', { company_id: 'eq.' + S.cid, select: 'code,name' }).catch(() => [])]);
    if (lines.length) a = { doc: d, lines, party, im: Object.fromEntries(items.map(x => [x.id, x])), am: Object.fromEntries(acc.map(x => [x.code, x.name])) }; }
  const real = !!a;
  if (!a) a = { doc: { no: 'INV-0001', date: today(), created_at: new Date().toISOString(), due_date: today(), subtotal: 300, vat: 45, total: 345, status: 'posted', note: tr('مثال للمعاينة') }, party: { name: 'عميل للمثال', name_en: 'Example customer', vat_no: '300000000000003', cr_no: '1010000000', city: 'الرياض' },
    im: { s1: { code: 'A-1', name: 'صنف للمثال', name_en: 'Example item' } }, am: {}, lines: [1, 2, 3].map(i => ({ item_id: 's1', qty: i, unit_price: 50, amount: 50 * i, vat_rate: 15, vat: 7.5 * i })) };
  if (many) a = Object.assign({}, a, { lines: Array.from({ length: 60 }, (_, i) => a.lines[i % a.lines.length]) });
  return { real, html: lay => dlApply('invoice', p58Std(() => invoiceSheet(Object.assign({ key: 'sales', paid: 0 }, a))), { lay }) };
}
// the standard sheet, whatever layout is saved
const p58Std = f => { const c = S.company, k = c && c.doc_layouts; if (c) c.doc_layouts = {}; try { return f(); } finally { if (c) c.doc_layouts = k; } };
VIEWS['#/doclayout'] = async (page, arg, q) => {
  const can = { invoice: has('owner', 'admin', 'finance'), letter: has('owner', 'admin', 'hr') };
  const kind = arg === 'letter' || arg === 'invoice' ? arg : can.invoice ? 'invoice' : 'letter';
  if (!can[kind]) { page.innerHTML = `<div class="empty">${esc(tr('تصميم الفاتورة للمالك والمالية، وتصميم الخطابات للمالك والموارد البشرية.'))}</div>`; return; }
  const saved = () => ((S.company || {}).doc_layouts || {})[kind], B = DL_BLOCKS[kind], inv = kind === 'invoice';
  let l = saved() ? dlClean(kind, saved()) : dlDefault(kind), sel = inv ? 'seller' : 'body', en = LANG === 'en', many = false, fine = false, dirty = false, src = null; const past = [];
  page.innerHTML = `<div class="head"><div><a href="#/settings" class="small back">${esc(tr('الإعدادات'))}</a><h1>${esc(tr('تصميم الفاتورة والخطابات'))}</h1><div class="muted">${esc(tr('حرّك كل جزء وغيّر حجمه على ورقة A4. البيانات النظامية تبقى ظاهرة دائما، وإن طال النص نزل ما تحته ولا يُغطى شيء.'))}</div></div></div>
    <nav class="tabs ctabs" style="margin-bottom:12px">${[['invoice', 'الفاتورة الضريبية'], ['letter', 'الخطابات']].filter(([k]) => can[k]).map(([k, t]) => `<a href="#/doclayout/${k}" class="${k === kind ? 'on' : ''}">${esc(tr(t))}</a>`).join('')}</nav>
    <div class="dlw"><div class="card" style="min-width:0"><div id="dlst"></div><div class="dlp" id="dlp" role="group" aria-label="${esc(tr('ورقة التصميم'))}"></div>
        <p class="muted small" id="dlkh">${esc(tr('بالفأرة أو اللمس: اسحب الجزء، ومن زاويته غيّر حجمه. بلوحة المفاتيح: اختر الجزء ثم الأسهم للتحريك، ومع Shift لتغيير الحجم.'))}</p></div>
      <div style="min-width:0"><div class="card" id="dlf"></div><div class="card" id="dlo"></div></div></div>
    <div class="card"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap"><h2 style="margin:0">${esc(tr('معاينة'))} <span class="badge" id="dlreal"></span></h2><div class="row" style="gap:8px;flex-wrap:wrap">
        ${inv ? `<label class="row small" style="gap:6px"><input type="checkbox" id="dlm" style="width:auto"> ${esc(tr('60 سطرا (فاتورة طويلة)'))}</label>` : `<select id="dll" aria-label="${esc(tr('لغة الخطاب'))}">${opt('ar', 'العربية', en ? 'en' : 'ar')}${opt('en', 'English', en ? 'en' : 'ar')}</select>`}<button type="button" class="btn sm" id="dlpr">${esc(tr('طباعة تجربة'))}</button></div></div>
      <div class="dlpv" id="dlv" style="margin-top:10px"></div></div>`;
  const P = $('#dlp', page), blk = k => l.blocks.find(b => b.k === k), step = () => fine ? 1 : DL_STEP, rtl = () => inv || !en, nm = k => tr(B[k].t);
  const change = nl => { past.push(l); if (past.length > 50) past.shift(); l = nl; dirty = true; draw(); };
  const issues = () => dlIssues(kind, l);
  const draw = () => {
    const w = P.clientWidth || 320, k = w / DL_W, is = issues(), bad = new Set(is.flatMap(i => [i.a, i.b])), foc = document.activeElement && P.contains(document.activeElement);
    P.dir = rtl() ? 'rtl' : 'ltr'; P.style.height = DL_H * k + 'px'; P.style.backgroundSize = `${DL_STEP * k}px ${DL_STEP * k}px`;
    P.innerHTML = l.blocks.filter(b => b.on).map(b => `<button type="button" class="dlb${B[b.k].must ? ' must' : ''}${b.k === sel ? ' on' : ''}${bad.has(b.k) ? ' bad' : ''}" data-k="${b.k}" aria-pressed="${b.k === sel}" aria-label="${esc(`${nm(b.k)}، ${tr('من البداية')} ${b.x}، ${tr('من الأعلى')} ${b.y}، ${tr('العرض')} ${b.w}، ${tr('الارتفاع')} ${b.h}`)}" style="inset-inline-start:${b.x * k}px;top:${b.y * k}px;width:${b.w * k}px;height:${b.h * k}px"><span>${esc(nm(b.k))}</span><span class="dlh" data-h="${b.k}" aria-hidden="true"></span></button>`).join('');
    if (foc) { const f = $(`[data-k="${sel}"]`, P); if (f) f.focus({ preventScroll: true }); }
    const st = $('#dlst', page);
    st.innerHTML = is.length ? `<div class="err" role="alert">${is.slice(0, 3).map(i => esc(i.t === 'over' ? `${nm(i.a)} ${tr('فوق')} ${nm(i.b)}` : `${nm(i.a)}: ${tr('لا يوضع شيء بجانب جدول البنود لأنه يطول مع السطور')}`)).join('<br>')}</div>`
      : `<div class="${saved() && saved().on && !dirty ? 'note' : 'muted small'}" style="margin-bottom:8px" role="status">${esc(tr(dirty ? 'تغييرات لم تُحفظ بعد' : saved() && saved().on ? 'هذا التصميم يُطبَّق على ما يُطبع ويُرسل' : 'يُطبع الآن بالقالب القياسي'))}</div>`;
    const b = blk(sel), d = B[sel];
    $('#dlf', page).innerHTML = `<div class="fg">${field('الجزء', `<select id="dls">${l.blocks.map(x => opt(x.k, nm(x.k) + (x.on ? '' : ' (' + tr('مخفي') + ')'), sel)).join('')}</select>`, 'wide')}
      ${[['x', 'من بداية السطر (ملم)', 0, DL_W - b.w], ['y', 'من الأعلى (ملم)', 0, DL_H - b.h], ['w', 'العرض (ملم)', d.min[0], DL_W], ['h', 'الارتفاع (ملم)', d.min[1], DL_H]].map(([n, t, a, z]) => field(t, `<input type="number" data-n="${n}" min="${a}" max="${z}" step="1" value="${b[n]}" inputmode="numeric">`)).join('')}
      ${d.free ? field('النص بالعربية', `<textarea data-tx="ar" rows="2" maxlength="600">${esc(b.ar || '')}</textarea>`, 'wide') + field('النص بالإنجليزية', `<textarea data-tx="en" rows="2" maxlength="600" dir="ltr">${esc(b.en || '')}</textarea>`, 'wide') : ''}</div>
      ${d.must ? `<p class="small muted" style="margin:8px 0 0">${esc(tr(inv ? 'بيان نظامي في الفاتورة: يتحرك ويكبر ولا يُخفى.' : 'لا يكتمل الخطاب بدونه: يتحرك ويكبر ولا يُخفى.'))}</p>` : `<label class="row small" style="gap:6px;margin-top:8px"><input type="checkbox" id="dlon" style="width:auto"${b.on ? ' checked' : ''}> ${esc(tr('إظهار هذا الجزء'))}</label>`}`;
    $('#dls', page).onchange = ev => { sel = ev.target.value; draw(); };
    $$('[data-n]', page).forEach(i => i.onchange = () => { if (i.value !== '') change(dlSet(kind, l, sel, { [i.dataset.n]: +i.value })); });
    $$('[data-tx]', page).forEach(i => i.onchange = () => change(dlSet(kind, l, sel, { [i.dataset.tx]: i.value })));
    if ($('#dlon', page)) $('#dlon', page).onchange = ev => change(dlSet(kind, l, sel, { on: ev.target.checked }));
    $('#dlo', page).innerHTML = `${inv ? `<b class="small">${esc(tr('أعمدة جدول البنود'))}</b><label class="row small" style="gap:6px;margin-top:6px"><input type="checkbox" data-c="code" style="width:auto"${l.cols.code ? ' checked' : ''}> ${esc(tr('رمز الصنف'))}</label>
        <label class="row small" style="gap:6px"><input type="checkbox" data-c="total" style="width:auto"${l.cols.total ? ' checked' : ''}> ${esc(tr('الإجمالي شامل الضريبة لكل سطر'))}</label><p class="muted small" style="margin:4px 0 10px">${esc(tr('البند والكمية والسعر والمبلغ ونسبة الضريبة ومبلغها أعمدة ثابتة في الفاتورة الضريبية.'))}</p>` : ''}
      ${field('حجم الخط', `<select id="dlz">${[[9, 'صغير'], [10, 'عادي'], [11, 'كبير']].map(([v, t]) => opt(v, tr(t), l.size)).join('')}</select>`)}
      <label class="row small" style="gap:6px;margin:8px 0"><input type="checkbox" id="dlfi" style="width:auto"${fine ? ' checked' : ''}> ${esc(tr('تحريك دقيق (1 ملم بدل 5)'))}</label><div id="dler"></div>
      <div class="row" style="gap:8px;flex-wrap:wrap"><button type="button" class="btn pri" id="dlsv"${is.length ? ' disabled' : ''}>${esc(tr('حفظ وتطبيق'))}</button><button type="button" class="btn" id="dlu"${past.length ? '' : ' disabled'}>${esc(tr('تراجع عن آخر تغيير'))}</button><button type="button" class="btn" id="dlrs">${esc(tr('القالب القياسي'))}</button></div>`;
    $$('[data-c]', page).forEach(c => c.onchange = () => change(dlClean(kind, Object.assign({}, l, { cols: Object.assign({}, l.cols, { [c.dataset.c]: c.checked }) }))));
    $('#dlz', page).onchange = ev => change(dlClean(kind, Object.assign({}, l, { size: +ev.target.value }))); $('#dlfi', page).onchange = ev => { fine = ev.target.checked; };
    $('#dlu', page).onclick = () => { l = past.pop(); dirty = true; draw(); };
    $('#dlsv', page).onclick = async ev => { try { const r = await busy(ev.target, () => db.rpc('doc_layout_set', { p_company: S.cid, p_kind: kind, p_layout: Object.assign({}, l, { on: true }) })); S.company.doc_layouts = r || {}; dirty = false; past.length = 0; toast(tr('تم الحفظ')); draw(); } catch (e) { showErr($('#dler', page), e); } };
    $('#dlrs', page).onclick = async () => { if (!await confirmBox(tr('القالب القياسي'), tr('يُحذف تصميمك وتعود الطباعة بقالب وعد القياسي.'), tr('العودة للقياسي'))) return;
      try { if (saved()) { const r = await db.rpc('doc_layout_set', { p_company: S.cid, p_kind: kind, p_layout: null }); S.company.doc_layouts = r || {}; } l = dlDefault(kind); past.length = 0; dirty = false; toast(tr('عاد القالب القياسي')); draw(); } catch (e) { showErr($('#dler', page), e); } };
    preview();
  };
  const sheet = () => { const w = document.createElement('div'); w.innerHTML = src.html(Object.assign({}, l, { on: true })); return w.firstElementChild; };
  const preview = () => { const v = $('#dlv', page); if (!src || !v || issues().length) return; const n = sheet(), box = document.createElement('div'); box.className = 'dlpr';
    box.appendChild(n); v.replaceChildren(box); const z = Math.min(1, (v.clientWidth - 2) / box.offsetWidth); box.style.zoom = z; };
  const load = async () => { src = await p58Doc(kind, en, many); if (!page.isConnected) return; $('#dlreal', page).textContent = tr(src.real ? inv ? 'آخر فاتورة لديك' : 'آخر خطاب لديك' : 'بيانات للمثال'); preview(); };
  P.addEventListener('keydown', ev => { const k = ev.target.dataset && ev.target.dataset.k, a = { ArrowUp: [0, -1], ArrowDown: [0, 1], ArrowLeft: [-1, 0], ArrowRight: [1, 0] }[ev.key]; if (!k || !a) return; ev.preventDefault(); sel = k;
    const dx = a[0] * (rtl() ? -1 : 1) * step(), dy = a[1] * step(); change(ev.shiftKey ? dlSize(kind, l, k, dx, dy, step()) : dlMove(kind, l, k, dx, dy, step())); });
  P.addEventListener('focusin', ev => { const k = ev.target.dataset && ev.target.dataset.k; if (k && k !== sel) { sel = k; draw(); } });
  P.addEventListener('pointerdown', ev => { const t = ev.target.closest('[data-k]'); if (!t) return; ev.preventDefault(); const k = t.dataset.k, size = !!ev.target.dataset.h, x0 = ev.clientX, y0 = ev.clientY, from = l, u = (P.clientWidth || 320) / DL_W, sg = rtl() ? -1 : 1; let last = from; sel = k; draw(); { const f = $(`[data-k="${k}"]`, P); if (f) f.focus({ preventScroll: true }); }
    const move = e => { const dx = (e.clientX - x0) / u * sg, dy = (e.clientY - y0) / u, nl = size ? dlSize(kind, from, k, dx, dy, step()) : dlMove(kind, from, k, dx, dy, step()), b = nl.blocks.find(x => x.k === k), el = $(`[data-k="${k}"]`, P); last = nl; if (el) { el.style.insetInlineStart = b.x * u + 'px'; el.style.top = b.y * u + 'px'; el.style.width = b.w * u + 'px'; el.style.height = b.h * u + 'px'; } };
    const up = () => { window.removeEventListener('pointermove', move); window.removeEventListener('pointerup', up); window.removeEventListener('pointercancel', up); if (JSON.stringify(last) !== JSON.stringify(from)) change(last); };
    window.addEventListener('pointermove', move); window.addEventListener('pointerup', up); window.addEventListener('pointercancel', up); });
  if ($('#dlm', page)) $('#dlm', page).onchange = ev => { many = ev.target.checked; load(); }; if ($('#dll', page)) $('#dll', page).onchange = ev => { en = ev.target.value === 'en'; draw(); load(); };
  $('#dlpr', page).onclick = () => { if (!src || issues().length) return toast(tr('أصلح التداخل أولا')); const n = sheet(); if (inv) printWith(n, '@page{size:A4 portrait;margin:12mm}'); else printSheet(n); };
  const rs = () => { if (!page.isConnected) { window.removeEventListener('resize', rs); return; } draw(); }; window.addEventListener('resize', rs);
  draw(); await load();
};
