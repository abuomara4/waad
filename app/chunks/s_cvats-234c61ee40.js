void 's';
const CV_PART = { must: 'المهارات المطلوبة', nice: 'المهارات المفضلة', years: 'سنوات الخبرة', edu: 'المؤهل', langs: 'اللغات', certs: 'الشهادات المهنية' };
const CV_LANG = { ar: 'العربية', en: 'الإنجليزية', fr: 'الفرنسية', ur: 'الأوردية', hi: 'الهندية', tl: 'الفلبينية' };
const CV_PERS = { age: 'العمر وتاريخ الميلاد', gender: 'الجنس', nationality: 'الجنسية', marital: 'الحالة الاجتماعية', religion: 'الديانة', photo_id: 'أرقام الهوية أو الجواز' };
async function cvOcrCanvas(cv) { return ocrText(cv); }   
async function cvText(f) {
const bin = (await fileBytes('candidate_files', f.id, f)).u;
if (/wordprocessingml/.test(f.mime)) {
let x; try { x = await zipText(await unzipEntries(bin.buffer), 'word/document.xml'); } catch (e) { if (e.message === ZIP_BIG) throw new Error(tr(ZIP_BIG)); x = null; }
if (!x) throw new Error(tr('تعذّرت قراءة ملف Word. احفظه من جديد بصيغة DOCX أو PDF.'));
return x.replace(/<w:tab\/>/g, ' ').replace(/<w:br\/>|<\/w:p>/g, '\n').replace(/<[^>]+>/g, '')
.replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&#(\d+);/g, (m, c) => String.fromCharCode(+c)).replace(/&amp;/g, '&');
}
if (f.mime === 'application/msword') throw new Error(tr('صيغة Word القديمة (.doc) لا تُقرأ. اطلب من المرشح السيرة بصيغة PDF أو DOCX.'));
if (/^image\//.test(f.mime)) {
const url = URL.createObjectURL(new Blob([bin], { type: f.mime }));
try { const im = new Image(); await new Promise((ok, no) => { im.onload = ok; im.onerror = () => no(new Error(tr('تعذّرت قراءة الصورة'))); im.src = url; });
const k = Math.min(2, 2400 / Math.max(im.naturalWidth, im.naturalHeight)), cv = document.createElement('canvas'); cv.width = Math.round(im.naturalWidth * k); cv.height = Math.round(im.naturalHeight * k);
const g = cv.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, cv.width, cv.height); g.drawImage(im, 0, 0, cv.width, cv.height); return await cvOcrCanvas(cv);
} finally { URL.revokeObjectURL(url); }
}
if (f.mime === 'application/pdf') {
const lib = await cvPdfLib(), doc = await lib.getDocument({ data: bin, isEvalSupported: false }).promise; let out = '';
for (let p = 1; p <= Math.min(doc.numPages, 8); p++) { const pg = await doc.getPage(p), tc = await pg.getTextContent(); out += CVM.pdfLines(tc.items) + '\n'; }   
if (out.replace(/\s/g, '').length >= 60) return out;

out = ''; for (let p = 1; p <= Math.min(doc.numPages, 3); p++) { const pg = await doc.getPage(p), vp = pg.getViewport({ scale: 2 }), cv = document.createElement('canvas');
cv.width = vp.width; cv.height = vp.height; const g = cv.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, cv.width, cv.height); await pg.render({ canvasContext: g, viewport: vp }).promise; out += await cvOcrCanvas(cv) + '\n'; }
return out;
}
throw new Error(tr('صيغة الملف غير مدعومة للتحليل'));
}
async function cvReqs(o) {
if (o.cv_reqs && Object.keys(o.cv_reqs).length) return o.cv_reqs;
const [jd] = o.jd_id ? await db.get('job_descriptions', { id: 'eq.' + o.jd_id }).catch(() => []) : [null];
return CVM.reqsFrom(jd || null, o);
}
async function cvReqsDialog(o, then) {
const r = await cvReqs(o), lines = a => (a || []).join('\n');
const d = modal(tr('متطلبات تحليل السير') + ': ' + uT(o.title), `<p class="small muted">${esc(tr('تُقاس كل سيرة بهذه المتطلبات فقط، وما عداها لا يدخل في الدرجة. أُخذت من الوصف الوظيفي ومتطلبات الوظيفة، وعدّلها كما تريد.'))}</p>
    <div class="fg">${field('المهارات المطلوبة (سطر لكل مهارة)', `<textarea name="must" rows="6" placeholder="${esc(tr('مثال: إعداد مسيرات الرواتب'))}">${esc(lines(r.must))}</textarea>`, 'wide')}
    ${field('مهارات مفضلة (ميزة إضافية)', `<textarea name="nice" rows="3">${esc(lines(r.nice))}</textarea>`, 'wide')}
    ${field('أقل سنوات خبرة', inp('years', r.years == null ? '' : r.years, 'type="number" min="0" max="40" inputmode="numeric"'))}
    ${field('أقل مؤهل', `<select name="edu"><option value="">—</option>${Object.entries(CV_EDU).map(([k, t]) => opt(k, tr(t), r.edu || '')).join('')}</select>`)}
    ${field('الشهادات المهنية (مثل SOCPA أو PMP)', inp('certs', (r.certs || []).join('، ')), 'wide')}
    <div class="wide"><label>${esc(tr('اللغات المطلوبة'))}</label><div class="row" style="gap:12px;flex-wrap:wrap">${Object.entries(CV_LANG).map(([k, t]) => `<label class="row small" style="gap:4px"><input type="checkbox" name="l_${k}"${(r.langs || []).includes(k) ? ' checked' : ''} style="width:auto"> ${esc(tr(t))}</label>`).join('')}</div></div>
    <div class="wide"><button type="button" class="btn sm" id="cvjd">${esc(tr('إعادة الاستخراج من الوصف الوظيفي'))}</button></div></div>`, {
wide: true, ok: 'حفظ المتطلبات', onOk: async f => {
const split = s => String(s || '').split('\n').map(x => x.trim()).filter(Boolean).slice(0, 40);
const certs = String(f.certs || '').split(/[،,\n]/).map(x => x.trim()).filter(Boolean).map(x => { const g = CVM.CERTS.find(c => c.some(v => CVM.norm(v) === CVM.norm(x))); return g ? g[0] : CVM.norm(x); });
const req = { must: split(f.must), nice: split(f.nice), years: f.years === '' ? null : Math.max(0, Math.min(40, +f.years)), edu: f.edu || null, langs: Object.keys(CV_LANG).filter(k => f['l_' + k]), certs };
if (!req.must.length && !req.nice.length && !req.years && !req.edu && !req.langs.length && !req.certs.length) throw new Error(tr('أضف متطلبا واحدا على الأقل'));
await db.upd('job_openings', { id: 'eq.' + o.id }, { cv_reqs: req }); o.cv_reqs = req; toast(tr('حُفظت المتطلبات')); if (then) then(); } });
$('#cvjd', d).onclick = async () => { o.cv_reqs = null; const x = await cvReqs(o); const fm = $('#mform', d);
fm.must.value = lines(x.must); fm.nice.value = lines(x.nice); fm.years.value = x.years == null ? '' : x.years; fm.edu.value = x.edu || ''; fm.certs.value = (x.certs || []).join('، ');
Object.keys(CV_LANG).forEach(k => { fm['l_' + k].checked = (x.langs || []).includes(k); }); };
}
async function cvAnalyse(c, o, fileId) {
const fs = await db.get('candidate_files', Object.assign({ candidate_id: 'eq.' + c.id, order: 'created_at.desc', select: 'id,file_name,mime,data,path', limit: 1 }, fileId ? { id: 'eq.' + fileId } : {}));
if (!fs.length) throw new Error(tr('لا توجد سيرة ذاتية مرفقة لهذا المرشح'));
const req = await cvReqs(o), text = (await cvText(fs[0])).normalize('NFKC');
if (text.replace(/\s/g, '').length < 30) throw new Error(tr('لم يُقرأ نص كاف من الملف. إن كانت صورة فاطلب صورة أوضح أو ملف PDF.'));
const m = CVM.analyse(text, req, { today: today() });
const keep = { score: m.score, band: m.band, parts: m.parts, matched: m.matched, missing: m.missing, nice_matched: m.nice_matched, nice_missing: m.nice_missing,
years: m.years, edu: m.edu, langs: m.langs, certs: m.certs, personal: m.personal, unrelated: m.unrelated, contact: m.contact, file: fs[0].file_name, req };
await db.upd('candidates', { id: 'eq.' + c.id }, { cv_score: m.score, cv_match: keep, cv_at: new Date().toISOString() });
Object.assign(c, { cv_score: m.score, cv_match: keep });
return keep;
}
function cvResultHtml(m) {
if (!m) return '';
const b = CV_BAND[m.band] || ['—', ''];
const ev = list => list.map(x => `<li><b data-nt>${esc(x.term)}</b> <span class="small muted" dir="auto">«${esc(uT(x.evidence))}»</span></li>`).join('');
return `<div class="row" style="gap:12px;align-items:center"><div class="cvscore ${b[1]}"><span class="num">${m.score == null ? '—' : m.score}</span><small>/100</small></div>
      <div><b>${esc(tr(b[0]))}</b><div class="small muted">${esc(tr('الملف'))}: <span dir="auto">${esc(m.file || '')}</span></div></div></div>
    ${tbl([{ t: 'البند', h: p => esc(tr(CV_PART[p.k])) }, { t: 'الوزن', r: 1, h: p => `<span class="num">${Math.round(p.w)}</span>` }, { t: 'المحقق', r: 1, h: p => `<b class="num">${Math.round(p.got * 100)}%</b>` },
{ t: 'التفصيل', h: p => p.k === 'years' ? `<span class="num">${m.years}</span> ${esc(tr('من'))} <span class="num">${m.req.years}</span> ${esc(tr('سنوات'))}` : p.k === 'edu' ? esc(tr(CV_EDU[m.edu] || 'لم يُذكر')) + ' / ' + esc(tr(CV_EDU[m.req.edu]))
: p.k === 'langs' ? (m.req.langs || []).map(l => `${(m.langs || []).includes(l) ? '✓' : '✗'} ${esc(tr(CV_LANG[l]))}`).join(' · ') : p.k === 'certs' ? (m.req.certs || []).map(x => `${(m.certs || []).includes(x) ? '✓' : '✗'} ${esc(cvSkill(x))}`).join(' · ') : `<span class="num">${esc(uT(p.detail))}</span>` }], m.parts, {})}
    ${m.matched.length ? `<h3>${esc(tr('ما وُجد من المطلوب'))}</h3><ul class="cvev">${ev(m.matched)}</ul>` : ''}
    ${m.missing.length ? `<h3>${esc(tr('ما لم يُذكر في السيرة'))}</h3><p>${m.missing.map(x => `<span class="badge bad" data-nt>${esc(x)}</span>`).join(' ')}</p>` : ''}
    ${m.nice_matched.length ? `<h3>${esc(tr('ميزات مفضلة موجودة'))}</h3><ul class="cvev">${ev(m.nice_matched)}</ul>` : ''}
    <div class="note"><b>${esc(tr('غير مرتبط بالوظيفة (لم يدخل في الدرجة)'))}</b>
      ${m.unrelated.length ? `<div>${esc(tr('مهارات وشهادات في السيرة لا تطلبها الوظيفة:'))} ${m.unrelated.map(k => `<span class="badge">${esc(cvSkill(k))}</span>`).join(' ')}</div>` : ''}
      ${m.personal.length ? `<div>${esc(tr('معلومات شخصية وُجدت وتُجاهَل في التقييم:'))} ${m.personal.map(k => esc(tr(CV_PERS[k]))).join('، ')}</div>` : ''}
      ${!m.unrelated.length && !m.personal.length ? `<div>${esc(tr('لا شيء.'))}</div>` : ''}</div>
    <p class="small muted">${esc(tr('التحليل يساعد في الفرز ولا يرفض أحدا: الاسم والعمر والجنس والجنسية والحالة الاجتماعية لا تدخل في الدرجة، والقرار للموارد البشرية بعد قراءة السيرة.'))}</p>`;
}
function cvShow(c, m) { modal(tr('تحليل السيرة') + ': ' + uT(c.full_name), cvResultHtml(m), { wide: true, ok: 'إغلاق', onOk: () => {} }); }
async function cvAnalyseAll(o, cands, btn) {
const fs = await db.get('candidate_files', { company_id: 'eq.' + S.cid, candidate_id: 'in.(' + cands.map(c => c.id).join(',') + ')', select: 'candidate_id' }).catch(() => []);
const todo = cands.filter(c => fs.some(f => f.candidate_id === c.id)); let done = 0, bad = 0;
for (const c of todo) { btn.textContent = tr('جاري التحليل') + ` ${done + bad + 1}/${todo.length}…`; try { await cvAnalyse(c, o); done++; } catch (e) { bad++; } }
toast(tr('حُللت') + ` ${done} ` + tr('سيرة') + (bad ? ` · ${bad} ${tr('تعذّرت قراءتها')}` : '') + (todo.length < cands.length ? ` · ${cands.length - todo.length} ${tr('بلا سيرة مرفقة')}` : ''));
}
const MB_PROV = { gmail: ['Gmail / Google Workspace', 'imap.gmail.com'], zoho: ['Zoho Mail', 'imap.zoho.com'], zohosa: ['Zoho Mail (السعودية)', 'imap.zoho.sa'], yahoo: ['Yahoo Mail', 'imap.mail.yahoo.com'], ms: ['Outlook / Microsoft 365', ''], other: ['بريد الاستضافة أو غيره', ''] };
const MB_HELP = {
gmail: ['فعّل «التحقق بخطوتين» في حساب قوقل لهذا البريد.', 'افتح صفحة «كلمات مرور التطبيقات»: myaccount.google.com/apppasswords واكتب اسما مثل «وعد» ثم «إنشاء».', 'انسخ الرمز المكون من 16 حرفا والصقه هنا (المسافات لا تهم).'],
zoho: ['من إعدادات Zoho Mail فعّل «الوصول عبر IMAP».', 'من accounts.zoho.com ← الأمان ← «كلمات مرور التطبيقات» أنشئ كلمة مرور باسم «وعد».', 'الصقها هنا.'],
zohosa: ['من إعدادات Zoho Mail فعّل «الوصول عبر IMAP».', 'من accounts.zoho.sa ← الأمان ← «كلمات مرور التطبيقات» أنشئ كلمة مرور باسم «وعد».', 'الصقها هنا.'],
yahoo: ['من معلومات الحساب ← أمان الحساب اختر «إنشاء كلمة مرور للتطبيق».', 'سمّها «وعد» وانسخها.', 'الصقها هنا.'],
ms: ['أنشئ بريد Gmail مخصصا للتوظيف (مثل company.jobs@gmail.com) وكلمة مرور تطبيق له كما في خطوات Gmail.', 'في Outlook افتح الإعدادات ← البريد ← إعادة التوجيه، وحوّل رسائل بريد التوظيف إلى بريد Gmail هذا (في Microsoft 365 يفعّل مسؤول تقنية المعلومات السماح بالتحويل).', 'اختر «Gmail / Google Workspace» أعلاه واربط بريد Gmail، فتصل السير الواردة على بريد Outlook إلى وعد تلقائيا.'],
other: ['اسأل مزود الاستضافة عن عنوان خادم IMAP (غالبا mail.اسم-نطاقك.com) والمنفذ 993.', 'استخدم كلمة مرور البريد أو كلمة مرور تطبيق إن كان المزود يوفرها.'] };
const MB_MS_STEPS = ['اختر «ربط البريد» وسجّل الدخول بحساب Microsoft لبريد التوظيف.', 'وافق على قراءة البريد. قد يطلب Microsoft 365 موافقة مسؤول تقنية المعلومات في منشأتكم مرة واحدة.', 'يعود بك وعد إلى هذه الصفحة ويكتمل الربط، ولا تُحفظ كلمة مرور.'];
async function mailboxDialog(mb) {
const msOn = typeof msMailCfg === 'function' ? !(await msMailCfg()).off : false;
const on = mb && mb.enabled, prov = on ? (mb.auth === 'ms' ? 'ms' : Object.keys(MB_PROV).find(k => MB_PROV[k][1] === mb.host) || 'other') : 'gmail';
const d = modal(tr('ربط بريد التوظيف'), `<p class="small muted">${esc(tr('اربط البريد الذي تستقبل عليه المنشأة طلبات التوظيف، ويسحب وعد السير منه كل 10 دقائق ويضيفها إلى المرشحين. يُفضّل بريد مخصص للتوظيف.'))}</p>
    ${on ? mbStatusHtml(mb) : ''}
    <div class="fg">${field('نوع البريد', `<select name="prov">${Object.entries(MB_PROV).map(([k, v]) => opt(k, tr(v[0]), prov)).join('')}</select>`)}
      ${field('خادم IMAP', inp('host', on ? mb.host : MB_PROV[prov][1], 'dir="ltr" placeholder="mail.example.com"'))}
      ${field('بريد التوظيف', inp('email', on ? mb.email : '', 'dir="ltr" type="email" required placeholder="jobs@company.com"'))}
      ${field('اسم المستخدم (إن كان غير البريد)', inp('user', on && mb.username !== mb.email ? mb.username : '', 'dir="ltr"'))}
      ${field('كلمة مرور التطبيق', `<input name="pw" type="password" dir="ltr" autocomplete="new-password" placeholder="${esc(on ? tr('اتركها فارغة للإبقاء على المحفوظة') : '')}">`, 'wide')}
      <div class="wide"><b class="small">${esc(tr('كيف تحصل على كلمة مرور التطبيق'))}</b><ol class="small" id="mbh"></ol></div></div>
    <div class="note small">${esc(tr('يقرأ وعد من هذا البريد الرسائل التي فيها سيرة ذاتية فقط، ولا يحذف أو يرسل أو ينقل أو يعلّم أي رسالة. الرسالة التي يذكر عنوانها مسمى وظيفة مفتوحة يُضاف صاحبها مرشحا لها، والباقي يظهر في «تقديمات البريد» لتوزعها. كلمة المرور لا يراها أحد، وإيقاف الربط يحذفها فورا.'))}</div>
    ${on ? `<div><button type="button" class="btn" id="mboff">${esc(tr('إيقاف الربط'))}</button></div>` : ''}`, {
wide: true, ok: on ? 'حفظ' : 'ربط البريد', onOk: async f => {
const host = (f.host || '').trim().toLowerCase();
if ((f.prov === 'ms' || MS_HOST.test(host)) && msOn) { await msMailStart((f.email || '').trim()); return; }
if (f.prov === 'ms' || MS_HOST.test(host)) throw new Error(tr('لبريد Outlook اتبع الخطوات الموضحة: حوّل الرسائل إلى بريد Gmail مخصص ثم اربطه باختيار Gmail'));
if (!host) throw new Error(tr('أدخل خادم IMAP'));
await db.rpc('recruit_mailbox_set', { p_company: S.cid, p_email: (f.email || '').trim(), p_host: host, p_username: (f.user || '').trim(), p_password: f.pw || '' });
toast(tr('رُبط البريد، وأول فحص خلال 10 دقائق')); route(); } });
const fm = $('#mform', d), help = () => { const k = fm.prov.value; $('#mbh', d).innerHTML = (k === 'ms' && msOn ? MB_MS_STEPS : MB_HELP[k]).map(x => `<li>${esc(tr(x))}</li>`).join(''); if (MB_PROV[k][1]) fm.host.value = MB_PROV[k][1]; fm.host.parentElement.hidden = k !== 'other'; [fm.user, fm.pw].forEach(x => x.closest('div').hidden = k === 'ms'); fm.email.closest('div').hidden = k === 'ms' && !msOn; fm.email.required = k !== 'ms'; };
fm.prov.onchange = help; help(); if (on && prov === 'other') fm.host.value = mb.host;
if ($('#mboff', d)) $('#mboff', d).onclick = e => busy(e.currentTarget, async () => { await db.rpc('recruit_mailbox_off', { p_company: S.cid }); toast(tr('أُوقف الربط وحُذفت كلمة المرور')); $('#dlg').close(); route(); });
}
