/* ===== «تحليل السير الذاتية» (0177): reads a candidate's CV on the device and measures it against the opening's requirements only
   (app/src/cvmatch.js). Word (.docx) through the ZIP reader already in Waad, pictures through the OCR already in Waad (site/app/ocr),
   PDF through pdf.js served with Waad (site/app/pdf, Apache-2.0) when present. Nothing is sent anywhere; the stage stays HR's decision. ===== */
const CV_PART = { must: 'المهارات المطلوبة', nice: 'المهارات المفضلة', years: 'سنوات الخبرة', edu: 'المؤهل', langs: 'اللغات', certs: 'الشهادات المهنية' };
const CV_EDU = { secondary: 'ثانوي', diploma: 'دبلوم', bachelor: 'بكالوريوس', master: 'ماجستير', phd: 'دكتوراه' };
const CV_LANG = { ar: 'العربية', en: 'الإنجليزية', fr: 'الفرنسية', ur: 'الأوردية', hi: 'الهندية', tl: 'الفلبينية' };
const CV_PERS = { age: 'العمر وتاريخ الميلاد', gender: 'الجنس', nationality: 'الجنسية', marital: 'الحالة الاجتماعية', religion: 'الديانة', photo_id: 'أرقام الهوية أو الجواز' };
const CV_BAND = { high: ['مطابقة عالية', 'ok'], mid: ['مطابقة متوسطة', 'wait'], low: ['مطابقة منخفضة', 'bad'] };
// a skill key shown in the screen language (the Arabic word of its group, or the English key)
const cvSkill = k => { const g = CVM.SKILLS.concat(CVM.CERTS).find(x => x[0] === k), ar = g && g.find((x, i) => i > 0 && /[\u0600-\u06FF]/.test(x));
  if (LANG !== 'en' && ar) return ar.replace(/\u0647(?=\s|$)/g, '\u0629');   // the groups are kept in matching spelling (final haa); shown with taa marbuta
  // certificates and abbreviations in capitals (SHRM-CP, SAP, VAT), other English skills title-cased
  return CVM.CERTS.some(x => x[0] === k) || /^(sap|erp|crm|sql|hr|vat|ifrs|gosi|seo|hse|pos|wps|ms office|ms project|power bi)$/.test(k) ? k.toUpperCase().replace('POWER BI', 'Power BI').replace(/^MS /, 'MS ') : k.replace(/\b\w/g, c => c.toUpperCase()); };

// ---- the CV's text ----
let cvPdfP = null;
function cvPdfLib() {
  if (cvPdfP) return cvPdfP;
  const base = new URL('pdf/', location.href).href;
  cvPdfP = import(base + 'pdf.min.mjs').then(m => { m.GlobalWorkerOptions.workerSrc = base + 'pdf.worker.min.mjs'; return m; })
    .catch(() => { cvPdfP = null; throw new Error(tr('قراءة ملفات PDF غير متاحة بعد في هذه النسخة. ارفع السيرة بصيغة Word (DOCX) أو صورة، أو تواصل مع الدعم الفني.')); });
  return cvPdfP;
}
async function cvOcrCanvas(cv) { return ocrText(cv); }   // receipts.js: text only, the worker closed when idle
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
    for (let p = 1; p <= Math.min(doc.numPages, 8); p++) { const pg = await doc.getPage(p), tc = await pg.getTextContent(); out += CVM.pdfLines(tc.items) + '\n'; }   // lines rebuilt from positions (Arabic)
    if (out.replace(/\s/g, '').length >= 60) return out;
    // a scanned PDF (pictures only): read the first pages with the OCR
    out = ''; for (let p = 1; p <= Math.min(doc.numPages, 3); p++) { const pg = await doc.getPage(p), vp = pg.getViewport({ scale: 2 }), cv = document.createElement('canvas');
      cv.width = vp.width; cv.height = vp.height; const g = cv.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, cv.width, cv.height); await pg.render({ canvasContext: g, viewport: vp }).promise; out += await cvOcrCanvas(cv) + '\n'; }
    return out;
  }
  throw new Error(tr('صيغة الملف غير مدعومة للتحليل'));
}

