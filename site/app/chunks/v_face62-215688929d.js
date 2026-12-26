void 'v';   // not strict, as inside the page
'use strict';
/* ===== 0362 face matching at the punch — the screens (loaded on first visit, build.py LAZY_VIEWS; engine and hooks in face62w.js)
   #/myface    the employee: what it is, consent or not, the photo, withdrawal; and the punch without a photo
   #/facecfg   the company: the switch and its notice, the branches, who sees the photos, one person at a time */
const F62_R = { match: ['مطابق', 'ok'], different: ['مختلف', 'bad'], unclear: ['غير واضح', 'wait'], unchecked: ['لم تُفحص', ''] };
const F62_E = { no_face: 'لم يظهر وجه في الصورة. قف في مكان مضيء وانظر إلى الكاميرا.', many_faces: 'ظهر أكثر من وجه في الصورة. التقطها وحدك.', small: 'الوجه بعيد. قرّب الجوال ثم أعد الصورة.', weak: 'الصورة غير واضحة. أعد التقاطها في مكان مضيء.' };
const F62_COV = { all: 'صور الجميع', f: 'صور الموظفات', m: 'صور الموظفين' };
const F62_LAW = 'السمات الحيوية التي تحدد الهوية بيانات حساسة (نظام حماية البيانات الشخصية، المادة 1)، ومعالجتها بالموافقة تحتاج موافقة صريحة (اللائحة التنفيذية، المادة 11)، ولصاحبها الرجوع عنها في أي وقت (المادة 12).';
const F62_WAY = { phone: 'جوال الموظف', kiosk: 'كشك الحضور بالرقم والرمز', device: 'جهاز البصمة' };
// the ways that work for this person now; for HR also what is missing and where to switch it on
function f62Ways(w, hr) {
  const a = [];
  if (w.phone) a.push(tr(w.place ? 'من الجوال داخل مواقع العمل' : 'من الجوال'));
  if (w.kiosk) a.push(tr(w.pin ? 'من كشك الحضور بالرقم والرمز' : hr ? 'من كشك الحضور، وينقصه رمز يضعه الموظف من صفحة حضوره أو تضعه أنت' : 'من كشك الحضور بعد أن تضع رمزك من صفحة الحضور'));
  if (w.device) a.push(tr('من جهاز البصمة المربوط'));
  const out = a.length ? `<p class="small" style="margin-bottom:0">${esc(tr('الطرق المتاحة الآن:'))}</p>${f62Li(a.map(x => esc(x)))}` : '';
  if (!hr) return out || `<p class="small">${esc(tr('لا توجد طريقة أخرى مفعّلة الآن. راجع الموارد البشرية.'))}</p>`;
  if (w.exempt) return `<p class="small">${esc(tr('هذا الموظف معفى من تسجيل الحضور.'))}</p>`;
  const miss = [];
  if (!w.on) miss.push(`<a href="#/att/settings">${esc(tr('فعّل تسجيل الحضور من إعدادات الحضور'))}</a>`);
  else {
    if (!w.phone) miss.push(`<a href="#/users">${esc(tr('افتح للموظف دخولا إلى وعد ليسجّل من جواله'))}</a>`);
    if (w.phone && !w.place) miss.push(`<a href="#/att/settings">${esc(tr('أضف موقع عمل وفعّل التحقق من الموقع، فالجوال يقبل البصمة الآن من أي مكان'))}</a>`);
    if (!w.kiosk) miss.push(`<a href="#/kiosks">${esc(tr('أنشئ كشك حضور عند المدخل'))}</a>`);
  }
  return (out || `<p class="err">${esc(tr('لا توجد طريقة أخرى تعمل لهذا الموظف الآن. فعّل واحدة مما يلي:'))}</p>`) + (miss.length ? (out ? `<p class="small" style="margin-bottom:0">${esc(tr('ويمكنك تفعيل:'))}</p>` : '') + f62Li(miss) : '');
}
const f62Li = a => `<ul class="small" style="margin:6px 0;padding-inline-start:20px;line-height:1.9">${a.map(x => `<li>${x}</li>`).join('')}</ul>`;

