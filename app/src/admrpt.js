'use strict';
/* ===== 0336 (chunk c24): administrative services, internal communication, reports —
   #/gate       the gate log, material exit passes, guard rounds (QR points), keys and access cards, security settings (one page, tabs)
   #/matpass    my material exit passes (any employee) · #/mp/<code> a pass opened at the gate · #/gp/<code> a guard point scanned
   #/fleetrpt   the monthly fleet report: cost per kilometre of each vehicle
   #/teamann    a department head's announcements to his department · #/suggest the company's suggestion box
   #/boardpack  board packs (financial summary, indicators, scorecard, risks, decisions), PDF / Word / PowerPoint
   Also: files in the team chat (extras5.js calls chatFiles*), PowerPoint and ODT in every export menu (docgen.js), the watermark. ===== */

const ADM_S = () => S.admr || (() => { try { return JSON.parse(localStorage.getItem('waad.admr.' + S.cid) || 'null') || {}; } catch (e) { return {}; } })();
const secDesk = () => typeof admDesk === 'function' ? admDesk() : has('owner', 'admin', 'hr');
const secAny = () => secDesk() || !!ADM_S().guard;
const appLink = h => location.origin + location.pathname + h;
const GATE_K = { vehicle: 'مركبة', material: 'مواد', both: 'مركبة ومواد' };
const MP_ST = { pending: ['بانتظار الاعتماد', 'wait'], approved: ['معتمد', 'ok'], rejected: ['مرفوض', 'bad'], cancelled: ['ملغى', ''], out: ['خرجت', 'info'], returned: ['مغلق', 'ok'] };
const KEY_K = { key: 'مفتاح', card: 'بطاقة دخول', badge: 'بطاقة تعريف', remote: 'جهاز تحكم', other: 'أخرى' };
const KEY_ST = { available: ['متاح', 'ok'], issued: ['مسلّم', 'info'], lost: ['مفقود', 'bad'], retired: ['خارج الخدمة', ''] };
const SUG_C = { process: 'إجراءات العمل', cost: 'خفض التكاليف', service: 'خدمة العملاء', safety: 'السلامة', workplace: 'بيئة العمل', tech: 'التقنية', other: 'أخرى' };
const SUG_ST = { new: ['جديد', 'wait'], review: ['قيد الدراسة', 'info'], accepted: ['مقبول', 'ok'], rejected: ['غير مقبول', 'bad'], done: ['نُفّذ', 'ok'] };
const admrB = (m, s) => { const x = m[s] || [s, '']; return `<span class="badge ${x[1]}">${esc(tr(x[0]))}</span>`; };
const dtm = v => v ? `<span class="num">${esc(saT(v))}</span>` : '—';

/* ----- the menu and the bell (admin8.js admNav / admNavEmp / admNotifs call these) ----- */
function admrNav(it) {
  if (secDesk()) it.push({ h: '#/gate', t: 'الأمن والبوابة' }, { h: '#/fleetrpt', t: 'تقرير الأسطول الشهري' }, ...(S.emp ? [] : [{ h: '#/suggest', t: 'صندوق الاقتراحات', pill: ADM_S().sugg_new || 0 }]));
  else if (has('finance')) it.push({ h: '#/fleetrpt', t: 'تقرير الأسطول الشهري' });
}
function admrNavEmp(it) {
  const a = ADM_S();
  if (a.guard && !secDesk()) it.push({ h: '#/gate', t: 'الأمن والبوابة' });
  it.push({ h: '#/matpass', t: 'تصاريح إخراج المواد' }, { h: '#/suggest', t: 'صندوق الاقتراحات', pill: a.sugg_new || 0 });
  if (a.head) it.push({ h: '#/teamann', t: 'إعلان لفريقي' });
}
async function admrNotifs(add, safe) {
  if (!S.cid || !S.session) return;
  const r = await safe(db.rpc('admr_bell', { p_company: S.cid })); if (!r) return;
  const old = JSON.stringify(ADM_S()); S.admr = r; try { localStorage.setItem('waad.admr.' + S.cid, JSON.stringify(r)); } catch (e) { /* private mode */ }
  if (JSON.stringify(r) !== old && typeof drawNav === 'function' && $('#nav')) drawNav();
  if (r.mp_pending) add(r.mp_pending + ' ' + tr('تصاريح إخراج مواد بانتظار اعتمادك'), '#/gate?t=mp', { hot: 1 });
  if (r.mp_late) add(r.mp_late + ' ' + tr('تصاريح مواد خرجت ولم تعد في موعدها'), '#/gate?t=mp', { hot: 1 });
  if (r.keys_due) add(r.keys_due + ' ' + tr('مفاتيح أو بطاقات تجاوزت موعد إرجاعها'), '#/gate?t=keys');
  if (r.my_mp) add(tr('صدر قرار على تصريح إخراج مواد طلبته'), '#/matpass');
  if (r.sugg_new) add(r.sugg_new + ' ' + tr('اقتراحات جديدة من الموظفين'), '#/suggest?t=review');
}