// ---- the opening's requirements ----
async function cvReqs(o) {
  if (o.cv_reqs && Object.keys(o.cv_reqs).length) return o.cv_reqs;
  const [jd] = o.jd_id ? await db.get('job_descriptions', { id: 'eq.' + o.jd_id }).catch(() => []) : [null];
  return CVM.reqsFrom(jd || null, o);
}
async function cvReqsDialog(o, then) {
  const r = await cvReqs(o), lines = a => (a || []).join('\n');
  const d = modal(tr('متطلبات تحليل السير') + ': ' + o.title, `<p class="small muted">${esc(tr('تُقاس كل سيرة بهذه المتطلبات فقط، وما عداها لا يدخل في الدرجة. أُخذت من الوصف الوظيفي ومتطلبات الوظيفة، وعدّلها كما تريد.'))}</p>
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

// ---- analyse one candidate's latest CV (or the file chosen) and keep the result ----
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
  const ev = list => list.map(x => `<li><b data-nt>${esc(x.term)}</b> <span class="small muted" dir="auto">«${esc(x.evidence)}»</span></li>`).join('');
  return `<div class="row" style="gap:12px;align-items:center"><div class="cvscore ${b[1]}"><span class="num">${m.score == null ? '—' : m.score}</span><small>/100</small></div>
      <div><b>${esc(tr(b[0]))}</b><div class="small muted">${esc(tr('الملف'))}: <span dir="auto">${esc(m.file || '')}</span></div></div></div>
    ${tbl([{ t: 'البند', h: p => esc(tr(CV_PART[p.k])) }, { t: 'الوزن', r: 1, h: p => `<span class="num">${Math.round(p.w)}</span>` }, { t: 'المحقق', r: 1, h: p => `<b class="num">${Math.round(p.got * 100)}%</b>` },
      { t: 'التفصيل', h: p => p.k === 'years' ? `<span class="num">${m.years}</span> ${esc(tr('من'))} <span class="num">${m.req.years}</span> ${esc(tr('سنوات'))}` : p.k === 'edu' ? esc(tr(CV_EDU[m.edu] || 'لم يُذكر')) + ' / ' + esc(tr(CV_EDU[m.req.edu]))
        : p.k === 'langs' ? (m.req.langs || []).map(l => `${(m.langs || []).includes(l) ? '✓' : '✗'} ${esc(tr(CV_LANG[l]))}`).join(' · ') : p.k === 'certs' ? (m.req.certs || []).map(x => `${(m.certs || []).includes(x) ? '✓' : '✗'} ${esc(cvSkill(x))}`).join(' · ') : `<span class="num">${esc(p.detail)}</span>` }], m.parts, {})}
    ${m.matched.length ? `<h3>${esc(tr('ما وُجد من المطلوب'))}</h3><ul class="cvev">${ev(m.matched)}</ul>` : ''}
    ${m.missing.length ? `<h3>${esc(tr('ما لم يُذكر في السيرة'))}</h3><p>${m.missing.map(x => `<span class="badge bad" data-nt>${esc(x)}</span>`).join(' ')}</p>` : ''}
    ${m.nice_matched.length ? `<h3>${esc(tr('ميزات مفضلة موجودة'))}</h3><ul class="cvev">${ev(m.nice_matched)}</ul>` : ''}
    <div class="note"><b>${esc(tr('غير مرتبط بالوظيفة (لم يدخل في الدرجة)'))}</b>
      ${m.unrelated.length ? `<div>${esc(tr('مهارات وشهادات في السيرة لا تطلبها الوظيفة:'))} ${m.unrelated.map(k => `<span class="badge">${esc(cvSkill(k))}</span>`).join(' ')}</div>` : ''}
      ${m.personal.length ? `<div>${esc(tr('معلومات شخصية وُجدت وتُجاهَل في التقييم:'))} ${m.personal.map(k => esc(tr(CV_PERS[k]))).join('، ')}</div>` : ''}
      ${!m.unrelated.length && !m.personal.length ? `<div>${esc(tr('لا شيء.'))}</div>` : ''}</div>
    <p class="small muted">${esc(tr('التحليل يساعد في الفرز ولا يرفض أحدا: الاسم والعمر والجنس والجنسية والحالة الاجتماعية لا تدخل في الدرجة، والقرار للموارد البشرية بعد قراءة السيرة.'))}</p>`;
}
function cvShow(c, m) { modal(tr('تحليل السيرة') + ': ' + c.full_name, cvResultHtml(m), { wide: true, ok: 'إغلاق', onOk: () => {} }); }

// ---- every candidate of an opening with a CV, one after another ----
async function cvAnalyseAll(o, cands, btn) {
  const fs = await db.get('candidate_files', { company_id: 'eq.' + S.cid, candidate_id: 'in.(' + cands.map(c => c.id).join(',') + ')', select: 'candidate_id' }).catch(() => []);
  const todo = cands.filter(c => fs.some(f => f.candidate_id === c.id)); let done = 0, bad = 0;
  for (const c of todo) { btn.textContent = tr('جاري التحليل') + ` ${done + bad + 1}/${todo.length}…`; try { await cvAnalyse(c, o); done++; } catch (e) { bad++; } }
  toast(tr('حُللت') + ` ${done} ` + tr('سيرة') + (bad ? ` · ${bad} ${tr('تعذّرت قراءتها')}` : '') + (todo.length < cands.length ? ` · ${cands.length - todo.length} ${tr('بلا سيرة مرفقة')}` : ''));
}

// ---- «ملف المرشحين المفروزين»: the strongest CVs of an opening in one file — who passed the screening, why, and how to reach them ----
// Contact = the candidate record (phone, e-mail), else what was read in the CV. Excel (one row per candidate) or print / PDF.
function cvShortlist(o, cands) {
  const LV = { high: [75, 'مطابقة عالية (75 فأكثر)'], mid: [50, 'مطابقة متوسطة فأعلى (50 فأكثر)'], all: [0, 'كل من حُللت سيرته'] };
  const pick = lv => cands.filter(c => c.cv_score != null && c.cv_score >= LV[lv][0]).sort((a, b) => b.cv_score - a.cv_score);
  const row = (c, i) => { const m = c.cv_match || {}, k = m.contact || {};
    return { i: i + 1, name: c.full_name, phone: c.phone || k.phone || '', email: c.email || k.email || '', score: c.cv_score, band: tr((CV_BAND[m.band] || [''])[0]), years: m.years == null ? '' : m.years,
      edu: tr(CV_EDU[m.edu] || ''), found: (m.matched || []).map(x => x.term).join('، '), missing: (m.missing || []).join('، '), nice: (m.nice_matched || []).map(x => x.term).join('، '), stage: tr(STAGES[c.stage] || c.stage), file: m.file || '' }; };
  const COLS = [['i', '#'], ['name', 'المرشح'], ['phone', 'الجوال'], ['email', 'البريد'], ['score', 'الدرجة'], ['band', 'المطابقة'], ['years', 'سنوات الخبرة'], ['edu', 'المؤهل'],
    ['found', 'المهارات المطلوبة الموجودة'], ['missing', 'الناقصة'], ['nice', 'ميزات مفضلة'], ['stage', 'المرحلة'], ['file', 'ملف السيرة']];
  const table = lv => { const rs = pick(lv).map(row);
    return rs.length ? `<div class="tw"><table><thead><tr>${COLS.map(([, t]) => `<th>${esc(tr(t))}</th>`).join('')}</tr></thead><tbody>${rs.map(r => `<tr>${COLS.map(([k]) =>
      `<td${['phone', 'email', 'score', 'years', 'i'].includes(k) ? ' class="num" dir="ltr"' : ''}${k === 'name' || k === 'found' || k === 'missing' || k === 'nice' ? ' data-nt' : ''}>${esc(r[k])}</td>`).join('')}</tr>`).join('')}</tbody></table></div>`
      : `<p class="muted">${esc(tr('لا يوجد مرشحون بهذه المطابقة. حلّل السير أولا أو اختر مستوى أقل.'))}</p>`; };
  const d = modal(tr('ملف المرشحين المفروزين') + ': ' + o.title, `<div class="row" style="gap:8px;flex-wrap:wrap;align-items:end">${field('من يدخل الملف', `<select id="cvlv">${Object.entries(LV).map(([k, v]) => opt(k, tr(v[1]), 'high')).join('')}</select>`)}
      <button type="button" class="btn" id="cvpr">${esc(tr('طباعة / PDF'))}</button></div><p class="small muted" id="cvn"></p><div id="cvsl"></div>
    <p class="small muted">${esc(tr('مرتبون من الأعلى مطابقة. الدرجة من متطلبات الوظيفة فقط؛ الاسم والجوال للتواصل ولا يدخلان في التقييم. الملف فيه بيانات شخصية: احفظه في مكان آمن ولا ترسله خارج المنشأة.'))}</p>`, {
    wide: true, ok: 'تنزيل Excel', onOk: () => { const lv = $('#cvlv', d).value, rs = pick(lv).map(row); if (!rs.length) throw new Error(tr('لا يوجد مرشحون بهذه المطابقة'));
      const head = COLS.map(([, t]) => tr(t)), body = rs.map(r => COLS.map(([k]) => k === 'score' || k === 'i' || (k === 'years' && r.years !== '') ? +r[k] : String(r[k])));
      anSave(xlsxBook([{ name: tr('المفروزون'), rows: [[tr('ملف المرشحين المفروزين') + ' — ' + o.title + ' — ' + today()], head].concat(body) }]), 'shortlist-' + today() + '.xlsx'); } });
  const draw = () => { const lv = $('#cvlv', d).value, n = pick(lv).length, an = cands.filter(c => c.cv_score != null).length;
    $('#cvn', d).textContent = tr('في الملف') + ` ${n} ` + tr('من') + ` ${an} ` + tr('حُللت سيرهم') + (an < cands.length ? ` · ${cands.length - an} ` + tr('لم تُحلل سيرهم بعد') : '');
    $('#cvsl', d).innerHTML = table(lv); };
  $('#cvlv', d).onchange = draw; draw();
  $('#cvpr', d).onclick = () => { const box = document.createElement('div'); box.innerHTML = `<h2>${esc(tr('ملف المرشحين المفروزين'))}: ${esc(o.title)}</h2><p class="small">${esc($('#cvlv', d).selectedOptions[0].textContent)} · ${esc(today())}</p>` + table($('#cvlv', d).value);
    const doc = document.createElement('div'); doc.className = 'pdoc'; doc.innerHTML = printHead(tr('ملف المرشحين المفروزين')); doc.appendChild(box);
    printWith(doc, '@page{size:A4 landscape;margin:10mm}'); };   // 13 columns: landscape
}

// ---- «بريد التوظيف» (0178): the company connects its own recruitment mailbox; the job reads CVs from it every 10 minutes ----
const MB_PROV = { gmail: ['Gmail / Google Workspace', 'imap.gmail.com'], zoho: ['Zoho Mail', 'imap.zoho.com'], zohosa: ['Zoho Mail (السعودية)', 'imap.zoho.sa'], yahoo: ['Yahoo Mail', 'imap.mail.yahoo.com'], ms: ['Outlook / Microsoft 365', ''], other: ['بريد الاستضافة أو غيره', ''] };
const MB_HELP = {
  gmail: ['فعّل «التحقق بخطوتين» في حساب قوقل لهذا البريد.', 'افتح صفحة «كلمات مرور التطبيقات»: myaccount.google.com/apppasswords واكتب اسما مثل «وعد» ثم «إنشاء».', 'انسخ الرمز المكون من 16 حرفا والصقه هنا (المسافات لا تهم).'],
  zoho: ['من إعدادات Zoho Mail فعّل «الوصول عبر IMAP».', 'من accounts.zoho.com ← الأمان ← «كلمات مرور التطبيقات» أنشئ كلمة مرور باسم «وعد».', 'الصقها هنا.'],
  zohosa: ['من إعدادات Zoho Mail فعّل «الوصول عبر IMAP».', 'من accounts.zoho.sa ← الأمان ← «كلمات مرور التطبيقات» أنشئ كلمة مرور باسم «وعد».', 'الصقها هنا.'],
  yahoo: ['من معلومات الحساب ← أمان الحساب اختر «إنشاء كلمة مرور للتطبيق».', 'سمّها «وعد» وانسخها.', 'الصقها هنا.'],
  ms: ['أنشئ بريد Gmail مخصصا للتوظيف (مثل company.jobs@gmail.com) وكلمة مرور تطبيق له كما في خطوات Gmail.', 'في Outlook افتح الإعدادات ← البريد ← إعادة التوجيه، وحوّل رسائل بريد التوظيف إلى بريد Gmail هذا (في Microsoft 365 يفعّل مسؤول تقنية المعلومات السماح بالتحويل).', 'اختر «Gmail / Google Workspace» أعلاه واربط بريد Gmail، فتصل السير الواردة على بريد Outlook إلى وعد تلقائيا.'],
  other: ['اسأل مزود الاستضافة عن عنوان خادم IMAP (غالبا mail.اسم-نطاقك.com) والمنفذ 993.', 'استخدم كلمة مرور البريد أو كلمة مرور تطبيق إن كان المزود يوفرها.'] };
const MS_HOST = /(outlook|office365|hotmail|live)\.com$/;
const MB_ST = { ok: ['متصل', 'ok'], auth: ['تعذّر الدخول: تأكد من البريد وكلمة مرور التطبيق', 'bad'], connect: ['تعذّر الوصول إلى خادم البريد: تأكد من عنوانه', 'bad'], error: ['تعذّرت القراءة، ستُعاد المحاولة', 'wait'] };
function mbStatusHtml(mb) {
  if (!mb || !mb.enabled) return '';
  const st = mb.auth === 'ms' && mb.last_status === 'auth' ? ['انتهى إذن Microsoft: أعد الربط بحساب Microsoft', 'bad'] : MB_ST[mb.last_status];   // 0337
  return `<div class="note small">📧 ${esc(tr('بريد التوظيف'))}: <b dir="ltr">${esc(mb.email)}</b> · ${mb.last_check_at ? esc(tr('آخر فحص')) + ' ' + esc(String(mb.last_check_at).slice(0, 16).replace('T', ' ')) : esc(tr('بانتظار أول فحص (خلال 10 دقائق)'))}
    ${st ? ` · <span class="badge ${st[1]}">${esc(tr(st[0]))}</span>` : ''} · ${esc(tr('سُحبت حتى الآن'))} <b class="num">${mb.total}</b> ${esc(tr('سيرة'))}</div>`;
}
// 0337: Microsoft 365 / Outlook through Microsoft sign-in, once the platform has its Microsoft app (hrf1.js msMailStart)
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
// the applications that named no opening: HR adds each to an opening, or dismisses it
function mailInboxHtml(apps, ops) {
  if (!apps.length) return '';
  const open = ops.filter(o => o.status === 'open');
  return `<div class="card"><h2>${esc(tr('تقديمات البريد بانتظار التوزيع'))} <span class="badge wait"><span class="num">${apps.length}</span></span></h2>
    <p class="small muted">${esc(tr('رسائل فيها سيرة ذاتية ولم يُذكر في عنوانها مسمى وظيفة مفتوحة. اختر الوظيفة لإضافة المتقدم مرشحا، أو تجاهلها.'))}</p>
    ${tbl([{ t: 'المرسل', h: a => `<b data-nt>${esc(a.from_name || '')}</b><div class="small muted" dir="ltr">${esc(a.from_email || '')}${a.phone ? ' · ' + esc(a.phone) : ''}</div>` },
      { t: 'الموضوع', h: a => `<span data-nt dir="auto">${esc(a.subject || '')}</span>` }, { t: 'السيرة', h: a => `<a href="#" data-mao="${a.id}" dir="auto">${esc(a.file_name)}</a>` },
      { t: 'وصلت', h: a => `<span class="num small">${esc(String(a.received_at || a.created_at).slice(0, 16).replace('T', ' '))}</span>` },
      { t: '', h: a => `<div class="row" style="gap:4px;flex-wrap:nowrap"><select data-mas="${a.id}" aria-label="${esc(tr('الوظيفة'))}"><option value="">${esc(tr('اختر الوظيفة'))}</option>${open.map(o => opt(o.id, o.title, '')).join('')}</select>
        <button type="button" class="btn sm pri" data-maa="${a.id}">${esc(tr('إضافة'))}</button><button type="button" class="btn sm" data-mad="${a.id}">${esc(tr('تجاهل'))}</button></div>` }], apps, {})}</div>`;
}
function mailInboxBind(page) {
  $$('[data-mao]', page).forEach(a => a.onclick = e => { e.preventDefault(); openAttachment(a.dataset.mao, 'mail_applications'); });
  $$('[data-maa]', page).forEach(b => b.onclick = () => busy(b, async () => { const op = $(`[data-mas="${b.dataset.maa}"]`, page).value; if (!op) return toast(tr('اختر الوظيفة أولا'));
    try { await db.rpc('mail_application_assign', { p_id: b.dataset.maa, p_opening: op }); toast(tr('أُضيف المتقدم مرشحا مع سيرته')); route(); } catch (e) { toast(e.message); } }));
  $$('[data-mad]', page).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('mail_application_dismiss', { p_id: b.dataset.mad }); route(); } catch (e) { toast(e.message); } }));
}
