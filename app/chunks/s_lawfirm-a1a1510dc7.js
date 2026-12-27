void 's';
async function firmMakeAccount(prep, pw) {
const res = await authApi.createStaff(prep.email, pw);
if (res.existed) throw new Error(tr('أُنشئ حساب بهذا الاسم للتو من مكان آخر، أعد المحاولة'));
if (!res.token) throw new Error(tr('تعذّر إنشاء الحساب'));
const cr = await fetch(CFG.url + '/rest/v1/rpc/law_firm_user_claim', { method: 'POST', headers: { apikey: CFG.key, 'Content-Type': 'application/json', Authorization: 'Bearer ' + res.token }, body: JSON.stringify({ p_nonce: prep.nonce }) });
if (!cr.ok) throw new Error(tr('تعذّر تأكيد الحساب الجديد، أعد المحاولة'));
}
async function firmInbox(box, me) {
const [rs, unr, held] = await Promise.all([db.rpc('law_firm_inbox'), db.rpc('law_unread').catch(() => ({})), db.rpc('law_firm_held').catch(() => [])]);
const open = rs.filter(r => ['sent', 'accepted'].includes(r.status));
box.innerHTML = `${held.length ? `<div class="note" id="lfheld" style="margin-bottom:12px"><b>${esc(tr('توقف اطلاعكم مؤقتا'))}</b><p class="small">${esc(tr('تغيّر بريد مكتبكم أو أُنشئ له مدير جديد برابط إعداد جديد، فتنتظر هذه الطلبات حتى توافق المنشأة من جديد. تواصلوا معها لتوافق من صفحة مكاتب المحاماة في حسابها.'))}</p>${held.map(h => `<div class="small"><b data-nt>${esc(h.company)}</b> · <span data-nt>${esc(h.subject)}</span></div>`).join('')}</div>` : me.relinked ? `<p class="note small">${esc(tr('أُنشئ لمكتبكم أكثر من مدير برابط إعداد. الطلبات السابقة لا تظهر لمن انضم بعد ذلك حتى توافق كل منشأة من جديد.'))}</p>` : ''}<div class="grid" style="margin-bottom:12px">${[['طلبات جديدة', rs.filter(r => r.status === 'sent').length], ['طلبات جارية', rs.filter(r => r.status === 'accepted').length], ['بانتظار ردكم', open.filter(r => r.waiting).length]]
.map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${v}</div></div>`).join('')}</div>
    ${tbl([{ t: 'المنشأة', h: r => `<b data-nt>${esc(r.company)}</b>` }, { t: 'الموضوع', h: r => `<span data-nt>${esc(r.subject)}</span>${unr[r.id] ? ` <span class="badge wait"><span class="num">${unr[r.id]}</span> ${esc(tr('جديد'))}</span>` : r.waiting && r.status !== 'closed' ? ` <span class="badge wait">${esc(tr('بانتظار ردكم'))}</span>` : ''}` },
{ t: 'المحامي المكلف', h: r => r.assignee ? `<span data-nt>${esc(r.assignee)}</span>` : '—' }, { t: 'الحالة', h: r => `<span class="badge ${LFR_ST[r.status][1]}">${esc(tr(LFR_ST[r.status][0]))}</span>` },
{ t: 'التاريخ', h: r => `<span class="num">${esc(saT(r.created_at).slice(0, 10))}</span>` }], rs, { onRow: true, empty: 'لا توجد طلبات بعد' })}`;
bindRows(box, rs, r => lawChat(r.id, me, () => firmPortal(me, 'inbox')));
}
async function firmTeam(box, me) {
const W = lfW(me.kind);
const us = await db.rpc('law_firm_team');
box.innerHTML = `<div class="row" style="justify-content:space-between;align-items:center"><h3 style="margin:0">${esc(tr('فريق المكتب'))}</h3><button class="btn pri" id="fun">${esc(tr(W.add))}</button></div>
    <p class="small muted">${esc(tr(W.team))}</p>
    ${tbl([{ t: 'الاسم', h: u => `<b data-nt>${esc(u.name)}</b>` }, { t: 'اسم المستخدم', h: u => `<span dir="ltr">${esc(u.username)}</span>` }, { t: 'الدور', h: u => esc(tr(u.role === 'manager' ? 'مدير المكتب' : W.staff)) },
{ t: 'التحقق بخطوتين', h: u => u.mfa ? `<span class="badge ok">${esc(tr('مفعّل'))}</span>` : '—' }, { t: 'آخر دخول', h: u => u.last_in ? `<span class="num">${esc(saT(u.last_in).slice(0, 10))}</span>` : '—' },
{ t: 'الحالة', h: u => `<span class="badge ${u.active ? 'ok' : ''}">${esc(tr(u.active ? 'نشط' : 'موقوف'))}</span>` },
{ t: '', h: u => u.username === me.username ? '' : `<button class="btn sm" data-fpw="${u.user_id}">${esc(tr('كلمة مرور مؤقتة'))}</button> <button class="btn sm" data-fac="${u.user_id}" data-on="${u.active ? 0 : 1}">${esc(tr(u.active ? 'إيقاف' : 'تفعيل'))}</button>` }], us)}`;
const shown = (title, user, pw) => modal(title, `<p>${esc(tr(W.send))}</p>
      <div class="card"><div>${esc(tr('رمز المكتب'))}: <b class="num" dir="ltr">${esc(me.code)}</b></div><div>${esc(tr('اسم المستخدم'))}: <b dir="ltr">${esc(user)}</b></div><div>${esc(tr('كلمة المرور المؤقتة'))}: <b class="num" dir="ltr">${esc(pw)}</b></div>
      <div class="small muted" dir="ltr">${esc(APP_URL.startsWith('http') ? APP_URL : new URL(APP_URL, location.href).href)}?f=${esc(me.code)}</div></div>`, { ok: tr('تم'), onOk: async () => {} });
$('#fun').onclick = () => modal(tr(W.one), `<div class="fg">${field('الاسم', inp('name', '', 'maxlength="150" required'))}${field('اسم المستخدم (حروف إنجليزية صغيرة وأرقام)', inp('user', '', 'maxlength="30" required dir="ltr" autocapitalize="none"'))}
      ${field('الدور', `<select name="role">${opt('lawyer', tr(W.staff), 'lawyer')}${opt('manager', tr('مدير المكتب'), 'lawyer')}</select>`)}</div>`,
{ onOk: async f => { const u = f.user.trim().toLowerCase(), pw = tempPassword();
const prep = await db.rpc('law_firm_user_prepare', { p_username: u, p_name: f.name.trim(), p_role: f.role });
await firmMakeAccount(prep, pw); setTimeout(() => { firmPortal(me, 'team'); setTimeout(() => shown(tr(W.made), u, pw), 100); }, 50); } });
$$('[data-fpw]', box).forEach(b => b.onclick = () => busy(b, async () => { try { const pw = tempPassword(), u = us.find(x => x.user_id === b.dataset.fpw);
await db.rpc('law_firm_user_set', { p_user: u.user_id, p_password: pw }); shown(tr('كلمة مرور مؤقتة'), u.username, pw); } catch (e) { toast(e.message); } }));
$$('[data-fac]', box).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('law_firm_user_set', { p_user: b.dataset.fac, p_active: b.dataset.on === '1' }); firmPortal(me, 'team'); } catch (e) { toast(e.message); } }));
}
async function firmProfile(box, me) {
box.innerHTML = `<p class="small muted">${esc(tr('هذا ما تراه المنشآت عن مكتبكم. الاسم ورقم الترخيص يعدّلهما فريق وعد بعد التحقق.'))}</p>
    <form id="fpf" class="fg"><div>${esc(tr('رقم الترخيص'))}: <b class="num" dir="ltr">${esc(me.license_no)}</b>${me.city ? ' · ' + esc(me.city) : ''}${me.kind === 'acct' ? ` · ${esc(tr('يشمل الترخيص'))}: <span data-nt>${esc(me.license_scope || '')}</span>` : ''}</div>
      ${field('نبذة عن المكتب', `<textarea name="about" rows="4" maxlength="1500">${esc(me.about || '')}</textarea>`, 'wide')}
      ${field(me.kind === 'acct' ? 'مجالات خبرة المكتب مفصولة بفواصل' : 'تخصصات المكتب مفصولة بفواصل', inp('sp', (me.specialties || []).join('، '), 'maxlength="400"'), 'wide')}
      ${field('الجوال', inp('phone', me.phone || '', 'maxlength="30" dir="ltr"'))}${field('الموقع', inp('web', me.website || '', 'maxlength="200" dir="ltr"'))}
      <div class="wide"><button class="btn pri" id="fps">${esc(tr('حفظ'))}</button></div></form>`;
$('#fpf').onsubmit = async e => { e.preventDefault(); const f = formData(e.target);
try { await busy($('#fps'), async () => { await db.rpc('law_firm_profile_set', { p_about: f.about, p_specialties: f.sp.split(/[،,]/).map(z => z.trim()).filter(Boolean), p_phone: f.phone, p_website: f.web });
toast(tr('تم الحفظ')); firmPortal(Object.assign(me, await db.rpc('law_firm_me')), 'profile'); }); } catch (er) { toast(er.message); } };
}
const LAW_STUN = [{ urls: ['stun:stun.l.google.com:19302', 'stun:stun.cloudflare.com:3478'] }];   
const LCALL = { pc: null, stream: null, id: null, poll: null, ring: null, t0: 0, clock: null };
function lawCallUi(title, kind, state) {
let o = $('#lcallo');
if (!o) { o = document.createElement('div'); o.id = 'lcallo'; document.body.appendChild(o); }
o.setAttribute('role', 'dialog'); o.setAttribute('aria-label', title);
o.style.cssText = 'position:fixed;inset:0;z-index:9999;background:rgba(10,16,28,.94);color:#fff;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:14px;padding:16px';
o.innerHTML = `<div style="font-size:20px;font-weight:700" data-nt>${esc(title)}</div><div id="lcst" class="small">${esc(state)}</div>
    <div style="position:relative;width:min(900px,96vw);${kind === 'video' ? 'aspect-ratio:16/9;background:#000;border-radius:14px;overflow:hidden' : ''}">
      <video id="lcrv" autoplay playsinline style="${kind === 'video' ? 'width:100%;height:100%;object-fit:cover' : 'display:none'}"></video>
      <video id="lclv" autoplay playsinline muted style="${kind === 'video' ? 'position:absolute;bottom:10px;inset-inline-end:10px;width:26%;border-radius:10px;border:2px solid #fff;background:#222' : 'display:none'}"></video></div>
    <div class="row" style="gap:10px"><button type="button" class="btn" id="lcmu">${esc(tr('كتم الصوت'))}</button>${kind === 'video' ? `<button type="button" class="btn" id="lccam">${esc(tr('إيقاف الكاميرا'))}</button>` : ''}
      <button type="button" class="btn danger" id="lchu">${esc(tr('إنهاء'))}</button></div>`;
$('#lchu').onclick = () => lawCallHang('ended');
$('#lcmu').onclick = e => { const t = LCALL.stream && LCALL.stream.getAudioTracks()[0]; if (!t) return; t.enabled = !t.enabled; e.target.textContent = tr(t.enabled ? 'كتم الصوت' : 'إلغاء الكتم'); };
if ($('#lccam')) $('#lccam').onclick = e => { const t = LCALL.stream && LCALL.stream.getVideoTracks()[0]; if (!t) return; t.enabled = !t.enabled; e.target.textContent = tr(t.enabled ? 'إيقاف الكاميرا' : 'تشغيل الكاميرا'); };
}
const lawCallState = s => { const e = $('#lcst'); if (e) e.textContent = s; };
async function lawMedia(kind) {
if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) throw new Error(tr('هذا المتصفح لا يدعم المكالمات'));
try { return await navigator.mediaDevices.getUserMedia({ audio: true, video: kind === 'video' ? { width: { ideal: 1280 }, height: { ideal: 720 } } : false }); }
catch (e) { throw new Error(tr('اسمح للمتصفح باستخدام الميكروفون') + (kind === 'video' ? ' ' + tr('والكاميرا') : '')); }
}
function lawGathered(pc) { return new Promise(res => { if (pc.iceGatheringState === 'complete') return res(); const t = setTimeout(res, 3000);
pc.addEventListener('icegatheringstatechange', () => { if (pc.iceGatheringState === 'complete') { clearTimeout(t); res(); } }); }); }
function lawPeer(kind) {
const pc = new RTCPeerConnection({ iceServers: LAW_STUN });
LCALL.stream.getTracks().forEach(t => pc.addTrack(t, LCALL.stream));
pc.ontrack = e => { const v = $('#lcrv'); if (v && v.srcObject !== e.streams[0]) { v.srcObject = e.streams[0]; if (kind !== 'video') { v.style.display = 'none'; v.play().catch(() => {}); } } };
pc.oniceconnectionstatechange = () => {
if (['connected', 'completed'].includes(pc.iceConnectionState)) { if (!LCALL.t0) { LCALL.t0 = Date.now(); LCALL.clock = setInterval(() => { const s = Math.floor((Date.now() - LCALL.t0) / 1000); lawCallState(Math.floor(s / 60) + ':' + String(s % 60).padStart(2, '0')); }, 1000); } }
if (pc.iceConnectionState === 'failed') { lawCallState(tr('تعذّر الاتصال المباشر بسبب الشبكة. استخدم الاتصال بالهاتف أو الواتساب.')); setTimeout(() => lawCallHang('failed'), 4000); } };
const lv = $('#lclv'); if (lv) lv.srcObject = LCALL.stream;
return pc;
}
function lawCallClean() {
clearInterval(LCALL.poll); clearInterval(LCALL.clock); lawRingStop();
if (LCALL.pc) try { LCALL.pc.close(); } catch (e) {}
if (LCALL.stream) LCALL.stream.getTracks().forEach(t => t.stop());

Object.assign(LCALL, { pc: null, stream: null, id: null, poll: null, t0: 0, clock: null, seq: (LCALL.seq || 0) + 1 });
const o = $('#lcallo'); if (o) o.remove();
}
async function lawCallHang(status) { const id = LCALL.id; lawCallClean(); if (id) await db.rpc('law_call_end', { p_call: id, p_status: status }).catch(() => {}); }
function lawCallWatch(onAnswer) {
LCALL.poll = setInterval(async () => { if (!LCALL.id) return; const c = await db.rpc('law_call_get', { p_call: LCALL.id }).catch(() => null); if (!c) return;
if (c.status === 'answered' && onAnswer) { const f = onAnswer; onAnswer = null; f(c); }
if (['ended', 'missed', 'declined', 'failed'].includes(c.status)) { const m = { missed: 'لم يرد أحد', declined: 'رُفضت المكالمة', failed: 'تعذّر الاتصال', ended: 'انتهت المكالمة' }[c.status]; lawCallClean(); toast(tr(m)); } }, 1500);
}
async function lawCallStart(requestId, kind, title) {
if (LCALL.id) return toast(tr('لديك مكالمة جارية'));
try {
lawCallUi(title, kind, tr('جاري الاتصال…'));
const tok = LCALL.seq = (LCALL.seq || 0) + 1, gone = () => LCALL.seq !== tok;
const st = await lawMedia(kind); if (gone()) { st.getTracks().forEach(t => t.stop()); return; }   
LCALL.stream = st; LCALL.pc = lawPeer(kind);
await LCALL.pc.setLocalDescription(await LCALL.pc.createOffer()); await lawGathered(LCALL.pc); if (gone()) return;
const id = await db.rpc('law_call_start', { p_request: requestId, p_kind: kind, p_offer: LCALL.pc.localDescription.sdp });
if (gone()) { db.rpc('law_call_end', { p_call: id, p_status: 'ended' }).catch(() => {}); return; }   
LCALL.id = id;
lawCallState(tr('يرن… ينتظر الرد'));
lawCallWatch(async c => { try { await LCALL.pc.setRemoteDescription({ type: 'answer', sdp: c.answer }); lawCallState(tr('جاري الربط…') + (c.answered_by ? ' · ' + c.answered_by : '')); } catch (e) { lawCallHang('failed'); } });
} catch (e) { lawCallClean(); toast(e.message); }
}
async function lawCallAccept(c) {
try {
lawRingStop(); lawCallUi(c.who, c.kind, tr('جاري الربط…'));
const g = await db.rpc('law_call_get', { p_call: c.id }); if (g.status !== 'ringing') { lawCallClean(); return toast(tr('انتهت المكالمة')); }
LCALL.id = c.id; const tok = LCALL.seq = (LCALL.seq || 0) + 1, gone = () => LCALL.seq !== tok;
const st = await lawMedia(c.kind); if (gone()) { st.getTracks().forEach(t => t.stop()); return; }
LCALL.stream = st; LCALL.pc = lawPeer(c.kind);
await LCALL.pc.setRemoteDescription({ type: 'offer', sdp: g.offer }); await LCALL.pc.setLocalDescription(await LCALL.pc.createAnswer()); await lawGathered(LCALL.pc);
if (gone()) return;
await db.rpc('law_call_answer', { p_call: c.id, p_answer: LCALL.pc.localDescription.sdp });
lawCallWatch(null);
} catch (e) { const id = c.id; lawCallClean(); db.rpc('law_call_end', { p_call: id, p_status: 'failed' }).catch(() => {}); toast(e.message); }
}
function lawRingStart() { lawRingStop(); try { const ac = new (window.AudioContext || window.webkitAudioContext)(); const beep = () => { [0, 0.25].forEach(t0 => { const o = ac.createOscillator(), g = ac.createGain(); o.frequency.value = 660; g.gain.value = 0.08; o.connect(g); g.connect(ac.destination); o.start(ac.currentTime + t0); o.stop(ac.currentTime + t0 + 0.18); }); };
beep(); LCALL.ring = { ac, t: setInterval(beep, 2000) }; } catch (e) {} }
function lawRingStop() { if (LCALL.ring) { clearInterval(LCALL.ring.t); try { LCALL.ring.ac.close(); } catch (e) {} LCALL.ring = null; } }
const LSEEN = new Set();
async function lawCallCheck() {
if (!S.session || LCALL.id || document.visibilityState !== 'visible' || S.officeKind === 'acct') return;
const firm = /@firm\.waad\.app$/i.test((S.session.user || {}).email || '');
if (!firm && !(S.cid && typeof legalTeam === 'function' && legalTeam())) return;
const xs = await db.rpc('law_call_incoming').catch(() => []); const c = (xs || []).find(z => !LSEEN.has(z.id)); if (!c) return;
LSEEN.add(c.id); lawRingStart();
let o = $('#lcring'); if (!o) { o = document.createElement('div'); o.id = 'lcring'; document.body.appendChild(o); }
o.setAttribute('role', 'alertdialog');
o.style.cssText = 'position:fixed;top:16px;inset-inline:0;margin:auto;width:min(420px,94vw);z-index:9998;background:var(--card,#fff);color:inherit;border:1px solid var(--line);border-radius:14px;padding:14px;box-shadow:0 12px 40px rgba(0,0,0,.35)';
o.innerHTML = `<b>${esc(tr(c.kind === 'video' ? 'مكالمة فيديو واردة' : 'مكالمة صوتية واردة'))}</b><div><span data-nt>${esc(c.who)}</span> · <span data-nt>${esc(c.from_name || '')}</span></div><div class="small muted" data-nt>${esc(c.subject)}</div>
    <div class="row" style="gap:8px;margin-top:10px"><button type="button" class="btn pri" id="lcra">${esc(tr('الرد على المكالمة'))}</button><button type="button" class="btn danger" id="lcrd">${esc(tr('رفض'))}</button></div>`;
const gone = () => { lawRingStop(); o.remove(); clearTimeout(tm); }, tm = setTimeout(gone, 45000);
$('#lcra', o).onclick = () => { gone(); lawCallAccept(c); };
$('#lcrd', o).onclick = () => { gone(); db.rpc('law_call_end', { p_call: c.id, p_status: 'declined' }).catch(() => {}); };
}