VIEWS['#/myface'] = async page => {
  const d = S.emp ? await faceMine() : null;
  if (!d) { page.innerHTML = `<div class="note">${esc(tr('حسابك غير مربوط بسجل موظف'))}</div>`; return; }
  const last = await db.get('att_face_auto', { employee_id: 'eq.' + S.emp, select: 'side,result,at', order: 'at.desc', limit: 10 }).catch(() => []);
  const who = d.reviewers ? d.reviewers.map(n => `<span data-nt>${esc(n)}</span>`).join('، ') : esc(tr('الموارد البشرية ومن له صلاحية الحضور'));
  const notice = f62Li([esc(tr('الغرض: التأكد أن من سجّل البصمة هو صاحبها. لا تُستخدم لغير ذلك.')),
    esc(tr('المقارنة تتم داخل جوالك. تصل إلى وعد 128 رقما تصف ملامح الوجه، ثم نتيجة كل بصمة: مطابق أو مختلف أو غير واضح.')),
    esc(tr('صورة التسجيل الأولى تُحفظ صورة مرجعية ليقارن بها المراجع عند الحاجة. يراها:')) + ' ' + who + '.',
    esc(tr('تُحذف الأرقام والصورة المرجعية فور رجوعك عن الموافقة، وفور إيقاف المنشأة للخيار، وخلال 3 أيام من انتهاء خدمتك.')) + ' ' + esc(tr('وتُحذف نتائج البصمات بعد')) + ` <span class="num">${esc(d.keep_days)}</span> ` + esc(tr('يوما.')),
    esc(tr('الجهاز لا يرفض بصمتك ولا يخصم من أجرك. إن كانت النتيجة مختلفة أو غير واضحة ينظر فيها إنسان.')),
    esc(tr('الموافقة اختيارية. إن لم ترغب فسجّل حضورك بالطريقة المعتادة، ولا يُسأل أحد عن السبب ولا يُسجَّل.'))]);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مطابقة الوجه'))}</h1><div class="muted">${esc(tr('خيار لك عند تسجيل الحضور'))}</div></div><a class="btn sm" href="#/attendance">${esc(tr('الحضور والانصراف'))}</a></div>
    ${!d.avail ? `<div class="card"><p style="margin:0">${esc(tr('مطابقة الوجه غير مفعّلة لك. سجّل حضورك بالطريقة المعتادة.'))}</p></div>`
      : `<div class="card"><h2>${esc(tr('قبل أن تختار'))}</h2>${notice}<p class="muted small">${esc(tr(F62_LAW))}</p>
      ${!d.consent_at ? `<label class="row small" style="gap:8px;align-items:flex-start;flex-wrap:nowrap"><input type="checkbox" id="fok" style="width:auto;margin-top:4px"> <span>${esc(tr('قرأت ما سبق، وأوافق صراحة على معالجة بيانات وجهي لمطابقتها عند تسجيل الحضور.'))}</span></label>
        <div class="row" style="gap:8px;margin-top:10px;flex-wrap:wrap"><button type="button" class="btn pri" id="fyes" disabled>${esc(tr('أوافق'))}</button><a class="btn" href="#/attendance">${esc(tr('أسجّل بالطريقة المعتادة'))}</a></div>`
      : `<p class="small">${esc(tr('وافقت في'))} <span class="num">${esc(String(d.consent_at).slice(0, 10))}</span> · <b>${esc(tr(d.state === 'ok' ? 'المطابقة تعمل عند بصمتك' : d.state === 'wait' ? 'صورتك بانتظار تأكيد المراجع، وبصمتك تعمل كالمعتاد' : 'بقي أن تلتقط صورة واضحة لوجهك'))}</b></p>
        <div class="row" style="gap:8px;flex-wrap:wrap"><button type="button" class="btn${d.state ? '' : ' pri'}" id="fcap">${esc(tr(d.state ? 'التقاط صورة جديدة' : 'التقاط الصورة'))}</button>
          <button type="button" class="btn danger" id="fno">${esc(tr('الرجوع عن الموافقة وحذف بيانات وجهي'))}</button>
          ${d.state === 'ok' ? `<button type="button" class="btn sm" id="fdl">${esc(tr('نسخة من بيانات وجهي'))}</button>` : ''}</div>
        <p class="muted small">${esc(tr('أول مرة يُنزّل الجوال أداة القراءة، حجمها قرابة 8 ميقابايت. الأفضل أن تكون على شبكة واي فاي.'))}</p>`}
      <p class="small" id="fst" role="status" aria-live="polite"></p></div>`}
    ${d.photo || d.avail || d.free ? `<div class="card" id="fph"><h2>${esc(tr('البصمة بلا صورة'))}</h2>${d.free
      ? `<p class="small"><b>${esc(tr('بصمتك الآن بلا صورة.'))}</b> ${d.way ? esc(tr('حددت لك الموارد البشرية:')) + ' ' + esc(tr(F62_WAY[d.way])) + '.' : esc(tr('أُبلغت الموارد البشرية لتخبرك بالطريقة الأنسب.'))}</p>${f62Ways(d.ways, false)}<button type="button" class="btn sm" id="fask" data-on="">${esc(tr('أسمح بصورة البصمة من جديد'))}</button>`
      : `<p class="small">${esc(tr('إن رغبت في التسجيل بلا صورة فاختر ذلك هنا، ولا يلزمك ذكر سبب. يبدأ من بصمتك القادمة، وتُبلَّغ الموارد البشرية.'))}</p><button type="button" class="btn" id="fask" data-on="1">${esc(tr('أريد البصمة بلا صورة'))}</button>`}</div>` : ''}
    ${last.length ? `<div class="card"><h2>${esc(tr('آخر نتائج بصماتي'))}</h2>${tbl([{ t: 'الوقت', h: r => `<span class="num">${esc(new Date(r.at).toLocaleString('sv-SE', { timeZone: 'Asia/Riyadh' }).slice(0, 16))}</span>` }, { t: 'البصمة', h: r => esc(tr(r.side === 'in' ? 'حضور' : 'انصراف')) },
      { t: 'النتيجة', h: r => `<span class="badge ${F62_R[r.result][1]}">${esc(tr(F62_R[r.result][0]))}</span>` }], last)}</div>` : ''}`;
  const st = $('#fst', page), act = (id, fn) => { const b = $(id, page); if (b) b.onclick = () => busy(b, async () => { try { await fn(b); } catch (e) { if (st) st.innerHTML = `<span class="bad">${esc(e.message)}</span>`; else toast(e.message); } }); };
  if ($('#fok', page)) $('#fok', page).onchange = ev => { $('#fyes', page).disabled = !ev.target.checked; };
  act('#fyes', async () => { await db.rpc('face_consent', { p_company: S.cid, p_yes: true, p_ver: FACE_NOTICE }); route(); });
  act('#fno', async () => { if (!await confirmBox(tr('الرجوع عن الموافقة'), tr('تُحذف بيانات وجهك وصورتك المرجعية الآن، وتسجّل حضورك بالطريقة المعتادة.'), tr('رجوع وحذف'))) return;
    await db.rpc('face_consent', { p_company: S.cid, p_yes: false }); toast(tr('حُذفت بيانات وجهك')); route(); });
  act('#fask', async b => { if (b.dataset.on && d.consent_at && !await confirmBox(tr('البصمة بلا صورة'), tr('تتوقف مطابقة الوجه وتُحذف بيانات وجهك الآن.'), tr('متابعة'))) return;
    await db.rpc('face_photo_ask', { p_company: S.cid, p_on: !!b.dataset.on }); route(); });
  act('#fdl', async () => { const t = await db.rpc('face_template_mine', { p_company: S.cid }), a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([JSON.stringify(Object.assign({ consent_at: d.consent_at, made_at: d.made_at }, t))], { type: 'application/json' }));
    a.download = 'waad-face.json'; document.body.appendChild(a); a.click(); a.remove(); });
  act('#fcap', async () => {
    const ph = await attSelfie(); if (!ph) { st.textContent = tr('لم تُلتقط صورة'); return; }
    st.textContent = tr('نقرأ الصورة داخل جوالك، لحظات');
    let x; try { x = await faceRead(ph); } catch (e) { throw new Error(tr('تعذّر تشغيل القراءة على هذا الجهاز. جرّب اتصالا أفضل أو جوالا آخر، وبصمتك تعمل كالمعتاد.')); }
    const er = FACE62.enrolErr(x.faces, x.width); if (er) throw new Error(tr(F62_E[er]));
    await db.rpc('face_enrol', { p_company: S.cid, p_tpl: FACE62.near(x.faces)[0].tpl.map(v => +v.toFixed(6)), p_photo: ph, p_model: FACE_MODEL }); toast(tr('أُرسلت الصورة للتأكيد')); route(); });
};

VIEWS['#/facecfg'] = async (page, arg, q) => {
  if (!(isHR() || hrCan('hr_att'))) { page.innerHTML = `<div class="err">${esc(tr('غير مصرح'))}</div>`; return; }
  const [d, ppl, brs] = await Promise.all([db.rpc('face_setup_get', { p_company: S.cid }), db.rpc('face_people', { p_company: S.cid }), db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => [])]);
  const brN = Object.fromEntries(brs.map(b => [b.id, b.name]));
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مطابقة الوجه عند البصمة'))}</h1><div class="muted">${esc(tr(d.enabled ? 'مفعّلة لمن وافق من الموظفين' : 'غير مفعّلة'))}</div></div><a class="btn sm" href="#/attfaces">${esc(tr('مراجعة صور البصمة'))}</a></div>
    <div class="card"><h2>${esc(tr('ما الذي تفعّله'))}</h2>${f62Li(['بيانات الوجه بيانات شخصية حساسة، فلا تعمل المطابقة إلا لموظف وافق عليها بنفسه من جواله، وله الرجوع في أي وقت.',
      'الغرض الوحيد: التأكد أن من سجّل البصمة هو صاحبها. المقارنة داخل جوال الموظف، ولا تصل صورة ولا بيانات وجه إلى جهة خارج وعد.',
      'من لم يوافق يسجّل حضوره بالطرق الأخرى، ويظهر لكم «لا يستخدم مطابقة الوجه» فقط. لا تسألوه عن السبب.',
      'المطابقة لا تمنع بصمة ولا تخصم أجرا. النتيجة المختلفة أو غير الواضحة تذهب للمراجعة، والقرار لإنسان. النتيجة قرينة وليست دليلا: قد تخطئ، وقد يتلاعب بها الجهاز.',
      'تُحذف بيانات الوجه فور رجوع الموظف أو إيقاف الخيار، وخلال 3 أيام من انتهاء الخدمة.',
      'الحد المستخدم هو الحد الافتراضي للمكتبة، ولم تُقس دقته ميدانيا. جرّبوه على عدد قليل أولا.'].map(x => esc(tr(x))))}
      <p class="muted small">${esc(tr(F62_LAW))} ${esc(tr('وتطلب المادة 25 من اللائحة تقويما مكتوبا للأثر قبل معالجة البيانات الحساسة، وهو على المنشأة.'))}</p>
      ${d.edit ? `<form id="ff" class="fg" novalidate>${field('مطابقة الوجه', `<select name="en">${opt('false', tr('غير مفعّلة'), String(d.enabled))}${opt('true', tr('مفعّلة لمن يوافق'), String(d.enabled))}</select>`)}
        ${field('مدة حفظ النتائج (يوما، من 30 إلى 365)', inp('days', d.keep_days, 'type="number" min="30" max="365"'))}
        ${brs.length ? `<fieldset class="wide" style="border:0;padding:0;margin:0"><legend class="small">${esc(tr('فروع لا تعمل فيها'))}</legend><div class="row" style="gap:10px;flex-wrap:wrap">${brs.map(b => `<label class="row small" style="gap:4px"><input type="checkbox" data-br="${esc(b.id)}" style="width:auto"${d.off_branches.includes(b.id) ? ' checked' : ''}> <span data-nt>${esc(b.name)}</span></label>`).join('')}</div></fieldset>` : ''}
        ${d.enabled ? '' : `<label class="row small wide" style="gap:8px;flex-wrap:nowrap;align-items:flex-start"><input type="checkbox" name="notice" style="width:auto;margin-top:4px"> <span>${esc(tr('قرأت ما سبق، وأفعّل الخيار نيابة عن المنشأة.'))}</span></label>`}
        <div class="wide"><button class="btn pri" id="fsv">${esc(tr('حفظ'))}</button></div><div id="fer" class="wide"></div></form>` : `<p class="muted small">${esc(tr('التفعيل للمالك أو مدير النظام.'))}</p>`}
      ${d.on_at && d.enabled ? `<p class="muted small">${esc(tr('فعّلها'))} <span data-nt>${esc(d.on_name || '')}</span> · <span class="num">${esc(String(d.on_at).slice(0, 10))}</span></p>` : ''}</div>
    ${d.edit ? `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('من يرى صور البصمة'))}</h2><button type="button" class="btn sm" id="frv">+ ${esc(tr('مراجع'))}</button></div>
      <p class="muted small">${esc(tr('بلا مراجعين محددين يراها المالك ومدير النظام والموارد البشرية ومن له صلاحية الحضور. إذا حددت مراجعا فلا يرى الصور التي يراجعها غيره، ولا المالك. مثال: موظفة تراجع صور الموظفات. وكل عرض لصورة يُكتب في سجل الاطلاع.'))}</p>
      ${tbl([{ t: 'المراجع', h: r => `<span data-nt>${esc(r.name)}</span>` + (r.live ? '' : ` <span class="badge bad">${esc(tr('لم يعد مستخدما، اختر غيره'))}</span>`) }, { t: 'يراجع', h: r => esc(tr(F62_COV[r.covers])) }, { t: '', h: r => `<button type="button" class="btn sm" data-rx="${esc(r.user)}" aria-label="${esc(tr('حذف المراجع') + ' ' + r.name)}">×</button>` }], d.reviewers, { empty: 'لا يوجد مراجعون محددون' })}</div>` : ''}
    <div class="card" id="fpp"><h2>${esc(tr('الموظفون'))}</h2><p class="muted small">${esc(tr('أوقف المطابقة لشخص، أو أعفه من صورة البصمة إن كانت مطلوبة منه. ومن اختار البصمة بلا صورة تحدد له طريقة أخرى ولا تُفرض عليه الصورة. لا يُطلب سبب ولا يُسجَّل.'))}</p>
      <input type="search" id="fq" placeholder="${esc(tr('ابحث بالاسم أو الرقم'))}" aria-label="${esc(tr('ابحث بالاسم أو الرقم'))}" style="max-width:280px;margin-bottom:8px"><div id="fpl"></div></div>`;
  const draw = () => { const v = $('#fq', page).value.trim().toLowerCase(), hit = ppl.filter(p => !v || String(p.name).toLowerCase().includes(v) || String(p.emp_no).toLowerCase().includes(v)), L = hit.slice(0, 100);
    $('#fpl', page).innerHTML = tbl([{ t: 'الموظف', h: p => `<span data-nt>${esc(p.name)}</span> <span class="num muted small">${esc(p.emp_no)}</span>` + (p.branch && brN[p.branch] ? ` <span class="muted small" data-nt>${esc(brN[p.branch])}</span>` : '') },
      { t: 'مطابقة الوجه', h: p => esc(tr(p.state === 'on' ? 'يستخدم مطابقة الوجه' : p.state === 'wait' ? 'صورته بانتظار التأكيد' : 'لا يستخدم مطابقة الوجه')) + (d.enabled ? ` <button type="button" class="btn sm" data-po="${esc(p.emp)}" data-on="${p.stopped ? 1 : ''}">${esc(tr(p.stopped ? 'إتاحتها له' : 'إيقافها له'))}</button>` : '') },
      { t: 'صورة مع البصمة', h: p => p.asked ? `${esc(tr('يسجّل بلا صورة'))}${p.way ? ` · ${esc(tr(F62_WAY[p.way]))}` : ''} <button type="button" class="btn sm${p.way ? '' : ' pri'}" data-pw="${esc(p.emp)}">${esc(tr('طريقة التسجيل'))}</button>` : p.photo ? `<button type="button" class="btn sm" data-pl="${esc(p.emp)}">${esc(tr('إعفاء من الصورة'))}</button>` : esc(tr('غير مطلوبة')) }], L, { empty: 'لا يوجد موظفون' })
      + (hit.length > L.length ? `<p class="muted small">${esc(tr('يظهر أول 100. ابحث بالاسم للوصول إلى غيرهم.'))}</p>` : '');
    const on = (sel, fn) => $$(sel, page).forEach(b => b.onclick = () => busy(b, async () => { try { await fn(b); } catch (e) { toast(e.message); } }));
    on('[data-po]', async b => { const p = ppl.find(x => x.emp === b.dataset.po); if (!b.dataset.on && p.state !== 'none' && !await confirmBox(tr('إيقاف المطابقة'), tr('تُحذف بيانات وجه هذا الموظف وصورته المرجعية الآن. ولإعادتها يوافق من جديد.'), tr('إيقاف وحذف'))) return;
      await db.rpc('face_person_set', { p_emp: p.emp, p_on: !!b.dataset.on }); p.stopped = !b.dataset.on; if (p.stopped) p.state = 'none'; toast(tr('تم الحفظ')); draw(); });
    on('[data-pl]', async b => { await db.rpc('face_photo_lift', { p_emp: b.dataset.pl }); const p = ppl.find(x => x.emp === b.dataset.pl); p.photo = false; delete cache.emps; toast(tr('أُعفي من الصورة')); draw(); });
    on('[data-pw]', async b => { const p = ppl.find(x => x.emp === b.dataset.pw), w = await db.rpc('face_ways', { p_emp: p.emp }), ok = ['phone', 'kiosk', 'device'].filter(k => w[k]);
      const m = modal(p.name, `<p class="small">${esc(tr('اختار هذا الموظف البصمة بلا صورة، وبدأ ذلك من بصمته التالية. لا تُطلب منه الصورة ولا السبب، وتختار أنت الطريقة الأنسب.'))}</p>${f62Ways(w, true)}
        ${ok.length ? field('طريقة التسجيل', `<select name="w">${ok.map(k => opt(k, tr(F62_WAY[k]), p.way || (w.phone && !w.place && w.kiosk ? 'kiosk' : ok[0]))).join('')}</select>`) : ''}`,
        { ok: ok.length ? 'حفظ' : 'إغلاق', onOk: async f => { if (!ok.length) return; await db.rpc('face_way_set', { p_emp: p.emp, p_way: f.w }); p.way = f.w; toast(tr('تم الحفظ')); draw(); } });
      $$('a[href^="#/"]', m).forEach(a => a.addEventListener('click', () => m.close())); }); };
  $('#fq', page).oninput = draw; draw();
  if (q && q.get('t') === 'people') $('#fpp', page).scrollIntoView();
  if (!d.edit) return;
  $('#ff', page).onsubmit = ev => { ev.preventDefault(); busy($('#fsv', page), async () => { try {
    const f = formData(ev.target), en = f.en === 'true';
    if (d.enabled && !en && !await confirmBox(tr('إيقاف مطابقة الوجه'), tr('تُحذف الآن بيانات وجوه كل الموظفين وصورهم المرجعية، ولا يمكن استرجاعها.'), tr('إيقاف وحذف'))) return;
    await db.rpc('face_setup_set', { p_company: S.cid, p: { enabled: en, notice: d.enabled || !!f.notice, keep_days: f.days, off_branches: $$('[data-br]:checked', page).map(x => x.dataset.br) } }); toast(tr('تم الحفظ')); route();
  } catch (e) { showErr($('#fer', page), e); } }); };
  const save = l => db.rpc('face_reviewers_set', { p_company: S.cid, p_list: l.map(r => ({ user: r.user, covers: r.covers })) });
  $('#frv', page).onclick = () => modal(tr('مراجع صور البصمة'), `<div class="fg">${field('المراجع', `<select name="u" required><option value="">—</option>${d.staff.map(s => opt(s.user, s.name)).join('')}</select>`)}${field('يراجع', `<select name="c">${Object.entries(F62_COV).map(([k, t]) => opt(k, tr(t))).join('')}</select>`)}</div>`,
    { onOk: async f => { if (!f.u) throw new Error(tr('اختر المراجع')); await save(d.reviewers.filter(r => r.user !== f.u).concat({ user: f.u, covers: f.c })); toast(tr('تم الحفظ')); route(); } });
  $$('[data-rx]', page).forEach(b => b.onclick = () => busy(b, async () => { try { await save(d.reviewers.filter(r => r.user !== b.dataset.rx)); route(); } catch (e) { toast(e.message); } }));
};