/* ----- the QR camera (BarcodeDetector where the browser has it, Waad's own reader otherwise: nothing leaves the device) ----- */
async function qrCam(onText) {
  if (!(navigator.mediaDevices && navigator.mediaDevices.getUserMedia)) return toast(tr('لا توجد كاميرا متاحة لهذا المتصفح، اكتب الرمز أو استخدم قارئ باركود'));
  let stream; try { stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment', width: { ideal: 1280 } } }); } catch (e) { return toast(tr('لم يُسمح باستخدام الكاميرا')); }
  const d = document.createElement('dialog'); d.className = 'bcam'; d.setAttribute('aria-label', tr('المسح بالكاميرا'));
  d.innerHTML = `<div class="dh"><b>${esc(tr('المسح بالكاميرا'))}</b><button type="button" class="x" aria-label="${esc(tr('إغلاق'))}">×</button></div><video playsinline muted></video><p class="small" role="status">${esc(tr('وجّه الكاميرا إلى رمز QR'))}</p>`;
  document.body.appendChild(d); d.showModal(); const v = $('video', d); v.srcObject = stream; await v.play().catch(() => {});
  let det = null; try { det = 'BarcodeDetector' in window ? new BarcodeDetector({ formats: ['qr_code'] }) : null; } catch (e) { det = null; }
  const c = document.createElement('canvas'), g = c.getContext('2d', { willReadFrequently: true }); let live = true;
  const end = () => { if (!live) return; live = false; stream.getTracks().forEach(t => t.stop()); d.close(); d.remove(); };
  $('.x', d).onclick = end; d.addEventListener('close', end); window.addEventListener('hashchange', end, { once: true });
  const look = async () => { if (det) { const r = await det.detect(v); return r[0] && r[0].rawValue; }
    if (!v.videoWidth || typeof QRREAD === 'undefined') return null; const s = Math.min(1, 900 / v.videoWidth); c.width = Math.round(v.videoWidth * s); c.height = Math.round(v.videoHeight * s); g.drawImage(v, 0, 0, c.width, c.height);
    const b = QRREAD.decode(g.getImageData(0, 0, c.width, c.height)); return b ? new TextDecoder().decode(b) : null; };
  const loop = async () => { if (!live) return; try { const t = await look(); if (t) { end(); await onText(t); return; } } catch (e) { /* the next frame */ } setTimeout(loop, 250); };
  loop();
}
const qrBox = (text, px) => typeof QR !== 'undefined' ? QR.svg(text, px || 180) : '';

/* ----- 1. «الأمن والبوابة» ----- */
VIEWS['#/gate'] = async (page, arg, q) => {
  const me = await db.rpc('sec_me', { p_company: S.cid }).catch(() => ({}));
  if (!me.desk && !me.guard) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة للحراسة والخدمات الإدارية.'))}</div>`; return; }
  const T = [['log', 'سجل البوابة'], ['mp', 'تصاريح إخراج المواد'], ['rounds', 'جولات الحراسة'], ...(me.desk ? [['keys', 'المفاتيح والبطاقات'], ['cfg', 'الإعدادات']] : [])];
  const tab = T.some(x => x[0] === (q && q.get('t'))) ? q.get('t') : 'log';
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الأمن والبوابة'))}</h1><div class="muted">${esc(tr('دخول وخروج المركبات والمواد، وتصاريح إخراج المواد المعتمدة، وجولات الحراسة بنقاط QR، والمفاتيح وبطاقات الدخول.'))}</div></div>
      <div class="row"><button type="button" class="btn" id="gqr">${esc(tr('مسح رمز'))}</button></div></div>
    <nav class="tabs" style="margin-bottom:12px;flex-wrap:wrap">${T.map(([k, t]) => `<a href="#/gate?t=${k}" class="${k === tab ? 'on' : ''}">${esc(tr(t))}</a>`).join('')}</nav><div id="gbody"></div>`;
  $('#gqr', page).onclick = () => qrCam(async t => { const s = String(t); if (/[#/]gp\/[0-9a-f]{64}/.test(s)) location.hash = '#/gp/' + s.split(/gp\//)[1].slice(0, 64); else location.hash = '#/mp/' + encodeURIComponent(s.split(/mp\//).pop()); });
  const box = $('#gbody', page);
  const [brs, ems] = await Promise.all([db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => []), me.desk ? employeesMap().catch(() => ({})) : {}]);
  const bn = Object.fromEntries(brs.map(b => [b.id, b.name])), brSel = (cur) => brs.length ? field('الفرع', `<select name="branch"><option value="">${esc(tr('فرعي'))}</option>${brs.map(b => opt(b.id, uN(b.name), cur || '')).join('')}</select>`) : '';
  if (tab === 'log') return gateLog(box, me, brSel, bn);
  if (tab === 'mp') return gatePasses(box, me, bn);
  if (tab === 'rounds') return gateRounds(box, me, brSel, bn);
  if (tab === 'keys') return gateKeys(box, ems, brSel, bn);
  if (tab === 'cfg') return gateCfg(box, me, ems);
};
async function gateLog(box, me, brSel, bn) {
  const d0 = addDays(today(), -30), [rows, vs] = await Promise.all([db.get('gate_logs', { company_id: 'eq.' + S.cid, at: 'gte.' + d0 + 'T00:00:00+03:00', order: 'at.desc', limit: 2000 }), db.get('vehicles', { company_id: 'eq.' + S.cid, select: 'id,plate', active: 'is.true' }).catch(() => [])]);
  box.innerHTML = `<div class="row" style="gap:6px;margin-bottom:10px;flex-wrap:wrap"><button type="button" class="btn pri" id="gin">${esc(tr('+ دخول'))}</button><button type="button" class="btn" id="gout">${esc(tr('+ خروج مركبة'))}</button><button type="button" class="btn" id="gx">${esc(tr('تصدير وطباعة'))}</button></div>
    <p class="small muted">${esc(tr('آخر 30 يوما. خروج المواد يكون من التصريح المعتمد نفسه (تبويب «تصاريح إخراج المواد»).'))}</p>
    <div class="card" id="glt">${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'الوقت', h: r => dtm(r.at) }, { t: 'الاتجاه', h: r => `<span class="badge ${r.direction === 'in' ? 'info' : 'wait'}">${esc(tr(r.direction === 'in' ? 'دخول' : 'خروج'))}</span>` },
      { t: 'النوع', h: r => esc(tr(GATE_K[r.kind] || r.kind)) }, { t: 'اللوحة', h: r => `<bdi dir="ltr">${esc(r.plate || '')}</bdi>` }, { t: 'السائق / الجهة', h: r => `<span data-nt>${esc([r.driver, r.org].filter(Boolean).join(' · '))}</span>` },
      { t: 'المواد', h: r => `<span data-nt class="small">${esc(String(r.material || '').slice(0, 120))}</span>` }, { t: 'الفرع', h: r => esc(bn[r.branch_id] || '') },
      { t: '', h: r => r.voided_at ? `<span class="badge bad" title="${esc(uN(r.void_reason) || '')}">${esc(tr('ملغى'))}</span>` : '' }], rows, { empty: 'لا توجد حركات', onRow: me.desk })}</div>`;
  const form = dir => modal(tr(dir === 'in' ? 'تسجيل دخول' : 'تسجيل خروج مركبة'), `<div class="fg">${field('النوع', `<select name="kind">${(dir === 'in' ? ['vehicle', 'material', 'both'] : ['vehicle']).map(k => opt(k, tr(GATE_K[k]))).join('')}</select>`)}
      ${vs.length ? field('سيارة للمنشأة', `<select name="vehicle_id"><option value="">${esc(tr('مركبة خارجية'))}</option>${vs.map(v => opt(v.id, v.plate)).join('')}</select>`) : ''}${field('رقم اللوحة', inp('plate', '', 'maxlength="20" dir="auto"'))}
      ${field('السائق', inp('driver', '', 'maxlength="120"'))}${field('الجهة', inp('org', '', 'maxlength="120"'))}${dir === 'in' ? field('المواد الداخلة', `<textarea name="material" rows="2" maxlength="1000"></textarea>`, 'wide') : ''}
      ${brSel()}${field('ملاحظة', inp('note', '', 'maxlength="500"'), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('gate_log_add', { p_company: S.cid, p: Object.assign(f, { direction: dir }) }); toast(tr('سُجّلت الحركة')); route(); } });
  $('#gin', box).onclick = () => form('in'); $('#gout', box).onclick = () => form('out');
  $('#gx', box).onclick = () => exportMenu($('#glt', box), 'gate-log', tr('سجل البوابة'));
  if (me.desk) bindRows($('#glt', box), rows, r => { if (r.voided_at || r.pass_id) return;
    modal(tr('إلغاء السطر'), field('سبب الإلغاء', inp('reason', '', 'required maxlength="300"'), 'wide'), { ok: 'إلغاء السطر', onOk: async f => { await db.rpc('gate_log_void', { p_id: r.id, p_reason: f.reason }); route(); } }); });
}
async function gatePasses(box, me, bn) {
  const [rows, ems] = await Promise.all([db.get('material_passes', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 1000 }), employeesMap().catch(() => ({}))]);
  const late = r => r.returnable && r.status === 'out' && r.return_due < today();
  box.innerHTML = `<div class="row" style="gap:6px;margin-bottom:10px;flex-wrap:wrap"><input id="mpc" dir="ltr" placeholder="${esc(tr('رقم التصريح أو رمزه'))}" aria-label="${esc(tr('رقم التصريح أو رمزه'))}" style="max-width:260px"><button type="button" class="btn pri" id="mpf">${esc(tr('فتح التصريح'))}</button><button type="button" class="btn" id="mpx">${esc(tr('تصدير وطباعة'))}</button></div>
    <div class="card" id="mpt">${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'الطالب', h: r => esc(uT((ems[r.requester_emp] || {}).full_name) || '') }, { t: 'السبب', h: r => `<span data-nt>${esc(r.reason)}</span>` },
      { t: 'المواد', h: r => `<span data-nt class="small">${esc(r.lines.map(x => x.d + (x.q ? ' ×' + x.q : '')).join('، ').slice(0, 120))}</span>` }, { t: 'الصلاحية', h: r => `${fdate(r.valid_from)}${r.valid_to !== r.valid_from ? ' – ' + fdate(r.valid_to) : ''}` },
      { t: 'يعود', h: r => r.returnable ? `${fdate(r.return_due)}${late(r) ? ` <span class="badge bad">${esc(tr('متأخر'))}</span>` : ''}` : '—' }, { t: 'الفرع', h: r => esc(bn[r.branch_id] || '') }, { t: 'الحالة', h: r => admrB(MP_ST, r.status) }], rows, { empty: 'لا توجد تصاريح', onRow: true })}</div>`;
  const go = () => { const v = $('#mpc', box).value.trim(); if (v) location.hash = '#/mp/' + encodeURIComponent(v); };
  $('#mpf', box).onclick = go; $('#mpc', box).onkeydown = e => { if (e.key === 'Enter') go(); };
  $('#mpx', box).onclick = () => exportMenu($('#mpt', box), 'material-passes', tr('تصاريح إخراج المواد'));
  bindRows($('#mpt', box), rows, r => mpassOpen(r, me, ems));
}
function mpassHtml(r, ems) {
  return `<div class="fg"><div><span class="muted small">${esc(tr('الطالب'))}</span><div>${esc(uT(r.emp) || uT((ems[r.requester_emp] || {}).full_name) || '—')}</div></div><div><span class="muted small">${esc(tr('الحالة'))}</span><div>${admrB(MP_ST, r.status)}</div></div>
    <div class="wide"><span class="muted small">${esc(tr('السبب'))}</span><div data-nt>${esc(r.reason)}</div></div>
    <div><span class="muted small">${esc(tr('الحامل'))}</span><div data-nt>${esc(r.carrier || '—')} ${r.plate ? `<bdi dir="ltr">${esc(r.plate)}</bdi>` : ''}</div></div>
    <div><span class="muted small">${esc(tr('الصلاحية'))}</span><div>${fdate(r.valid_from)} – ${fdate(r.valid_to)}</div></div>
    ${r.returnable ? `<div><span class="muted small">${esc(tr('تعود قبل'))}</span><div>${fdate(r.return_due)}</div></div>` : ''}${r.decide_note ? `<div class="wide"><span class="muted small">${esc(tr('ملاحظة القرار'))}</span><div data-nt>${esc(r.decide_note)}</div></div>` : ''}</div>
    <div class="tw"><table><thead><tr><th>${esc(tr('الصنف أو الأصل'))}</th><th>${esc(tr('الكمية'))}</th><th>${esc(tr('الرقم التسلسلي'))}</th></tr></thead><tbody>${r.lines.map(x => `<tr><td data-nt>${esc(x.d)}</td><td class="num">${esc(x.q || '')}</td><td dir="ltr">${esc(x.sn || '')}</td></tr>`).join('')}</tbody></table></div>`;
}
function mpassOpen(r, me, ems) {
  const d = modal(r.no, mpassHtml(r, ems) + `<div id="mpa" class="row" style="gap:6px;margin-top:10px;flex-wrap:wrap"></div>`, {});
  const a = $('#mpa', d), btn = (t, cls, fn) => { const b = document.createElement('button'); b.type = 'button'; b.className = 'btn ' + cls; b.textContent = tr(t); b.onclick = async () => { try { await busy(b, fn); d.close(); route(); } catch (e) { showErr($('#merr', d), e); } }; a.appendChild(b); };
  const note = () => (prompt(tr('ملاحظة (اختياري)')) || '');
  if (me.desk && r.status === 'pending') { btn('اعتماد', 'pri', () => db.rpc('mpass_decide', { p_id: r.id, p_ok: true, p_note: null })); btn('رفض', 'danger', () => db.rpc('mpass_decide', { p_id: r.id, p_ok: false, p_note: prompt(tr('سبب الرفض')) || '' })); }
  if (r.status === 'approved') btn('تسجيل الخروج من البوابة', 'pri', () => db.rpc('mpass_out', { p_id: r.id, p_note: note() }));
  if (r.status === 'out' && r.returnable) btn('تسجيل العودة', 'pri', () => db.rpc('mpass_back', { p_id: r.id, p_note: note() }));
  const p = document.createElement('button'); p.type = 'button'; p.className = 'btn'; p.textContent = tr('طباعة'); p.onclick = () => mpassPrint(r, ems); a.appendChild(p);
}
function mpassPrint(r, ems) {
  const n = document.createElement('div'); n.className = 'pdoc';
  n.innerHTML = printHead(tr('تصريح إخراج مواد') + ' ' + r.no) + mpassHtml(r, ems || {}) + (r.token ? `<div style="text-align:center;margin-top:6mm">${qrBox(appLink('#/mp/' + r.token), 150)}<div class="small">${esc(tr('يمسحه الحارس عند البوابة'))}</div></div>` : '');
  printWith(n, '@page{size:A4 portrait;margin:12mm}');
}
VIEWS['#/mp'] = async (page, arg) => {
  const code = decodeURIComponent(arg || '');
  let r = null; try { r = await db.rpc('mpass_find', { p_company: S.cid, p_code: code }); } catch (e) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة للحراسة والخدمات الإدارية.'))}</div>`; return; }
  if (!r) { page.innerHTML = `<div class="card"><h2>${esc(tr('لا يوجد تصريح بهذا الرمز'))}</h2><a class="btn" href="#/gate?t=mp">${esc(tr('تصاريح إخراج المواد'))}</a></div>`; return; }
  const me = await db.rpc('sec_me', { p_company: S.cid }).catch(() => ({}));
  page.innerHTML = `<div class="head"><div><a href="#/gate?t=mp" class="small back">${esc(tr('تصاريح إخراج المواد'))}</a><h1>${esc(tr('تصريح إخراج مواد'))} <span class="num">${esc(r.no)}</span></h1></div></div>
    <div class="card">${!r.valid_today && r.status === 'approved' ? `<div class="err">${esc(tr('التصريح خارج مدة صلاحيته'))}</div>` : ''}${r.late ? `<div class="err">${esc(tr('تأخرت عودة المواد عن موعدها'))}</div>` : ''}${mpassHtml(r, {})}<div id="mpa" class="row" style="gap:6px;margin-top:10px"></div></div>`;
  const a = $('#mpa', page), btn = (t, fn) => { const b = document.createElement('button'); b.type = 'button'; b.className = 'btn pri'; b.textContent = tr(t); b.onclick = async () => { try { await busy(b, fn); toast(tr('سُجّلت الحركة')); route(); } catch (e) { toast(e.message); } }; a.appendChild(b); };
  if (r.status === 'approved' && r.valid_today) btn('تسجيل الخروج من البوابة', () => db.rpc('mpass_out', { p_id: r.id, p_note: null }));
  if (r.status === 'out' && r.returnable) btn('تسجيل العودة', () => db.rpc('mpass_back', { p_id: r.id, p_note: null }));
  if (me.desk && r.status === 'pending') btn('اعتماد', () => db.rpc('mpass_decide', { p_id: r.id, p_ok: true, p_note: null }));
};
async function gateRounds(box, me, brSel, bn) {
  if (!me.desk) {
    box.innerHTML = `<div class="card"><h2>${esc(tr('جولتي'))}</h2><p class="muted small">${esc(tr('امسح رمز QR الملصق عند كل نقطة بكاميرا جوالك. تبدأ الجولة بأول نقطة، وأنهِها بعد آخر نقطة.'))}</p>
      <div class="row" style="gap:6px"><button type="button" class="btn pri" id="grs">${esc(tr('مسح نقطة'))}</button>${ADM_S().round ? `<button type="button" class="btn" id="gre">${esc(tr('إنهاء الجولة'))}</button>` : ''}</div><div id="grm" class="small" role="status" style="margin-top:8px"></div></div>`;
    $('#grs', box).onclick = () => qrCam(async t => { location.hash = '#/gp/' + (String(t).split(/gp\//).pop() || '').slice(0, 64); });
    if ($('#gre', box)) $('#gre', box).onclick = async () => { try { await db.rpc('ground_end', { p_round: ADM_S().round, p_note: null }); S.admr = Object.assign({}, ADM_S(), { round: null }); toast(tr('انتهت الجولة')); route(); } catch (e) { toast(e.message); } };
    return;
  }
  const from = addDays(today(), -7), [pts, rep] = await Promise.all([db.get('guard_points', { company_id: 'eq.' + S.cid, select: 'id,name,place,seq,branch_id,active', order: 'seq,name' }), db.rpc('ground_report', { p_company: S.cid, p_from: from, p_to: today() }).catch(() => [])]);
  box.innerHTML = `<div class="grid2" style="display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,420px),1fr));gap:14px">
    <div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('نقاط الحراسة'))}</h2><span class="row" style="gap:6px"><button type="button" class="btn sm" id="gpp">${esc(tr('طباعة رموز QR'))}</button><button type="button" class="btn sm pri" id="gpn">${esc(tr('+ نقطة'))}</button></span></div>
      ${tbl([{ t: '#', h: p => `<span class="num">${p.seq}</span>` }, { t: 'النقطة', h: p => `<b>${esc(uN(p.name))}</b>${p.place ? `<div class="small muted">${esc(uN(p.place))}</div>` : ''}` }, { t: 'الفرع', h: p => esc(bn[p.branch_id] || '') }, { t: '', h: p => p.active ? '' : `<span class="badge">${esc(tr('موقوفة'))}</span>` }], pts, { empty: 'أضف نقاط الحراسة ثم اطبع رموزها وألصقها', onRow: true, search: false })}</div>
    <div class="card" id="grt"><div class="row" style="justify-content:space-between"><h2>${esc(tr('الجولات في آخر 7 أيام'))}</h2><button type="button" class="btn sm" id="grx">${esc(tr('تصدير وطباعة'))}</button></div>
      ${tbl([{ t: 'الحارس', h: r => esc(r.guard) }, { t: 'البداية', h: r => dtm(r.started_at) }, { t: 'النهاية', h: r => r.ended_at ? dtm(r.ended_at) : `<span class="badge info">${esc(tr('جارية'))}</span>` },
        { t: 'النقاط', h: r => `<span class="num ${r.done < r.total ? 'bad' : 'ok'}">${r.done}/${r.total}</span>` }, { t: 'الفائتة', h: r => `<span class="small" data-nt>${esc((r.missed || []).join('، '))}</span>` }], rep || [], { empty: 'لا توجد جولات' })}</div></div>`;
  const form = p => modal(tr(p ? 'نقطة حراسة' : 'نقطة جديدة'), `<div class="fg">${field('اسم النقطة', inp('name', p ? p.name : '', 'required maxlength="120"'))}${field('الموقع', inp('place', p ? p.place || '' : '', 'maxlength="200"'))}${field('الترتيب', inp('seq', p ? p.seq : pts.length + 1, 'type="number" min="0"'))}${brSel(p && p.branch_id)}
      ${p ? `<label class="row small" style="gap:6px"><input type="checkbox" name="active" style="width:auto" ${p.active ? 'checked' : ''}> ${esc(tr('نشطة'))}</label><button type="button" class="btn sm" id="gpr">${esc(tr('رمز جديد (يبطل المطبوع)'))}</button>` : ''}</div>`,
    { onOk: async f => { await db.rpc('gpoint_save', { p_company: S.cid, p: Object.assign(f, p ? { id: p.id, active: !!f.active } : {}) }); route(); } });
  $('#gpn', box).onclick = () => form(null);
  bindRows(box.querySelector('.card'), pts, p => { const d = form(p); if ($('#gpr', d)) $('#gpr', d).onclick = async () => { if (!await confirmBox(tr('رمز جديد'), tr('الرمز المطبوع الحالي لن يعمل بعد الآن، اطبع الجديد وألصقه.'), tr('تأكيد'))) return; await db.rpc('gpoint_renew', { p_id: p.id }); toast(tr('تم')); }; });
  $('#grx', box).onclick = () => exportMenu($('#grt', box), 'guard-rounds', tr('جولات الحراسة'));
  $('#gpp', box).onclick = async () => { const qs = await db.rpc('gpoint_qr', { p_company: S.cid }); if (!qs.length) return toast(tr('لا توجد نقاط نشطة'));
    const n = document.createElement('div'); n.className = 'pdoc';
    n.innerHTML = printHead(tr('رموز نقاط الحراسة')) + `<div style="display:grid;grid-template-columns:1fr 1fr;gap:8mm">${qs.map(x => `<div style="border:1px dashed #999;padding:5mm;text-align:center;break-inside:avoid"><b>${esc(uN(x.name))}</b>${x.place ? `<div class="small">${esc(uN(x.place))}</div>` : ''}${qrBox(appLink('#/gp/' + x.token), 170)}<div class="small">${esc(tr('امسح عند المرور'))}</div></div>`).join('')}</div>`;
    printWith(n, '@page{size:A4 portrait;margin:12mm}'); };
}
VIEWS['#/gp'] = async (page, arg) => {
  page.innerHTML = `<div class="card"><div class="muted">${esc(tr('جار التسجيل...'))}</div></div>`;
  try { const r = await db.rpc('ground_scan', { p_token: String(arg || ''), p_note: null }); S.admr = Object.assign({}, ADM_S(), { round: r.round });
    if (navigator.vibrate) navigator.vibrate(80);
    page.innerHTML = `<div class="card" style="text-align:center"><h1 class="ok">✓ ${esc(r.point)}</h1><p class="num" style="font-size:22px">${r.done}/${r.total}</p><p class="muted small">${esc(tr('سُجّلت النقطة في جولتك.'))}</p>
      <div class="row" style="gap:6px;justify-content:center"><button type="button" class="btn pri" id="gpn2">${esc(tr('مسح النقطة التالية'))}</button><button type="button" class="btn" id="gpe2">${esc(tr('إنهاء الجولة'))}</button></div></div>`;
    $('#gpn2', page).onclick = () => qrCam(async t => { location.hash = '#/gp/' + (String(t).split(/gp\//).pop() || '').slice(0, 64); });
    $('#gpe2', page).onclick = async () => { try { await db.rpc('ground_end', { p_round: r.round, p_note: null }); toast(tr('انتهت الجولة')); location.hash = '#/'; } catch (e) { toast(e.message); } };
  } catch (e) { page.innerHTML = `<div class="card"><h2 class="bad">${esc(tr('لم تُسجّل النقطة'))}</h2><p>${esc(e.message)}</p></div>`; }
};
async function gateKeys(box, ems, brSel, bn) {
  const [ks, is] = await Promise.all([db.get('key_register', { company_id: 'eq.' + S.cid, order: 'code' }), db.get('key_issues', { company_id: 'eq.' + S.cid, returned_at: 'is.null', order: 'issued_at.desc' })]);
  const holder = k => is.find(i => i.key_id === k.id), active = Object.values(ems).filter(e => !e.end_date || e.end_date >= today());
  box.innerHTML = `<div class="row" style="gap:6px;margin-bottom:10px"><button type="button" class="btn pri" id="kn">${esc(tr('+ مفتاح أو بطاقة'))}</button><button type="button" class="btn" id="kx">${esc(tr('تصدير وطباعة'))}</button></div>
    <p class="small muted">${esc(tr('ما لدى الموظف من مفاتيح وبطاقات يظهر في إخلاء الطرف عند انتهاء خدمته حتى يسلّمها.'))}</p>
    <div class="card" id="kt">${tbl([{ t: 'الرمز', h: k => `<bdi dir="ltr" class="num">${esc(k.code)}</bdi>` }, { t: 'النوع', h: k => esc(tr(KEY_K[k.kind] || k.kind)) }, { t: 'ما يفتحه', h: k => `<span data-nt>${esc(k.label)}</span>` }, { t: 'الفرع', h: k => esc(bn[k.branch_id] || '') },
      { t: 'لدى', h: k => { const h = holder(k); return h ? esc(uT((ems[h.employee_id] || {}).full_name) || '') + (h.due ? ` <span class="small ${h.due < today() ? 'bad' : 'muted'}">${esc(tr('حتى'))} ${fdate(h.due)}</span>` : '') : ''; } }, { t: 'الحالة', h: k => admrB(KEY_ST, k.status) }], ks, { empty: 'لا توجد مفاتيح أو بطاقات', onRow: true })}</div>`;
  const form = k => modal(tr(k ? 'مفتاح أو بطاقة' : 'جديد'), `<div class="fg">${field('النوع', `<select name="kind">${Object.entries(KEY_K).map(([v, t]) => opt(v, tr(t), k ? k.kind : 'key')).join('')}</select>`)}${field('الرمز أو الرقم', inp('code', k ? k.code : '', 'required maxlength="40" dir="ltr"' + (k ? ' readonly' : '')))}
      ${field('ما يفتحه', inp('label', k ? k.label : '', 'required maxlength="120"'))}${k ? '' : brSel()}${k && k.status !== 'issued' ? field('الحالة', `<select name="status">${['available', 'lost', 'retired'].map(s => opt(s, tr(KEY_ST[s][0]), k.status)).join('')}</select>`) : ''}${field('ملاحظة', inp('note', k ? k.note || '' : '', 'maxlength="300"'), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('key_save', { p_company: S.cid, p: Object.assign(f, k ? { id: k.id } : {}) }); route(); } });
  $('#kn', box).onclick = () => form(null);
  $('#kx', box).onclick = () => exportMenu($('#kt', box), 'keys-cards', tr('المفاتيح والبطاقات'));
  bindRows($('#kt', box), ks, k => { const h = holder(k);
    if (h) return modal(k.code + ' · ' + uN(k.label), `<p>${esc(tr('لدى'))} <b>${esc(uT((ems[h.employee_id] || {}).full_name) || '')}</b> ${esc(tr('منذ'))} ${fdate(h.issued_at)}</p>${field('الحالة عند الاستلام', `<select name="cond">${[['good', 'سليم'], ['damaged', 'تالف'], ['lost', 'مفقود']].map(([v, t]) => opt(v, tr(t))).join('')}</select>`)}${field('ملاحظة', inp('note', '', 'maxlength="300"'))}`,
      { ok: 'استلام', onOk: async f => { await db.rpc('key_return', { p_issue: h.id, p_condition: f.cond, p_note: f.note }); route(); } });
    if (k.status !== 'available') return form(k);
    const d = modal(tr('تسليم') + ' ' + k.code, `<div class="fg">${field('الموظف', `<select name="emp" required>${active.map(e => opt(e.id, uT(e.full_name) + ' · ' + (e.emp_no || ''))).join('')}</select>`)}${field('يُعاد قبل (اختياري)', '<input type="date" name="due">')}${field('ملاحظة', inp('note', '', 'maxlength="300"'), 'wide')}</div>
      <button type="button" class="btn sm" id="ked">${esc(tr('تعديل البيانات'))}</button>`, { ok: 'تسليم', onOk: async f => { await db.rpc('key_issue', { p_key: k.id, p_emp: f.emp, p_due: blank(f.due), p_note: f.note }); route(); } });
    $('#ked', d).onclick = () => form(k); });
}
async function gateCfg(box, me, ems) {
  const g = new Set(me.guards || []), active = Object.values(ems).filter(e => !e.end_date || e.end_date >= today());
  box.innerHTML = `<form class="card" id="gcf"><h2>${esc(tr('إعدادات الأمن'))}</h2>
    <label class="row small" style="gap:6px"><input type="checkbox" name="onp" style="width:auto" ${me.out_needs_pass ? 'checked' : ''}> ${esc(tr('لا تخرج المواد إلا بتصريح إخراج معتمد'))}</label>
    <h3>${esc(tr('الحراس'))}</h3><p class="small muted">${esc(tr('الحارس موظف يسجّل حركة البوابة ويمسح نقاط الحراسة من جواله، ولا يرى غير ذلك.'))}</p>
    <div style="max-height:300px;overflow:auto">${active.map(e => `<label class="row small" style="gap:6px"><input type="checkbox" data-gd="${e.id}" style="width:auto" ${g.has(e.id) ? 'checked' : ''}> <span data-nt>${esc(e.full_name)}</span> <span class="muted">${esc(uN(e.job_title) || '')}</span></label>`).join('')}</div>
    <button class="btn pri" style="margin-top:8px">${esc(tr('حفظ'))}</button></form>`;
  $('#gcf', box).onsubmit = async e => { e.preventDefault(); try { await db.rpc('sec_cfg_set', { p_company: S.cid, p: { out_needs_pass: $('[name=onp]', box).checked, guards: $$('[data-gd]:checked', box).map(x => x.dataset.gd) } }); toast(tr('تم الحفظ')); } catch (x) { toast(x.message); } };
}

/* ----- 2. my material exit passes ----- */
VIEWS['#/matpass'] = async page => {
  const rows = await db.get('material_passes', { company_id: 'eq.' + S.cid, requested_by: 'eq.' + S.session.user.id, order: 'created_at.desc', limit: 200 }).catch(() => []);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('تصاريح إخراج المواد'))}</h1><div class="muted">${esc(tr('اطلب تصريحا قبل إخراج أي أصل أو مواد من المبنى. يعتمده غيرك، ويمسحه الحارس عند البوابة.'))}</div></div><button class="btn pri" id="mpn">${esc(tr('+ طلب تصريح'))}</button></div>
    <div class="card" id="mpl">${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'السبب', h: r => `<span data-nt>${esc(r.reason)}</span>` }, { t: 'الصلاحية', h: r => `${fdate(r.valid_from)} – ${fdate(r.valid_to)}` }, { t: 'الحالة', h: r => admrB(MP_ST, r.status) }], rows, { empty: 'لا توجد تصاريح', onRow: true })}</div>`;
  $('#mpn', page).onclick = () => { const d = modal(tr('طلب تصريح إخراج مواد'), `<div class="fg">${field('السبب', inp('reason', '', 'required maxlength="500"'), 'wide')}
      <div class="wide"><label>${esc(tr('المواد أو الأصول'))}</label><div id="mpls"></div><button type="button" class="btn sm" id="mpla">${esc(tr('+ سطر'))}</button></div>
      ${field('من يحملها', inp('carrier', '', 'maxlength="120"'))}${field('رقم لوحة المركبة', inp('plate', '', 'maxlength="20" dir="auto"'))}
      ${field('من تاريخ', `<input type="date" name="valid_from" value="${today()}">`)}${field('إلى تاريخ', `<input type="date" name="valid_to" value="${today()}">`)}
      <label class="row small" style="gap:6px"><input type="checkbox" name="returnable" style="width:auto"> ${esc(tr('ستعود (صيانة أو عرض أو عمل خارجي)'))}</label>${field('تعود قبل', '<input type="date" name="return_due">')}</div>`,
    { ok: 'إرسال', onOk: async f => { const lines = $$('.mpln', d).map(x => ({ d: $('[data-k=d]', x).value, q: $('[data-k=q]', x).value, sn: $('[data-k=sn]', x).value }));
      await db.rpc('mpass_save', { p_company: S.cid, p: Object.assign(f, { lines, returnable: !!f.returnable }) }); toast(tr('أُرسل الطلب')); route(); } });
    const add = () => $('#mpls', d).insertAdjacentHTML('beforeend', `<div class="row mpln" style="gap:6px;margin-bottom:4px"><input data-k="d" placeholder="${esc(tr('الصنف أو الأصل'))}" aria-label="${esc(tr('الصنف أو الأصل'))}" maxlength="200" style="flex:3"><input data-k="q" placeholder="${esc(tr('الكمية'))}" aria-label="${esc(tr('الكمية'))}" maxlength="30" style="flex:1"><input data-k="sn" placeholder="${esc(tr('الرقم التسلسلي'))}" aria-label="${esc(tr('الرقم التسلسلي'))}" maxlength="60" dir="ltr" style="flex:2"></div>`);
    add(); $('#mpla', d).onclick = add; };
  bindRows($('#mpl', page), rows, r => { const d = modal(r.no, mpassHtml(r, {}) + (['approved', 'out'].includes(r.status) ? `<div style="text-align:center;margin-top:10px">${qrBox(appLink('#/mp/' + r.token), 200)}<div class="small muted">${esc(tr('اعرض الرمز على الحارس عند البوابة'))}</div></div>` : '') + `<div class="row" style="gap:6px;margin-top:8px"><button type="button" class="btn" id="mpp">${esc(tr('طباعة'))}</button>${['pending', 'approved'].includes(r.status) ? `<button type="button" class="btn danger" id="mpcn">${esc(tr('إلغاء الطلب'))}</button>` : ''}</div>`, {});
    $('#mpp', d).onclick = () => mpassPrint(r, {});
    if ($('#mpcn', d)) $('#mpcn', d).onclick = async () => { try { await db.rpc('mpass_cancel', { p_id: r.id }); d.close(); route(); } catch (e) { toast(e.message); } }; });
};

/* ----- 3. the monthly fleet report ----- */
VIEWS['#/fleetrpt'] = async (page, arg, q) => {
  const m = (q && q.get('m')) || today().slice(0, 7);
  let r; try { r = await db.rpc('fleet_month_report', { p_company: S.cid, p_month: m + '-01' }); } catch (e) { page.innerHTML = `<div class="note">${esc(e.message)}</div>`; return; }
  const em = await employeesMap().catch(() => ({})), t = ADMR.fleetTotals(r.rows), k3 = v => v == null ? '—' : `<span class="num">${Number(v).toLocaleString('en-US', { maximumFractionDigits: 3 })}</span>`;
  page.innerHTML = `<div class="head"><div><a href="#/vehicles" class="small back">${esc(tr('سيارات المنشأة'))}</a><h1>${esc(tr('تقرير الأسطول الشهري'))}</h1><div class="muted">${esc(tr('الكيلومترات من قراءات العداد في سجل كل سيارة، والتكلفة من الوقود والصيانة والمصروفات المسجلة فيه.'))}</div></div>
      <div class="row" style="gap:6px"><input type="month" id="frm" value="${esc(m)}" aria-label="${esc(tr('الشهر'))}"><button type="button" class="btn" id="frx">${esc(tr('تصدير وطباعة'))}</button></div></div>
    <div class="grid" style="margin-bottom:12px">${[['الكيلومترات', `<span class="num">${t.km.toLocaleString('en-US')}</span>`], ['التكلفة', money(t.total)], ['تكلفة الكيلومتر', t.per_km == null ? '—' : money(t.per_km)], ['لتر لكل 100 كم', t.l100 == null ? '—' : `<span class="num">${t.l100}</span>`]].map(([a, b]) => `<div class="card kpi"><div class="muted small">${esc(tr(a))}</div><div class="v">${b}</div></div>`).join('')}</div>
    <div class="card" id="frt">${tbl([{ t: 'اللوحة', h: x => `<bdi dir="ltr">${esc(x.plate)}</bdi><div class="small muted">${esc([x.make, x.model].filter(Boolean).join(' '))}</div>` }, { t: 'السائق', h: x => esc(uT((em[x.driver_id] || {}).full_name) || '') },
      { t: 'كم', r: 1, h: x => `<span class="num">${n0(x.km).toLocaleString('en-US')}</span>` }, { t: 'الوقود', r: 1, h: x => money(x.fuel) }, { t: 'الصيانة', r: 1, h: x => money(x.maint) }, { t: 'أخرى', r: 1, h: x => money(x.other) }, { t: 'الإجمالي', r: 1, h: x => money(x.total) },
      { t: 'تكلفة الكيلومتر', r: 1, h: x => x.per_km == null ? '—' : money(x.per_km) }, { t: 'لتر/100 كم', r: 1, h: x => k3(x.l100) }, { t: 'منذ بداية السنة: تكلفة الكيلومتر', r: 1, h: x => x.ytd_per_km == null ? '—' : money(x.ytd_per_km) }], r.rows, { empty: 'لا توجد سيارات' })}
      <p class="small muted">${esc(tr('سيارة بلا قراءات عداد في الشهر لا تظهر لها تكلفة كيلومتر. سجّل قراءة العداد مع كل تعبئة وقود.'))}</p></div>`;
  $('#frm', page).onchange = e => { if (e.target.value) location.hash = '#/fleetrpt?m=' + e.target.value; };
  $('#frx', page).onclick = () => exportMenu($('#frt', page), 'fleet-' + m, tr('تقرير الأسطول الشهري') + ' ' + m);
};

/* ----- 4. a department head's announcement to his team ----- */
VIEWS['#/teamann'] = async page => {
  const [x, deps] = await Promise.all([db.rpc('team_ann_list', { p_company: S.cid }), db.get('departments', { company_id: 'eq.' + S.cid, select: 'id,name,name_en' }).catch(() => [])]);
  const dn = Object.fromEntries(deps.map(d => [d.id, (LANG === 'en' && d.name_en) || uN(d.name)])), mine = x.depts || [];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('إعلان لفريقي'))}</h1><div class="muted">${esc(tr('يصل الإعلان لموظفي إدارتك فقط في صفحتهم الرئيسية وعلى أجهزتهم، ويبقى في السجل.'))}</div></div>${mine.length && x.on ? `<button class="btn pri" id="tan">${esc(tr('+ إعلان'))}</button>` : ''}</div>
    ${!mine.length ? `<div class="note">${esc(tr('هذه الصفحة لمدير الإدارة المسجل في الهيكل التنظيمي.'))}</div>` : !x.on ? `<div class="note">${esc(tr('أوقفت منشأتك إعلانات المديرين لفرقهم.'))}</div>` : ''}
    <div class="card" id="tal">${tbl([{ t: 'الإعلان', h: a => `<b data-nt>${esc(a.title)}</b>${a.archived_at ? ` <span class="badge">${esc(tr('موقوف'))}</span>` : ''}<div class="small muted" data-nt>${esc(String(a.body).slice(0, 140))}</div>` }, { t: 'إلى', h: a => esc(a.dept_ids.map(d => dn[d] || '').join('، ')) },
      { t: 'التاريخ', h: a => fdate(a.created_at) }, { t: 'اطّلع', r: 1, h: a => `<span class="num">${a.reads}/${a.people}</span>` }, { t: 'أقرّ', r: 1, h: a => a.requires_ack ? `<span class="num">${a.acks}/${a.people}</span>` : '—' }], x.rows, { empty: 'لا توجد إعلانات', onRow: true })}</div>`;
  if ($('#tan', page)) $('#tan', page).onclick = () => modal(tr('إعلان لفريقي'), `<div class="fg">${field('العنوان', inp('title', '', 'required maxlength="150"'), 'wide')}${field('النص', '<textarea name="body" rows="5" required maxlength="4000"></textarea>', 'wide')}
      ${mine.length > 1 ? `<div class="wide">${mine.map(d => `<label class="row small" style="gap:6px"><input type="checkbox" data-td="${d}" style="width:auto" checked> ${esc(dn[d] || '')}</label>`).join('')}</div>` : ''}
      <label class="row small" style="gap:6px"><input type="checkbox" name="ack" style="width:auto"> ${esc(tr('يطلب إقرار الموظف بالاطلاع'))}</label></div>`,
    { ok: 'نشر', onOk: async f => { const ds = $$('[data-td]:checked').map(b => b.dataset.td); await db.rpc('team_ann_post', { p_company: S.cid, p: { title: f.title, body: f.body, ack: !!f.ack, depts: ds.length ? ds : mine } }); toast(tr('نُشر الإعلان')); route(); } });
  bindRows($('#tal', page), x.rows, a => modal(uT(a.title), `<p data-nt style="white-space:pre-wrap">${esc(a.body)}</p>`, a.archived_at ? {} : { ok: 'إيقاف الإعلان', onOk: async () => { await db.rpc('team_ann_stop', { p_id: a.id }); route(); } }));
};

/* ----- 5. the suggestion box ----- */
VIEWS['#/suggest'] = async (page, arg, q) => {
  const a = ADM_S(), co = S.company || {}, rev = isHR() || !!a.rev, T = [['mine', 'اقتراحاتي'], ...(co.sugg_open || isHR() ? [['all', 'اقتراحات الزملاء']] : []), ...(rev ? [['review', 'للمراجعة']] : [])];
  const tab = T.some(x => x[0] === (q && q.get('t'))) ? q.get('t') : 'mine';
  const [rows, deps] = await Promise.all([db.rpc('sugg_list', { p_company: S.cid, p_scope: tab }).catch(e => { toast(e.message); return []; }), db.get('departments', { company_id: 'eq.' + S.cid, select: 'id,name,name_en', order: 'name' }).catch(() => [])]);
  const dn = Object.fromEntries(deps.map(d => [d.id, (LANG === 'en' && d.name_en) || uN(d.name)]));
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('صندوق الاقتراحات'))}</h1><div class="muted">${esc(tr('اقتراحاتك لتحسين العمل في منشأتك، باسمك أو دون اسم. يرد عليها المالك أو الموارد البشرية أو مدير الإدارة المعنية.'))}</div></div>
      <div class="row" style="gap:6px">${isHR() ? `<button type="button" class="btn" id="sgs">${esc(tr('الإعدادات'))}</button>` : ''}<button class="btn pri" id="sgn">${esc(tr('+ اقتراح'))}</button></div></div>
    <nav class="tabs" style="margin-bottom:12px">${T.map(([k, t]) => `<a href="#/suggest?t=${k}" class="${k === tab ? 'on' : ''}">${esc(tr(t))}</a>`).join('')}</nav>
    <div class="card" id="sgl">${tbl([{ t: 'الاقتراح', h: s => `<span class="num small">${esc(s.no)}</span> <b data-nt>${esc(s.title)}</b><div class="small muted">${esc(tr(SUG_C[s.category] || s.category))}${s.dept_id ? ' · ' + esc(dn[s.dept_id] || '') : ''} · ${esc(s.anonymous ? tr('دون اسم') : s.author || '')}</div>` },
      { t: 'التاريخ', h: s => fdate(s.created_at) }, { t: 'التأييد', r: 1, h: s => `<span class="num">${s.votes}</span>${tab === 'all' && !s.mine && co.sugg_open ? ` <button type="button" class="btn sm ${s.voted ? 'pri' : ''}" data-sv="${s.id}" data-on="${s.voted ? 0 : 1}" aria-label="${esc(tr('التأييد'))}">👍</button>` : ''}` }, { t: 'الحالة', h: s => admrB(SUG_ST, s.status) }], rows, { empty: 'لا توجد اقتراحات', onRow: true })}</div>`;
  $('#sgn', page).onclick = () => modal(tr('اقتراح جديد'), `<div class="fg">${field('العنوان', inp('title', '', 'required maxlength="150"'), 'wide')}${field('التفاصيل', '<textarea name="body" rows="5" required maxlength="4000"></textarea>', 'wide')}
      ${field('المجال', `<select name="category">${Object.entries(SUG_C).map(([k, t]) => opt(k, tr(t))).join('')}</select>`)}${field('إلى إدارة (اختياري)', `<select name="dept"><option value="">${esc(tr('المنشأة'))}</option>${deps.map(d => opt(d.id, dn[d.id])).join('')}</select>`)}
      <label class="row small" style="gap:6px"><input type="checkbox" name="anonymous" style="width:auto"> ${esc(tr('أرسله دون اسمي (لا يعرف أحد من كتبه، ولا يُحفظ اسمك معه)'))}</label></div>`,
    { ok: 'إرسال', onOk: async f => { await db.rpc('sugg_add', { p_company: S.cid, p: Object.assign(f, { anonymous: !!f.anonymous }) }); toast(tr('أُرسل الاقتراح')); route(); } });
  if ($('#sgs', page)) $('#sgs', page).onclick = () => modal(tr('إعدادات صندوق الاقتراحات'), `<label class="row small" style="gap:6px"><input type="checkbox" name="open" style="width:auto" ${co.sugg_open ? 'checked' : ''}> ${esc(tr('يرى الموظفون اقتراحات زملائهم ويؤيدونها'))}</label>`,
    { onOk: async f => { await db.rpc('sugg_set', { p_company: S.cid, p_open: !!f.open }); S.company.sugg_open = !!f.open; route(); } });
  $$('[data-sv]', page).forEach(b => b.onclick = async e => { e.stopPropagation(); try { await db.rpc('sugg_vote', { p_id: b.dataset.sv, p_on: b.dataset.on === '1' }); route(); } catch (x) { toast(x.message); } });
  bindRows($('#sgl', page), rows, s => modal(s.no + ' · ' + uT(s.title), `<p data-nt style="white-space:pre-wrap">${esc(s.body)}</p>${s.reply ? `<div class="note"><b>${esc(tr('الرد'))}:</b> <span data-nt>${esc(s.reply)}</span></div>` : ''}
      ${s.can_answer && !s.mine ? `<div class="fg">${field('الحالة', `<select name="status">${['review', 'accepted', 'rejected', 'done'].map(k => opt(k, tr(SUG_ST[k][0]), s.status)).join('')}</select>`)}${field('الرد على صاحب الاقتراح', `<textarea name="reply" rows="3" maxlength="2000">${esc(s.reply || '')}</textarea>`, 'wide')}</div>` : ''}`,
    s.can_answer && !s.mine ? { onOk: async f => { await db.rpc('sugg_answer', { p_id: s.id, p_status: f.status, p_reply: f.reply }); route(); } } : {}));
};

/* ----- 6. files in the team chat (extras5.js) ----- */
const CHAT_FILES = new Map();   // post id → [{ id, file_name, mime, size }]
async function chatFilesLoad(posts) {
  const ids = posts.filter(p => !p.deleted_at && !CHAT_FILES.has(p.id)).map(p => p.id); if (!ids.length) return;
  for (let i = 0; i < ids.length; i += 100) { const part = ids.slice(i, i + 100), fs = await db.get('chat_files', { post_id: 'in.(' + part.join(',') + ')', select: 'id,post_id,file_name,mime,size' }).catch(() => []);
    part.forEach(id => CHAT_FILES.set(id, [])); fs.forEach(f => CHAT_FILES.get(f.post_id).push(f)); }
}
const chatFilesHtml = p => p.deleted_at ? '' : (CHAT_FILES.get(p.id) || []).map(f => `<div class="small"><a href="#" data-chf="${f.id}" data-mime="${esc(f.mime)}">${/^image\//.test(f.mime) ? '🖼' : '📎'} <span data-nt>${esc(f.file_name)}</span></a> <span class="muted num">${Math.max(1, Math.round(f.size / 1024))} KB</span></div>`).join('');
function chatFilesBind(box) {
  $$('[data-chf]', box).forEach(a => a.onclick = async e => { e.preventDefault();
    try { const [f] = await db.get('chat_files', { id: 'eq.' + a.dataset.chf, select: 'file_name,mime,data' }); if (!f) return;
      const bin = atob(f.data), u = new Uint8Array(bin.length); for (let i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i);
      if (/^image\/(png|jpeg|gif|webp)$/.test(f.mime)) { const url = URL.createObjectURL(new Blob([u], { type: f.mime })); const d = modal(f.file_name, `<img src="${url}" alt="" style="max-width:100%;height:auto"><div class="row" style="margin-top:8px"><button type="button" class="btn" id="chfd">${esc(tr('تنزيل'))}</button></div>`, {});
        $('#chfd', d).onclick = () => anSave(new Blob([u], { type: f.mime }), f.file_name); d.addEventListener('close', () => URL.revokeObjectURL(url), { once: true }); }
      else anSave(new Blob([u], { type: 'application/octet-stream' }), f.file_name);   // always downloaded, never opened inside Waad's address
    } catch (x) { toast(x.message); } }); }
// the 📎 button beside «إرسال»: the files go with the next message (5 MB each, 5 at most; pictures made smaller first)
function chatAttachBtn(form, state) {
  const b = document.createElement('button'); b.type = 'button'; b.className = 'btn sm'; b.textContent = '📎'; b.setAttribute('aria-label', tr('إرفاق ملف'));
  const inpF = document.createElement('input'); inpF.type = 'file'; inpF.multiple = true; inpF.hidden = true; inpF.setAttribute('aria-label', tr('إرفاق ملف')); inpF.accept = 'image/*,.pdf,.txt,.csv,.zip,.doc,.docx,.xls,.xlsx,.ppt,.pptx,.odt,.ods,.mp3,.m4a,.mp4';
  const lab = document.createElement('div'); lab.className = 'small muted'; lab.style.flexBasis = '100%';
  b.onclick = () => inpF.click();
  inpF.onchange = () => { state.files = Array.from(inpF.files).slice(0, 5); lab.textContent = state.files.length ? '📎 ' + state.files.map(f => f.name).join('، ') : ''; };
  state.files = state.files || []; lab.textContent = state.files.length ? '📎 ' + state.files.map(f => f.name).join('، ') : '';
  form.prepend(b); form.appendChild(inpF); form.appendChild(lab);
  state.reset = () => { state.files = []; inpF.value = ''; lab.textContent = ''; };
}
const CHAT_MIME = { pdf: 'application/pdf', txt: 'text/plain', csv: 'text/csv', zip: 'application/zip', doc: 'application/msword', docx: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', xls: 'application/vnd.ms-excel',
  xlsx: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', ppt: 'application/vnd.ms-powerpoint', pptx: 'application/vnd.openxmlformats-officedocument.presentationml.presentation', odt: 'application/vnd.oasis.opendocument.text',
  ods: 'application/vnd.oasis.opendocument.spreadsheet', mp3: 'audio/mpeg', m4a: 'audio/mp4', mp4: 'video/mp4', png: 'image/png', jpg: 'image/jpeg', jpeg: 'image/jpeg', gif: 'image/gif', webp: 'image/webp' };
async function chatFilesSend(postId, files) {
  for (const f of files || []) {
    let blob = f, name = f.name, mime = CHAT_MIME[(name.split('.').pop() || '').toLowerCase()] || f.type;
    if (/^image\/(png|jpeg|webp)$/.test(mime) && f.size > 600 * 1024) { try { blob = await imgSmaller(f); mime = 'image/jpeg'; name = name.replace(/\.[^.]+$/, '') + '.jpg'; } catch (e) { blob = f; } }
    if (blob.size > 5 * 1048576) { toast(tr('حجم الملف أكبر من 5 ميجابايت') + ': ' + name); continue; }
    await db.rpc('chat_file_add', { p_post: postId, p_name: name, p_mime: mime, p_data: await blobB64(blob) });
  }
}
async function imgSmaller(file) {
  const url = URL.createObjectURL(file); try { const im = new Image(); await new Promise((ok, no) => { im.onload = ok; im.onerror = no; im.src = url; });
    const k = Math.min(1, 1600 / Math.max(im.naturalWidth, im.naturalHeight)), c = document.createElement('canvas'); c.width = Math.round(im.naturalWidth * k); c.height = Math.round(im.naturalHeight * k);
    c.getContext('2d').drawImage(im, 0, 0, c.width, c.height); return await new Promise(res => c.toBlob(res, 'image/jpeg', 0.82)); } finally { URL.revokeObjectURL(url); }
}

/* ----- the KPI library (grc7.js) takes «لوحاتي»'s measures as sources, over a period ----- */
const KPI_DASH = { 'dash:sales': 'اللوحات: المبيعات (قبل الضريبة)', 'dash:net_sales': 'اللوحات: صافي المبيعات بعد المرتجعات', 'dash:profit': 'اللوحات: صافي الربح', 'dash:purchases': 'اللوحات: المشتريات',
  'dash:collections': 'اللوحات: المقبوضات', 'dash:payments_out': 'اللوحات: المدفوعات', 'dash:expenses': 'اللوحات: المصروفات', 'dash:receivables': 'اللوحات: الذمم المدينة', 'dash:payables': 'اللوحات: الذمم الدائنة',
  'dash:cash': 'اللوحات: النقد والبنوك', 'dash:overdue': 'اللوحات: فواتير متأخرة السداد', 'dash:headcount': 'اللوحات: عدد الموظفين', 'dash:new_hires': 'اللوحات: المعيّنون الجدد', 'dash:payroll': 'اللوحات: تكلفة الرواتب',
  'dash:saudization': 'اللوحات: نسبة نطاقات الموزونة', 'dash:stock_value': 'اللوحات: قيمة المخزون', 'dash:low_stock': 'اللوحات: أصناف تحت حد الطلب', 'dash:open_tickets': 'اللوحات: تذاكر مفتوحة' };
// the library's periods (rptnw.js keeps KPI_PER for the dashboard targets of 0333; «year» is that fiscal year)
const KPI_LPER = { month: 'هذا الشهر', quarter: 'هذا الربع', year: 'السنة المالية الحالية', ytd: 'منذ بداية السنة', last30: 'آخر 30 يوما' };

/* ----- 7. board packs ----- */
const BP_M = { net_sales: ['صافي المبيعات', 'money'], profit: ['صافي الربح', 'money'], expenses: ['المصروفات', 'money'], collections: ['المقبوضات', 'money'], cash: ['النقد والبنوك', 'money'], receivables: ['الذمم المدينة', 'money'],
  payables: ['الذمم الدائنة', 'money'], payroll: ['تكلفة الرواتب', 'money'], stock_value: ['قيمة المخزون', 'money'], overdue: ['فواتير متأخرة السداد', 'n'], headcount: ['عدد الموظفين', 'n'], saudization: ['نسبة نطاقات الموزونة', 'pct'] };
const BSC_PN = { financial: 'المالية', customer: 'العملاء', process: 'العمليات الداخلية', learning: 'التعلم والنمو', people: 'الموظفون', risk: 'المخاطر' };
const RISK_C = { strategic: 'استراتيجي', financial: 'مالي', operational: 'تشغيلي', compliance: 'التزام', it: 'تقنية', people: 'موظفون', safety: 'سلامة', reputation: 'سمعة' };
const bpFmt = (v, k) => v == null ? '—' : k === 'money' ? money(v) : k === 'pct' ? `<span class="num">${r2(v)}%</span>` : `<span class="num">${Number(v).toLocaleString('en-US')}</span>`;
const bpChg = (v, p) => v == null || p == null || !n0(p) ? '' : (() => { const c = r2((n0(v) - n0(p)) / Math.abs(n0(p)) * 100); return `<span class="small ${c >= 0 ? 'ok' : 'bad'} num">${c >= 0 ? '+' : ''}${c}%</span>`; })();
VIEWS['#/boardpack'] = async (page, arg) => {
  if (!(has('owner', 'admin', 'finance') || (typeof govR === 'function' && govR()))) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة للإدارة العليا والمالية وفريق الحوكمة.'))}</div>`; return; }
  const [rows, bodies] = await Promise.all([db.get('board_packs', { company_id: 'eq.' + S.cid, order: 'created_at.desc', select: 'id,no,title,period_from,period_to,status,body_id,created_by,issued_at', limit: 200 }), db.get('gov_bodies', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => [])]);
  if (arg) return bpackView(page, arg, bodies);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('حزمة مجلس الإدارة'))}</h1><div class="muted">${esc(tr('ملف واحد للمجلس: الملخص المالي مقارنة بالفترة السابقة، والمؤشرات، وبطاقة الأداء، وأهم المخاطر، والقرارات ومتابعتها. تُحفظ الحزمة كما صدرت.'))}</div></div><button class="btn pri" id="bpn">${esc(tr('+ حزمة'))}</button></div>
    <div class="card" id="bpl">${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'العنوان', h: r => `<b data-nt>${esc(r.title)}</b>` }, { t: 'الفترة', h: r => `${fdate(r.period_from)} – ${fdate(r.period_to)}` },
      { t: 'الحالة', h: r => `<span class="badge ${r.status === 'issued' ? 'ok' : r.status === 'withdrawn' ? 'bad' : 'wait'}">${esc(tr(r.status === 'issued' ? 'صادرة' : r.status === 'withdrawn' ? 'مسحوبة' : 'مسودة'))}</span>` }], rows, { empty: 'لا توجد حزم', onRow: true })}</div>`;
  $('#bpn', page).onclick = () => bpackForm(null, bodies);
  bindRows($('#bpl', page), rows, r => location.hash = '#/boardpack/' + r.id);
};
function bpackForm(k, bodies) {
  const q0 = today().slice(0, 4) + '-' + String(Math.floor((+today().slice(5, 7) - 1) / 3) * 3 + 1).padStart(2, '0') + '-01';
  modal(tr(k ? 'تحديث الحزمة' : 'حزمة جديدة'), `<div class="fg">${field('العنوان', inp('title', k ? k.title : tr('حزمة مجلس الإدارة'), 'required maxlength="200"'), 'wide')}${field('من', `<input type="date" name="from" required value="${esc(k ? k.period_from : q0)}">`)}${field('إلى', `<input type="date" name="to" required value="${esc(k ? k.period_to : today())}">`)}
      ${bodies.length ? field('للمجلس أو اللجنة', `<select name="body"><option value="">—</option>${bodies.map(b => opt(b.id, uN(b.name), k ? k.body_id || '' : '')).join('')}</select>`) : ''}${field('ملخص الرئيس التنفيذي', `<textarea name="notes" rows="6" maxlength="8000">${esc(k ? k.notes || '' : '')}</textarea>`, 'wide')}</div>
      <p class="small muted">${esc(tr('تُحسب الأرقام الآن من بيانات وعد وتُحفظ في الحزمة. كل رقم يظهر بقدر صلاحيات من أعدّها.'))}</p>`,
    { onOk: async f => { const id = await db.rpc('bpack_make', { p_company: S.cid, p: Object.assign(f, k ? { id: k.id } : {}) }); location.hash = '#/boardpack/' + id; route(); } });
}
function bpackHtml(k, bodies) {
  const d = k.data || {}, fin = d.fin || {}, kp = d.kpis || [], rs = d.risks || [], ds = d.decisions || [], bsc = d.bsc || null;
  const sec = (t, h) => `<h2 style="margin-top:14px">${esc(tr(t))}</h2>${h}`;
  return `<div class="muted small">${esc(tr('الفترة'))}: ${fdate(d.from)} – ${fdate(d.to)} · ${esc(tr('مقارنة مع'))} ${fdate(d.prev_from)} – ${fdate(d.prev_to)}${k.body_id ? ' · ' + esc(uN((bodies.find(b => b.id === k.body_id) || {}).name) || '') : ''}</div>
    ${k.notes ? sec('ملخص الرئيس التنفيذي', `<p data-nt style="white-space:pre-wrap">${esc(k.notes)}</p>`) : ''}
    ${Object.keys(fin).length ? sec('الملخص المالي والتشغيلي', `<div class="tw"><table><thead><tr><th>${esc(tr('البند'))}</th><th>${esc(tr('الفترة'))}</th><th>${esc(tr('الفترة السابقة'))}</th><th>${esc(tr('التغير'))}</th></tr></thead><tbody>${Object.keys(BP_M).filter(m => fin[m]).map(m => `<tr><td>${esc(tr(BP_M[m][0]))}</td><td class="r">${bpFmt(fin[m].v, BP_M[m][1])}</td><td class="r">${bpFmt(fin[m].p, BP_M[m][1])}</td><td class="r">${bpChg(fin[m].v, fin[m].p)}</td></tr>`).join('')}</tbody></table></div>`) : ''}
    ${bsc && Object.keys(bsc).length ? sec('بطاقة الأداء المتوازن', `<div class="tw"><table><thead><tr><th>${esc(tr('المنظور'))}</th><th>${esc(tr('الدرجة'))}</th></tr></thead><tbody>${Object.entries(bsc).map(([p, v]) => `<tr><td>${esc(tr(BSC_PN[p] || p))}</td><td class="r num">${v == null ? '—' : v + '%'}</td></tr>`).join('')}</tbody></table></div>`) : ''}
    ${kp.length ? sec('المؤشرات', `<div class="tw"><table><thead><tr><th>${esc(tr('المؤشر'))}</th><th>${esc(tr('المنظور'))}</th><th>${esc(tr('القيمة'))}</th><th>${esc(tr('المستهدف'))}</th><th>${esc(tr('التحقق'))}</th></tr></thead><tbody>${kp.map(x => { const p = ADMR.achieve(x), s = ADMR.state(x);
      return `<tr><td data-nt>${esc(x.name)}</td><td>${esc(tr(BSC_PN[x.perspective] || x.perspective))}</td><td class="r num">${x.value == null ? '—' : esc(String(+x.value)) + ' ' + esc(uN(x.unit) || '')}</td><td class="r num">${x.direction === 'below' ? '≤' : '≥'} ${esc(String(+x.target))}</td><td>${p == null ? '—' : `<span class="badge ${s === 'met' ? 'ok' : s === 'near' ? 'wait' : 'bad'} num">${p}%</span>`}</td></tr>`; }).join('')}</tbody></table></div>`) : ''}
    ${rs.length ? sec('أهم المخاطر المفتوحة', `<div class="tw"><table><thead><tr><th>${esc(tr('الخطر'))}</th><th>${esc(tr('الفئة'))}</th><th>${esc(tr('الدرجة'))}</th><th>${esc(tr('الإجراء'))}</th><th>${esc(tr('الموعد'))}</th></tr></thead><tbody>${rs.map(x => `<tr><td data-nt>${esc(x.title)}</td><td>${esc(tr(RISK_C[x.category] || x.category))}</td><td class="r"><span class="badge ${x.score >= 15 ? 'bad' : x.score >= 8 ? 'wait' : ''} num">${x.score}</span></td><td data-nt class="small">${esc(String(x.action || '').slice(0, 160))}</td><td>${fdate(x.due)}</td></tr>`).join('')}</tbody></table></div>`) : ''}
    ${ds.length ? sec('القرارات ومتابعتها', `<div class="tw"><table><thead><tr><th>${esc(tr('القرار'))}</th><th>${esc(tr('المسؤول'))}</th><th>${esc(tr('الموعد'))}</th><th>${esc(tr('الحالة'))}</th></tr></thead><tbody>${ds.map(x => `<tr><td><span class="num">${esc(x.no)}</span> <span data-nt>${esc(x.text)}</span></td><td>${esc(x.owner || '—')}</td><td>${fdate(x.due)}</td><td>${x.late ? `<span class="badge bad">${esc(tr('متأخر'))}</span>` : esc(tr({ open: 'مفتوح', in_progress: 'قيد التنفيذ', done: 'منفذ', cancelled: 'ملغى' }[x.status] || x.status))}</td></tr>`).join('')}</tbody></table></div>`) : ''}`;
}
// the pack as PowerPoint slides: cover, figures, indicators, risks, decisions, the chief executive's summary
function bpackSlides(k) {
  const d = k.data || {}, fin = d.fin || {}, txt = h => typeof dgTxt === 'function' ? dgTxt(h) : String(h), co = (S.company || {}).name || '';
  const sl = [{ cover: true, title: k.title, sub: (d.from || '') + ' – ' + (d.to || ''), note: co + (printLabel() ? ' · ' + printLabel() : '') }];
  if (k.notes) sl.push({ title: tr('ملخص الرئيس التنفيذي'), bullets: k.notes.split(/\n+/).filter(Boolean) });
  const ms = Object.keys(BP_M).filter(m => fin[m]);
  if (ms.length) sl.push({ title: tr('الملخص المالي والتشغيلي'), sub: (d.from || '') + ' – ' + (d.to || ''), kpis: ms.slice(0, 4).map(m => ({ l: tr(BP_M[m][0]), v: txt(bpFmt(fin[m].v, BP_M[m][1])), s: txt(bpChg(fin[m].v, fin[m].p)), sc: n0(fin[m].v) >= n0(fin[m].p) ? '15803D' : 'B91C1C' })),
    table: { head: [tr('البند'), tr('الفترة'), tr('الفترة السابقة'), tr('التغير')], rows: ms.map(m => [tr(BP_M[m][0]), txt(bpFmt(fin[m].v, BP_M[m][1])), txt(bpFmt(fin[m].p, BP_M[m][1])), txt(bpChg(fin[m].v, fin[m].p))]) } });
  if (d.bsc && Object.keys(d.bsc).length) sl.push({ title: tr('بطاقة الأداء المتوازن'), kpis: Object.entries(d.bsc).slice(0, 4).map(([p, v]) => ({ l: tr(BSC_PN[p] || p), v: v == null ? '—' : v + '%' })) });
  if ((d.kpis || []).length) sl.push(...ADMR.tableSlides(tr('المؤشرات'), [tr('المؤشر'), tr('القيمة'), tr('المستهدف'), tr('التحقق')], d.kpis.map(x => [x.name, x.value == null ? '—' : String(+x.value), String(+x.target), ADMR.achieve(x) == null ? '—' : ADMR.achieve(x) + '%'])));
  if ((d.risks || []).length) sl.push(...ADMR.tableSlides(tr('أهم المخاطر المفتوحة'), [tr('الخطر'), tr('الدرجة'), tr('الإجراء'), tr('الموعد')], d.risks.map(x => [x.title, String(x.score), String(x.action || '').slice(0, 80), x.due || ''])));
  if ((d.decisions || []).length) sl.push(...ADMR.tableSlides(tr('القرارات ومتابعتها'), [tr('القرار'), tr('المسؤول'), tr('الموعد'), tr('الحالة')], d.decisions.map(x => [x.no + ' ' + String(x.text).slice(0, 90), x.owner || '', x.due || '', x.late ? tr('متأخر') : x.status])));
  return sl;
}
async function bpackView(page, id, bodies) {
  const [k] = await db.get('board_packs', { id: 'eq.' + id }); if (!k) { page.innerHTML = `<div class="note">${esc(tr('غير موجود'))}</div>`; return; }
  const me = S.session.user.id, adm = has('owner', 'admin'), draft = k.status === 'draft';
  page.innerHTML = `<div class="head"><div><a href="#/boardpack" class="small back">${esc(tr('حزمة مجلس الإدارة'))}</a><h1><span class="num">${esc(k.no)}</span> ${esc(uT(k.title))}</h1>
      <div class="muted small">${esc(tr(k.status === 'issued' ? 'صادرة' : k.status === 'withdrawn' ? 'مسحوبة' : 'مسودة'))}${k.issued_at ? ' · ' + fdate(k.issued_at) : ''}${k.withdrawn_reason ? ' · ' + esc(k.withdrawn_reason) : ''}</div></div>
      <div class="row" style="gap:6px;flex-wrap:wrap"><button type="button" class="btn" id="bpx">${esc(tr('PDF وWord وطباعة'))}</button><button type="button" class="btn" id="bpp">PowerPoint</button>
        ${draft ? `<button type="button" class="btn" id="bpe">${esc(tr('تحديث الأرقام والملخص'))}</button>` : ''}${draft && adm && (k.created_by !== me || has('owner')) ? `<button type="button" class="btn pri" id="bpi">${esc(tr('إصدار'))}</button>` : ''}${k.status === 'issued' && adm ? `<button type="button" class="btn danger" id="bpw">${esc(tr('سحب'))}</button>` : ''}</div></div>
    <div class="card" id="bpb">${bpackHtml(k, bodies)}</div>`;
  $('#bpx', page).onclick = () => exportMenu($('#bpb', page), k.no, k.title);
  $('#bpp', page).onclick = () => pptxSave(bpackSlides(k), k.no + ' ' + k.title);
  if ($('#bpe', page)) $('#bpe', page).onclick = () => bpackForm(k, bodies);
  if ($('#bpi', page)) $('#bpi', page).onclick = async () => { if (!await confirmBox(tr('إصدار الحزمة'), tr('بعد الإصدار لا تتغير أرقام الحزمة ولا ملخصها، ويقرؤها أعضاء المجلس المحدد.'), tr('إصدار'))) return; try { await db.rpc('bpack_issue', { p_id: k.id }); route(); } catch (e) { toast(e.message); } };
  if ($('#bpw', page)) $('#bpw', page).onclick = () => modal(tr('سحب الحزمة'), field('السبب', inp('r', '', 'required maxlength="500"'), 'wide'), { ok: 'سحب', onOk: async f => { await db.rpc('bpack_withdraw', { p_id: k.id, p_reason: f.r }); route(); } });
}

/* ----- 8. PowerPoint and OpenDocument text from any block (docgen.js exportMenu) ----- */
function pptxSave(slides, name) {
  const co = S.company || {}, pp = (typeof printPrefs === 'function' ? printPrefs() : {}) || {};
  const files = ADMR.pptxParts(slides, { rtl: LANG !== 'en', title: name, color: /^#[0-9a-f]{6}$/i.test(pp.color || '') ? pp.color.slice(1).toUpperCase() : '142039', footer: [co.name, pp.label].filter(Boolean).join(' · ') });
  anSave(zipStore(files, 'application/vnd.openxmlformats-officedocument.presentationml.presentation'), String(name || 'waad').replace(/[\\/:*?"<>|]/g, ' ').trim() + '.pptx');
}
// a block → slides: a cover, the KPI cards it shows, then each table (12 rows a slide) under the heading before it
function blockSlides(root, title) {
  const txt = el => (el.innerText || el.textContent || '').replace(/\s+/g, ' ').trim(), sl = [{ cover: true, title: title || 'Waad', sub: today(), note: (S.company || {}).name || '' }];
  const ks = $$('.kpi', root).map(k => { const l = k.querySelector('.muted'), v = k.querySelector('.v'); return l && v ? { l: txt(l), v: txt(v) } : null; }).filter(Boolean);
  for (let i = 0; i < ks.length; i += 4) sl.push({ title: title, kpis: ks.slice(i, i + 4) });
  $$('table', root).forEach(tb => { const rows = typeof tableRows === 'function' ? tableRows(tb) : Array.from(tb.rows).map(r => Array.from(r.cells).map(c => txt(c))); if (!rows.length) return;
    let h = null, el = tb; while (el && el !== root && !h) { let p = el.previousElementSibling; while (p && !h) { if (/^H[1-4]$/.test(p.tagName)) h = txt(p); else { const x = p.querySelector && p.querySelector('h1,h2,h3'); if (x) h = txt(x); } p = p.previousElementSibling; } el = el.parentElement; }
    sl.push(...ADMR.tableSlides(h || title, rows[0].map(c => String(c).slice(0, 40)), rows.slice(1).map(r => r.map(c => String(c).slice(0, 80))))); });
  if (sl.length === 1) { const ps = txt(root).split(/(?<=[.؟!])\s+/).filter(Boolean).slice(0, 14); sl.push({ title, bullets: ps }); }
  return sl;
}
function odtSave(root, name, title) {
  const blocks = [], BLOCK = /^(DIV|P|H1|H2|H3|H4|TABLE|UL|OL|LI|SECTION|ARTICLE|HEADER|FOOTER|FORM|DETAILS|BLOCKQUOTE|PRE)$/, lab = typeof printLabel === 'function' ? printLabel() : '';
  if (lab) blocks.push({ t: 'p', text: tr('التصنيف') + ': ' + lab });
  if (title) blocks.push({ t: 'h', text: title });
  const walk = el => { if (el.nodeType === 3) { const t = el.textContent.replace(/\s+/g, ' ').trim(); if (t) blocks.push({ t: 'p', text: t }); return; }
    if (el.nodeType !== 1 || el.hidden || /^(SCRIPT|STYLE|BUTTON|INPUT|SELECT|TEXTAREA|SVG|CANVAS|IMG)$/i.test(el.tagName) || el.classList.contains('tmbar')) return;
    if (el.tagName === 'TABLE') { blocks.push({ t: 'table', rows: typeof tableRows === 'function' ? tableRows(el) : [] }); return; }
    if (!Array.from(el.children).some(c => BLOCK.test(c.tagName))) { const t = (el.textContent || '').replace(/\s+/g, ' ').trim(); if (t) blocks.push({ t: /^H[1-4]$/.test(el.tagName) ? 'h' : 'p', text: t }); return; }
    Array.from(el.childNodes).forEach(walk); };
  const cp = root.cloneNode(true); typeof expandPaged === 'function' && expandPaged(root, cp); walk(cp);
  const manifest = '<?xml version="1.0" encoding="UTF-8"?><manifest:manifest xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0" manifest:version="1.2"><manifest:file-entry manifest:full-path="/" manifest:media-type="application/vnd.oasis.opendocument.text"/><manifest:file-entry manifest:full-path="content.xml" manifest:media-type="text/xml"/></manifest:manifest>';
  anSave(zipStore([['mimetype', 'application/vnd.oasis.opendocument.text'], ['META-INF/manifest.xml', manifest], ['content.xml', ADMR.odtContent(blocks, { rtl: LANG !== 'en' })]], 'application/vnd.oasis.opendocument.text'), (name || 'waad') + '.odt');
}
