/* Customer service and talking inside the company (0188): the support mailbox → tickets with a response time, chat on the company's
   own website («محادثات الزوار»), and the internal chat («المحادثة الداخلية»). The pages poll every few seconds while open. */
let x5Timer = null;
const x5Tick = (fn, ms, h) => { clearInterval(x5Timer); x5Timer = setInterval(() => { if (!location.hash.startsWith(h)) { clearInterval(x5Timer); return; } if (document.hidden || document.querySelector('dialog[open]')) return; fn().catch(() => {}); }, ms); };
const x5Time = t => { const d = new Date(t); return (saT(t).slice(0, 10) === today() ? '' : fdate(t) + ' ') + d.toLocaleTimeString(dLoc('ar-SA-u-nu-latn'), { hour: '2-digit', minute: '2-digit' }); };

/* ----- 1. support mailbox and response time (in «تذاكر الدعم والصيانة») ----- */
// late = no staff answer yet and older than the company's response time
const tkLate = t => !t.first_reply_at && !['resolved', 'closed'].includes(t.status) && (Date.now() - new Date(t.created_at)) / 36e5 > n0((S.company || {}).support_sla_hours || 24);
function tkMailto(t) {   // the answer goes from the staff member's own mailbox; the ticket number in the subject brings the customer's reply back to the ticket
  const subj = `[${t.no}] ${t.subject}`.slice(0, 200);
  return 'mailto:' + encodeURIComponent(t.from_email) + '?subject=' + encodeURIComponent(subj);
}
async function supportMailDialog() {
  const [mb] = await db.get('support_mailboxes', { company_id: 'eq.' + S.cid }).catch(() => []);
  const ST = { ok: ['متصل', 'ok'], auth: ['كلمة مرور التطبيق غير صحيحة', 'bad'], connect: ['تعذّر الوصول إلى الخادم', 'bad'], error: ['خطأ في القراءة', 'bad'] };
  const d = modal(tr('بريد الدعم الفني'), `<p class="muted small">${esc(tr('اربط بريد الدعم الخاص بمنشأتك (مثل support@شركتك). يقرؤه وعد كل 10 دقائق للقراءة فقط: كل رسالة جديدة تصبح تذكرة، والرد الذي يحمل رقم التذكرة في عنوانه يُضاف إليها. لا يرسل وعد شيئا من بريدك، وتردّ أنت من بريدك.'))}</p>
    ${mb ? `<p>${mb.enabled ? `<span class="badge ${(ST[mb.last_status] || ['', 'wait'])[1]}">${esc(tr((ST[mb.last_status] || ['بانتظار أول قراءة'])[0]))}</span>` : `<span class="badge">${esc(tr('موقوف'))}</span>`} <span dir="ltr">${esc(mb.email)}</span>${mb.last_check_at ? ` · <span class="small muted">${esc(tr('آخر قراءة'))} ${x5Time(mb.last_check_at)} · ${esc(tr('المجموع'))} ${mb.total}</span>` : ''}</p>` : ''}
    <div class="fg">${field('عنوان البريد', inp('e', mb ? mb.email : '', 'dir="ltr" type="email" required'))}${field('خادم IMAP', inp('h', mb ? mb.host : 'imap.gmail.com', 'dir="ltr" required'))}
      ${field('اسم المستخدم (إن اختلف عن البريد)', inp('u', mb && mb.username !== mb.email ? mb.username : '', 'dir="ltr"'))}${field('كلمة مرور التطبيق', inp('p', '', `type="password" autocomplete="new-password" dir="ltr" ${mb ? `placeholder="${esc(tr('اتركها فارغة لإبقاء الحالية'))}"` : 'required'}`))}
      ${field('وقت الرد المستهدف (ساعات)', inp('sla', (S.company || {}).support_sla_hours || 24, 'type="number" min="1" max="720"'))}</div>
    <details class="small"><summary>${esc(tr('خطوات Gmail و Zoho و Outlook'))}</summary><p>${esc(tr('Gmail / Google Workspace: فعّل التحقق بخطوتين ثم أنشئ «كلمة مرور التطبيق» من حساب Google، والخادم imap.gmail.com. Zoho: الخادم imap.zoho.com أو imap.zoho.sa مع كلمة مرور تطبيق. Outlook / Microsoft 365: حوّل رسائل بريد الدعم تلقائيا إلى بريد Gmail مخصص من إعدادات Outlook ← البريد ← إعادة التوجيه، ثم اربط بريد Gmail هنا.'))}</p></details>
    ${mb && mb.enabled ? `<button type="button" class="btn sm danger" id="smoff">${esc(tr('إيقاف الربط وحذف كلمة المرور'))}</button>` : ''}`,
    { onOk: async f => { if (f.e && MS_HOST.test(String(f.h || '').trim().toLowerCase())) throw new Error(tr('لبريد Outlook حوّل رسائل الدعم إلى بريد Gmail مخصص ثم اربطه هنا (الخطوات أدناه)')); if (n0(f.sla) !== n0((S.company || {}).support_sla_hours || 24)) { await db.rpc('support_sla_set', { p_company: S.cid, p_hours: Math.round(n0(f.sla)) }); await loadContext(); }
      if (f.e && (f.p || mb)) await db.rpc('support_mailbox_set', { p_company: S.cid, p_email: f.e, p_host: f.h, p_username: f.u || '', p_password: f.p || '' });
      toast(tr('تم الحفظ')); route(); } });
  if ($('#smoff', d)) $('#smoff', d).onclick = async () => { await db.rpc('support_mailbox_off', { p_company: S.cid }); d.close(); toast(tr('أُوقف الربط')); route(); };
}
// called by the tickets page: buttons in the head, badges for e-mail/chat and late tickets, «الرد بالبريد» in the ticket
function tkExtras(page, rows) {
  const head = $('.head', page); if (!head) return;
  const box = document.createElement('div'); box.className = 'row'; box.style.gap = '6px';
  box.innerHTML = `<button type="button" class="btn sm" id="tkmail">📧 ${esc(tr('بريد الدعم'))}</button><a class="btn sm" href="#/webchat">💬 ${esc(tr('محادثات الزوار'))}</a>`;
  head.insertBefore(box, head.lastElementChild);
  $('#tkmail', page).onclick = () => supportMailDialog().catch(e => toast(e.message));
  const late = rows.filter(tkLate).length;
  if (late) { const n = document.createElement('div'); n.className = 'card'; n.style.cssText = 'padding:8px 12px;margin:8px 0;border-color:var(--bad,#c0392b)';
    n.textContent = late + ' ' + tr('تذاكر تجاوزت وقت الرد المستهدف دون رد') + ' (' + ((S.company || {}).support_sla_hours || 24) + ' ' + tr('ساعة') + ')'; head.after(n); }
}
const tkSrcBadge = t => t.source === 'portal' ? ` <span class="badge info">${esc(tr('من البوابة'))}</span>` : t.source === 'email' ? ` <span class="badge info">${esc(tr('من البريد'))}</span>` : t.source === 'chat' ? ` <span class="badge info">${esc(tr('من المحادثة'))}</span>` : '';

/* ----- 2. chat on the company's website ----- */
function siteBase() { return /*@SITE_URL*/new URL(location.pathname.includes('/site/app') ? '../' : './', location.href).href.replace(/app\/?$/, '')/*@*/; }
VIEWS['#/webchat'] = async (page, arg, q) => {
  if (!can('sales')) { page.innerHTML = `<p class="muted">${esc(tr('غير مصرح'))}</p>`; return; }
  const sel = q && q.get('c');
  const draw = async () => {
    const chats = await db.get('visitor_chats', { company_id: 'eq.' + S.cid, order: 'last_at.desc', limit: 200, select: 'id,company_id,name,contact,status,ticket_id,created_at,last_at,staff_seen_at' }).catch(() => []);
    const open = chats.filter(c => c.status === 'open'), c = chats.find(x => x.id === sel);
    const msgs = c ? await db.get('visitor_chat_msgs', { chat_id: 'eq.' + c.id, order: 'id' }).catch(() => []) : [];
    const key = (S.company || {}).chat_key;
    page.innerHTML = `<div class="head"><div><h1>${esc(tr('محادثات الزوار'))}</h1><div class="muted">${esc(tr('زوار موقع منشأتك يكتبون أسئلتهم من زر المحادثة، وتردّ عليهم هنا. المحادثة التي تحتاج متابعة تتحول إلى تذكرة.'))}</div></div><button type="button" class="btn" id="wcset">${esc(tr('زر المحادثة لموقعك'))}</button></div>
      ${key ? '' : `<div class="card"><p>${esc(tr('المحادثة غير مفعلة بعد. فعّلها من «زر المحادثة لموقعك» ثم ضع الشيفرة في موقعك.'))}</p></div>`}
      <div class="x5grid"><div class="card x5list">${chats.length ? chats.map(x => `<a href="#/webchat?c=${x.id}" class="x5it ${x.id === sel ? 'on' : ''}"><b>${esc(uN(x.name))}</b>${x.status === 'open' && (!x.staff_seen_at || x.staff_seen_at < x.last_at) ? ` <span class="badge bad">${esc(tr('جديد'))}</span>` : ''}${x.status === 'closed' ? ` <span class="badge">${esc(tr('مغلقة'))}</span>` : ''}<div class="small muted">${x5Time(x.last_at)}${x.contact ? ' · ' + esc(uT(x.contact)) : ''}</div></a>`).join('') : `<p class="muted">${esc(tr('لا توجد محادثات'))}</p>`}</div>
      <div class="card x5conv">${c ? `<div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:6px"><div><b>${esc(uN(c.name))}</b> <span class="small muted" dir="ltr">${esc(uT(c.contact) || '')}</span></div><div class="row" style="gap:6px">
          ${c.ticket_id ? `<a class="btn sm" href="#/tickets?s=all">${esc(tr('فُتحت تذكرة'))}</a>` : `<button type="button" class="btn sm" id="wctk">${esc(tr('تحويل إلى تذكرة'))}</button>`}${c.status === 'open' ? `<button type="button" class="btn sm" id="wccl">${esc(tr('إنهاء المحادثة'))}</button>` : ''}</div></div>
        <div class="x5msgs" id="wcm">${msgs.map(m => `<div class="x5m ${m.side === 'staff' ? 'me' : ''}"><div data-xm="visitor:${m.id}"${m.side === 'staff' ? ' data-mine' : ''}>${esc(uT(m.body))}</div><div class="small muted">${x5Time(m.at)}</div></div>`).join('')}</div>
        ${c.status === 'open' ? `<form id="wcf" class="row" style="gap:6px" novalidate><textarea name="b" rows="2" aria-label="${esc(tr('ردك'))}" placeholder="${esc(tr('ردك'))}" maxlength="2000" style="flex:1"></textarea><button class="btn pri">${esc(tr('إرسال'))}</button></form>` : ''}`
        : `<p class="muted">${esc(tr(open.length ? 'اختر محادثة' : 'لا توجد محادثات مفتوحة'))}</p>`}</div></div>`;
    $('#wcset', page).onclick = () => webchatSetup().catch(e => toast(e.message));
    const m = $('#wcm', page); if (m) m.scrollTop = m.scrollHeight; msgTr(page);
    if (c) {
      if (c.status === 'open' && (!c.staff_seen_at || c.staff_seen_at < c.last_at)) db.rpc('chat_seen', { p_chat: c.id }).catch(() => {});
      if ($('#wcf', page)) { const f = $('#wcf', page), ta = $('textarea', f); ta.onkeydown = e => { if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); f.requestSubmit(); } };
        f.onsubmit = async e => { e.preventDefault(); if (!ta.value.trim()) return; try { await db.rpc('chat_reply', { p_chat: c.id, p_body: ta.value }); await draw(); $('#wcf textarea', page) && $('#wcf textarea', page).focus(); } catch (x) { toast(x.message); } }; }
      if ($('#wctk', page)) $('#wctk', page).onclick = async () => { await db.rpc('chat_to_ticket', { p_chat: c.id }); toast(tr('فُتحت تذكرة')); draw(); };
      if ($('#wccl', page)) $('#wccl', page).onclick = async () => { await db.rpc('chat_close', { p_chat: c.id }); draw(); };
    }
  };
  await draw();
  x5Tick(async () => { const ta = $('#wcf textarea', page); if (ta && ta.value) return; await draw(); }, 6000, '#/webchat');
};
async function webchatSetup() {
  const c = S.company || {}, base = siteBase();
  const code = k => `<script src="${base}chat.js" data-key="${k}" data-lang="ar" async><\/script>`;
  const d = modal(tr('زر المحادثة لموقعك'), `<p class="muted small">${esc(tr('عند التفعيل يحصل موقعك على شيفرة قصيرة تضيف زر محادثة. الزائر يكتب اسمه وسؤاله، وتصل المحادثة إلى «محادثات الزوار». لا ملفات تعريف ارتباط ولا تتبع.'))}</p>
    <label class="row" style="gap:6px"><input type="checkbox" id="wcon" style="width:auto" ${c.chat_key ? 'checked' : ''}> ${esc(tr('تفعيل المحادثة'))}</label>
    ${field('رسالة الترحيب', `<textarea name="g" id="wcg" rows="2" maxlength="300">${esc(c.chat_greeting || '')}</textarea>`, 'wide')}
    ${c.chat_key ? `<p class="small">${esc(tr('ضع هذا السطر قبل نهاية الصفحة في موقعك:'))}</p><pre dir="ltr" class="small" style="white-space:pre-wrap;word-break:break-all;background:var(--line);padding:8px;border-radius:8px">${esc(code(c.chat_key))}</pre>
      <p class="small">${esc(tr('أو شارك رابط المحادثة مباشرة:'))} <a dir="ltr" target="_blank" rel="noopener" href="${esc(base + 'chat.html?k=' + c.chat_key)}">${esc(base + 'chat.html?k=' + c.chat_key)}</a></p>` : ''}`,
    { onOk: async () => { await db.rpc('chat_key_set', { p_company: S.cid, p_on: $('#wcon', d).checked, p_greeting: $('#wcg', d).value }); await loadContext(); toast(tr('تم الحفظ')); route(); } });
}

/* ----- 3. internal chat ----- */
async function chatNotifs(add, safe) {
  const u = await safe(db.rpc('chat_unread', { p_company: S.cid })); const n = u ? Object.values(u).reduce((a, b) => a + b, 0) : 0; NAVC.chat = n;
  if (n) add(n + ' ' + tr('رسائل غير مقروءة في المحادثة الداخلية'), '#/chat');
  // 0315: who mentioned me and where; each unread mention links to its message
  ((await safe(db.rpc('chat_added', { p_company: S.cid }))) || []).forEach(r => add((r.by || tr('زميل')) + ' ' + tr('أضافك إلى محادثة قسم') + ' ' + ((LANG === 'en' && r.dept_en) || uN(r.dept)), '#/chat?c=' + r.channel, { at: r.at, hot: 1 }));   // 0386
  if (n || has('owner')) { const CH_KIND = { dm: 'محادثة خاصة', exec: 'الإدارة العليا', managers: 'مديرو الأقسام', dept: 'مجموعة القسم', team: 'مجموعة الفريق' };
    ((await safe(db.rpc('chat_mentions', { p_company: S.cid }))) || []).forEach(m => add((m.by || tr('زميل')) + ' ' + tr('أشار إليك في') + ' ' + (m.name && !CH_KIND[m.kind] ? '«' + m.name + '»' : tr(CH_KIND[m.kind] || 'المحادثة الداخلية')),
      '#/chat?c=' + m.channel + '&m=' + m.post, { at: m.at, hot: 1 })); }
  if (can('sales') && (S.company || {}).chat_key) { const w = await safe(db.get('visitor_chats', { company_id: 'eq.' + S.cid, status: 'eq.open', select: 'id,last_at,staff_seen_at' }));
    const nw = (w || []).filter(x => !x.staff_seen_at || x.staff_seen_at < x.last_at).length; if (nw) add(nw + ' ' + tr('محادثات زوار بانتظار الرد'), '#/webchat', { hot: 1 }); }
}
VIEWS['#/chat'] = async (page, arg, q) => {
  const att = { files: [] };   // 0336: files picked for the next message
  let sel = q && q.get('c'), posts = [], last = 0, since = null, replyTo = null, ments = new Set(), seen = '', goTo = q ? +q.get('m') || 0 : 0, st = null, whole = false, lq = '';   // m: the message a mention in the bell points to (0315)
  await db.rpc('chat_ensure', { p_company: S.cid }).catch(() => {});
  let [ds, people, chans, rooms] = await Promise.all([db.get('departments', { company_id: 'eq.' + S.cid, select: 'id,name,name_en,head_id' }).catch(() => []), db.rpc('chat_people', { p_company: S.cid }).catch(() => []), db.get('chat_channels', { company_id: 'eq.' + S.cid, order: 'last_at.desc' }).catch(() => []), has('owner') ? db.rpc('chat_dept_rooms', { p_company: S.cid }).catch(() => []) : []]);
  const me = S.session.user.id, pn = {}; people.forEach(p => pn[p.user_id] = p.name);
  const dn = Object.fromEntries(ds.map(d => [d.id, (LANG === 'en' && d.name_en) || uN(d.name)])), dirs = await db.rpc('staff_directory', { p_company: S.cid }).catch(() => []), en = Object.fromEntries((dirs || []).map(e => [e.id, e.name || e.full_name]));
  const title = c => c.kind === 'exec' ? '🔒 ' + tr('الإدارة العليا') : c.kind === 'managers' ? '🔒 ' + tr('مديرو الأقسام') : c.kind === 'dept' ? tr('قسم') + ' ' + (dn[c.dept_id] || '') : c.kind === 'team' ? (c.lead_emp === S.emp ? tr('فريقي') : tr('فريق') + ' ' + (en[c.lead_emp] || tr('المدير'))) : c.kind === 'group' ? '🔒 ' + c.name : c.kind === 'channel' ? (c.post_by === 'admins' ? '📢 ' : '# ') + c.name : (pn[(c.members || []).find(u => u !== me)] || tr('زميل'));
  // 0386: the departments' rooms the owner reads without being in them stand apart from his own conversations
  const reads = new Set((rooms || []).filter(r => r.place === 'reader').map(r => r.channel)), mine = () => chans.filter(c => !reads.has(c.id));
  if (!sel && mine().length) sel = mine()[0].id;
  const co = S.company || {}, mgr = has('owner', 'admin', 'hr') || (!!S.emp && ds.some(d => d.head_id === S.emp)) || ((co.exec_members || []).includes(S.emp)) || co.chat_channels_by === 'all';   // 0309: managers open company-wide channels
  const canArch = c => (c.kind === 'channel' && (c.created_by === me || has('owner', 'admin', 'hr'))) || (c.kind === 'group' && c.created_by === me);
  const canPost = c => st && st.id === c.id ? !!st.post : !c.archived_at && (c.post_by !== 'admins' || c.created_by === me || has('owner', 'admin'));
  const reviewer = !!co.chat_review_on && (has('owner') || (co.chat_reviewers || []).includes(me));
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('المحادثة الداخلية'))}</h1><div class="muted">${esc(tr('قنوات للمنشأة كلها، ومجموعات للإدارة العليا ومديري الأقسام وكل قسم وفريق حسب الهيكل التنظيمي يدخلها أعضاؤها ويخرجون تلقائيا، ومجموعات ومحادثات خاصة.'))} ${esc(tr('الرسالة المحذوفة أو المعدلة تبقى محفوظة في سجل المنشأة.'))}</div></div>
      <div class="row" style="gap:6px;flex-wrap:wrap">${mgr ? `<button type="button" class="btn" id="chnew">+ ${esc(tr('قناة'))}</button>` : ''}<button type="button" class="btn" id="chgr">+ ${esc(tr('مجموعة خاصة'))}</button>${S.emp ? `<button type="button" class="btn" id="chup">${esc(tr('رسالة للإدارة'))}</button>` : ''}${has('owner', 'admin') ? `<button type="button" class="btn" id="chex">${esc(tr('أعضاء الإدارة العليا'))}</button>` : ''}${has('owner') ? `<button type="button" class="btn" id="chst">${esc(tr('إعدادات المحادثة'))}</button>` : ''}${reviewer ? `<a class="btn" href="#/chatreview">${esc(tr('الرسائل المحذوفة والمعدلة'))}</a>` : ''}${has('owner', 'admin') ? `<button type="button" class="btn" id="chrm">${esc(tr('محادثات الأقسام'))}</button>` : ''}<button type="button" class="btn pri" id="chdm">+ ${esc(tr('محادثة جديدة'))}</button></div></div>
    <div class="x5grid"><div class="card x5list"><input type="search" id="chq" placeholder="${esc(tr('ابحث في المحادثات'))}" aria-label="${esc(tr('ابحث في المحادثات'))}" autocomplete="off"><div id="chl"></div></div><div class="card x5conv" id="chc"></div></div>`;
  const list = async () => { const u = await db.rpc('chat_unread', { p_company: S.cid }).catch(() => ({}));
    const line = (c, n) => `<a href="#/chat?c=${c.id}" data-ch="${c.id}" class="x5it ${c.id === sel ? 'on' : ''}"><b>${esc(title(c))}</b>${c.archived_at ? ` <span class="badge">${esc(tr('مؤرشفة'))}</span>` : ''}${n ? ` <span class="badge bad">${n}</span>` : ''}</a>`, hit = c => arHit(title(c), lq), own = mine().filter(hit), red = chans.filter(c => reads.has(c.id) && hit(c)), keepOpen = lq || reads.has(sel) || ($('#chrd', page) || {}).open;
    $('#chl', page).innerHTML = (own.length ? own.map(c => line(c, (u || {})[c.id])).join('') : `<p class="muted">${esc(tr(lq ? 'لا توجد نتائج' : 'ابدأ بقناة عامة أو محادثة خاصة'))}</p>`)
      + (red.length ? `<details id="chrd"${keepOpen ? ' open' : ''}><summary class="small">${esc(tr('محادثات الأقسام'))} <span class="num">${red.length}</span></summary><p class="small muted" style="margin:4px 8px">${esc(tr('تطّلع عليها بصفتك المالك، بلا تنبيهات.'))}</p>${red.map(c => line(c, (rooms.find(r => r.channel === c.id) || {}).new)).join('')}</details>` : '');
    $$('[data-ch]', page).forEach(a => a.onclick = e => { e.preventDefault(); sel = a.dataset.ch; posts = []; last = 0; since = null; replyTo = null; ments = new Set(); seen = ''; st = null; history.replaceState(null, '', '#/chat?c=' + sel); list(); conv(); }); };
  // the first look takes the last 200 messages, then only the new and changed ones (0309)
  const fetchPosts = async c => {
    // a message older than those (a word found, an old mention): from it on (0386)
    const old = goTo && posts.length && !posts.some(p => p.id === goTo) && goTo < posts[0].id;
    if (!posts.length || old) { posts = await db.get('chat_posts', { channel_id: 'eq.' + c.id, order: 'id.desc', limit: 200 }).catch(() => []); whole = posts.length < 200; posts.reverse();
      if (goTo && posts.length && goTo < posts[0].id) { const w = await db.get('chat_posts', { channel_id: 'eq.' + c.id, id: 'gte.' + goTo, order: 'id', limit: 1000 }).catch(() => []); if (w.length) posts = w; } }
    else { const nw = await db.rpc('chat_since', { p_channel: c.id, p_after: last, p_since: since }).catch(() => []);
      nw.forEach(p => { const i = posts.findIndex(x => x.id === p.id); if (i >= 0) { posts[i] = p; Object.keys(MSG_TR).forEach(k => { if (k.startsWith('chat:') && k.endsWith(':' + p.id)) delete MSG_TR[k]; }); } else posts.push(p); }); }
    if (typeof chatFilesLoad === 'function') await chatFilesLoad(posts);   // 0336
    last = posts.length ? posts[posts.length - 1].id : 0; since = posts.reduce((m, p) => p.changed_at && (!m || p.changed_at > m) ? p.changed_at : m, since) || new Date(Date.now() - 1000).toISOString();
  };
  const msgHtml = p => { const mine = p.user_id === me, rp = p.reply_to && posts.find(x => x.id === p.reply_to);
    return `<div class="x5m ${mine ? 'me' : ''}" data-pid="${p.id}">${mine ? '' : `<div class="small"><b>${esc(pn[p.user_id] || '—')}</b></div>`}${rp ? `<div class="small muted" style="border-inline-start:3px solid var(--line3);padding-inline-start:6px;margin-bottom:3px">↩ ${esc(pn[rp.user_id] || '')}: ${esc(rp.deleted_at ? tr('حُذفت هذه الرسالة') : uT(String(rp.body).slice(0, 80)))}</div>` : ''}
      ${p.deleted_at ? `<div class="small" style="font-style:italic;opacity:.8">🚫 ${esc(tr('حُذفت هذه الرسالة'))}</div>` : `<div data-xm="chat:${p.id}"${mine ? ' data-mine' : ''}>${esc(uT(p.body))}</div>`}${typeof chatFilesHtml === 'function' ? chatFilesHtml(p) : ''}
      <div class="small muted">${x5Time(p.at)}${p.edited_at && !p.deleted_at ? ' · ' + esc(tr('معدّلة')) : ''}${(p.mentions || []).includes(me) ? ' · @' + esc(tr('أنت')) : ''}
        ${p.deleted_at ? '' : `<a href="#" data-rp="${p.id}" aria-label="${esc(tr('رد'))}">↩</a>${mine ? `${st && st.post === false ? '' : ` <a href="#" data-ed="${p.id}" aria-label="${esc(tr('تعديل'))}">✎</a>`} <a href="#" data-dl="${p.id}" aria-label="${esc(tr('حذف'))}">🗑</a>` : ''}`}</div></div>`; };
  const conv = async () => {
    const c = chans.find(x => x.id === sel), box = $('#chc', page);
    if (!c) { box.innerHTML = `<p class="muted">${esc(tr('اختر محادثة'))}</p>`; return; }
    // 0386: am I still in, may I write, and who was added or removed; whoever was taken out stops seeing it at once
    const gate = c.kind === 'dept' || c.kind === 'group' ? await db.rpc('chat_room_state', { p_channel: c.id }).catch(() => null) : null; if (sel !== c.id) return;
    if (gate && !gate.in) { chans = chans.filter(x => x.id !== c.id); posts = []; last = 0; since = null; seen = ''; st = null; sel = null; box.innerHTML = `<p class="muted" id="chgone">${esc(tr('لم تعد من أعضاء هذه المحادثة'))}</p>`; list(); return; }
    if (gate && 'post' in gate) st = Object.assign(gate, { id: c.id }); else if (!gate && (c.kind === 'channel' || c.kind === 'dm')) st = null;
    if (st && st.fresh) { st.fresh = false; db.rpc('chat_room_seen', { p_channel: c.id }).catch(() => {}); }
    await fetchPosts(c); if (sel !== c.id) return;
    const log = st && st.log ? C96.logFrom(posts, st.log, whole) : [];
    const sig = posts.map(p => p.id + (p.changed_at || '')).join(',') + '|' + log.length + (st ? st.post : '') + goTo; if (sig === seen && $('#chm', box)) return; seen = sig;
    const keep = $('#chf textarea', box) ? $('#chf textarea', box).value : '';
    box.innerHTML = `<div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:6px"><span><b>${esc(title(c))}</b>${st && st.place ? `<span class="small muted" id="chown" style="display:block">${esc(tr('يطّلع عليها مالك المنشأة'))}${st.owner_from ? ' ' + esc(tr('من')) + ' ' + fdate(st.owner_from) : ''}</span>` : ''}${st && st.place === 'guest' ? `<span class="small muted" style="display:block">${esc(tr('أنت ضيف: تقرأ ما كُتب منذ'))} ${x5Time(st.since || new Date())}</span>` : ''}</span><span class="row" style="gap:6px"><button type="button" class="btn sm" id="chfd" aria-label="${esc(tr('بحث في المحادثة'))}">🔍</button>${st && st.place ? `<button type="button" class="btn sm" id="chmb">${esc(tr(st.boss ? 'أعضاء محادثة القسم' : 'الأعضاء'))}</button>${st.leave ? `<button type="button" class="btn sm" id="chrl">${esc(tr('مغادرة'))}</button>` : ''}` : ''}${c.kind === 'group' ? `<span class="small muted num">${(c.members || []).length}</span>${c.created_by === me && !c.archived_at ? `<button type="button" class="btn sm" id="chgs">${esc(tr('الأعضاء'))}</button>` : c.created_by !== me ? `<button type="button" class="btn sm" id="chlv">${esc(tr('مغادرة'))}</button>` : ''}` : ''}${canArch(c) && !c.archived_at ? `<button type="button" class="btn sm" id="charc">${esc(tr('أرشفة'))}</button>` : ''}</span></div>
      <div class="x5msgs" id="chm">${C96.timeline(posts, log).map(x => x.post ? msgHtml(x.post) : c96Log(x.log)).join('') || `<p class="muted">${esc(tr('لا رسائل بعد'))}</p>`}</div>
      ${canPost(c) ? `<div id="chrp" class="small muted"></div><form id="chf" class="row" style="gap:6px" novalidate><button type="button" class="btn sm" id="chat" aria-label="${esc(tr('إشارة إلى زميل'))}">@</button><textarea name="b" rows="2" maxlength="4000" aria-label="${esc(tr('اكتب رسالة'))}" placeholder="${esc(tr('اكتب رسالة'))}" style="flex:1"></textarea><button class="btn pri">${esc(tr('إرسال'))}</button></form>`
        : `<p class="small muted">${esc(tr(c.archived_at ? 'القناة مؤرشفة: للقراءة فقط' : c.kind === 'dept' ? 'لك القراءة فقط في هذه المحادثة' : 'قناة إعلانات: للقراءة فقط'))}</p>`}`;
    const m = $('#chm', box); m.scrollTop = m.scrollHeight;
    if (goTo) { const t = $(`[data-pid="${goTo}"]`, m); goTo = 0; if (t) { t.scrollIntoView({ block: 'center' }); t.style.outline = '2px solid var(--pri, #C9B27B)'; setTimeout(() => { t.style.outline = ''; }, 4000); } }
    msgTr(box); if (typeof chatFilesBind === 'function') chatFilesBind(box);
    const drawReply = () => { const r = replyTo && posts.find(x => x.id === replyTo), el = $('#chrp', box); if (!el) return; el.innerHTML = r ? `↩ ${esc(pn[r.user_id] || '')}: ${esc(uT(String(r.body).slice(0, 80)))} <a href="#" id="chrpx">×</a>` : ''; if ($('#chrpx', box)) $('#chrpx', box).onclick = e => { e.preventDefault(); replyTo = null; drawReply(); }; };
    $$('[data-rp]', box).forEach(a => a.onclick = e => { e.preventDefault(); replyTo = +a.dataset.rp; drawReply(); const ta = $('#chf textarea', box); if (ta) ta.focus(); });
    $$('[data-ed]', box).forEach(a => a.onclick = e => { e.preventDefault(); const p = posts.find(x => x.id === +a.dataset.ed);
      modal(tr('تعديل الرسالة'), `<textarea name="b" rows="4" maxlength="4000" required>${esc(p.body)}</textarea><p class="small muted">${esc(tr('يبقى النص السابق محفوظا في سجل المنشأة.'))}</p>`, { onOk: async f => { await db.rpc('chat_post_edit', { p_post: p.id, p_body: f.b }); await conv(); } }); });
    $$('[data-dl]', box).forEach(a => a.onclick = async e => { e.preventDefault(); if (!await confirmBox(tr('حذف الرسالة'), tr('تظهر للآخرين «حُذفت هذه الرسالة»، ويبقى نصها محفوظا في سجل المنشأة.'), tr('حذف'))) return;
      try { await db.rpc('chat_post_delete', { p_post: +a.dataset.dl }); await conv(); } catch (x) { toast(x.message); } });
    const f = $('#chf', box);
    if (f) { let sending = false; const ta = $('textarea', f); ta.value = keep; drawReply(); if (typeof chatAttachBtn === 'function') chatAttachBtn(f, att);
      ta.onkeydown = e => { if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); f.requestSubmit(); } };
      $('#chat', box).onclick = () => { const d = modal(tr('إشارة إلى زميل'), `<select name="u" aria-label="${esc(tr('الزميل'))}">${people.filter(p => p.user_id !== me).map(p => opt(p.user_id, uN(p.name))).join('')}</select>`, { ok: 'إضافة', onOk: async x => { ments.add(x.u); ta.value = (ta.value ? ta.value.replace(/\s*$/, ' ') : '') + '@' + (pn[x.u] || '') + ' '; ta.focus(); } }); };
      f.onsubmit = async e => { e.preventDefault(); let v = ta.value.trim(); if (!v && (att.files || []).length) v = '📎 ' + att.files.map(x => x.name).join('، ').slice(0, 300); if (!v || sending) return; sending = true;   // a double tap sent it twice
        const mt = [...ments].filter(u => v.includes('@' + (pn[u] || '\u0000')));
        try { const [np] = await db.ins('chat_posts', Object.assign({ channel_id: c.id, company_id: S.cid, body: v }, replyTo ? { reply_to: replyTo } : {}, mt.length ? { mentions: mt } : {}));
          if ((att.files || []).length && np && typeof chatFilesSend === 'function') { const fs = att.files; att.reset(); try { await chatFilesSend(np.id, fs); } catch (x2) { toast(x2.message); } CHAT_FILES.delete(np.id); } ta.value = ''; replyTo = null; ments = new Set(); await conv(); $('#chf textarea', box) && $('#chf textarea', box).focus(); } catch (x) { toast(x.message); } finally { sending = false; } }; }
    if (last) db.rpc('chat_read', { p_channel: c.id, p_last: last }).then(() => { const r = (rooms || []).find(x => x.channel === c.id); if (r) { NAVC.chat = Math.max(0, n0(NAVC.chat) - n0(r.new)); r.new = 0; drawNav(); } return list(); }).catch(() => {});
    $('#chfd', box).onclick = () => c96Find(c.id, pn, id => { goTo = id; seen = ''; conv(); });
    if ($('#chmb', box)) $('#chmb', box).onclick = () => c96Members(c.id, dn[c.dept_id] || '', () => { seen = ''; conv(); });
    if ($('#chrl', box)) $('#chrl', box).onclick = async () => { if (!await confirmBox(tr('مغادرة'), tr('تخرج من هذه المحادثة ويظهر ذلك لأعضائها.'), tr('مغادرة'))) return; try { await db.rpc('chat_room_leave', { p_channel: c.id }); location.hash = '#/chat'; route(); } catch (x) { toast(x.message); } };
    if ($('#chgs', box)) $('#chgs', box).onclick = () => grpBox(c);
    if ($('#chlv', box)) $('#chlv', box).onclick = async () => { try { await db.rpc('chat_leave', { p_channel: c.id }); location.hash = '#/chat'; route(); } catch (x) { toast(x.message); } };
    if ($('#charc', box)) $('#charc', box).onclick = () => modal(tr('أرشفة القناة'), `<p>${esc(tr('تصبح القناة للقراءة فقط وتبقى رسائلها محفوظة.'))}</p>`, { ok: 'أرشفة', onOk: async () => { await db.rpc('chat_channel_archive', { p_channel: c.id }); route(); } });
  };
  const ticks = (rows, on) => `${rows.length > 8 ? `<input type="search" data-tkq placeholder="${esc(tr('ابحث بالاسم'))}" aria-label="${esc(tr('ابحث بالاسم'))}" autocomplete="off" style="margin:6px 0">` : ''}<div class="card" data-tkl style="max-height:260px;overflow:auto;margin:0">${rows.map(([id, n]) => `<label class="row small" style="gap:6px"><input type="checkbox" data-cg="${esc(id)}" style="width:auto"${on.includes(id) ? ' checked' : ''}> <span data-nt>${esc(n)}</span></label>`).join('')}</div>`;
  const grpBox = c => { const d = modal(tr(c ? 'أعضاء المجموعة' : 'مجموعة خاصة'), field('اسم المجموعة', inp('n', c ? c.name : '', 'required maxlength="60"')) + ticks(people.filter(p => p.user_id !== me).map(p => [p.user_id, p.name]), c ? c.members || [] : []), { onOk: async f => {
    const ids = $$('[data-cg]:checked', d).map(x => x.dataset.cg); if (c) { await db.rpc('chat_group_set', { p_channel: c.id, p_name: f.n, p_users: ids }); route(); } else { const id = await db.rpc('chat_group_new', { p_company: S.cid, p_name: f.n, p_users: ids }); location.hash = '#/chat?c=' + id; } } }); };
  $('#chgr', page).onclick = () => grpBox(null);
  if ($('#chex', page)) $('#chex', page).onclick = async () => { const em = await employeesMap(), d = modal(tr('أعضاء الإدارة العليا'), `<p class="small muted" style="margin-top:0">${esc(tr('المالك ومدير النظام أعضاء دائما. اختر من ينضم إليهم، مثل الرئيس التنفيذي ونوابه.'))}</p>` + ticks(Object.values(em).filter(e => onJob(e)).map(e => [e.id, e.full_name + ' · ' + (e.job_title || e.emp_no)]), (S.company || {}).exec_members || []),
    { onOk: async () => { const ids = $$('[data-cg]:checked', d).map(x => x.dataset.cg); await db.rpc('exec_members_set', { p_company: S.cid, p_emps: ids }); S.company.exec_members = ids; toast(tr('تم الحفظ')); route(); } }); };
  if ($('#chnew', page)) $('#chnew', page).onclick = () => modal(tr('قناة جديدة'), field('اسم القناة', inp('n', '', 'required maxlength="60"')) + `<label class="row small" style="gap:6px;margin-top:8px"><input type="checkbox" name="ro" style="width:auto"> ${esc(tr('قناة إعلانات: يكتب فيها منشئها والمالك ومدير النظام، ويقرأ الجميع'))}</label>`, { onOk: async f => {
    const [r] = await db.ins('chat_channels', { company_id: S.cid, kind: 'channel', name: f.n.trim(), created_by: me, post_by: f.ro ? 'admins' : 'all' }); location.hash = '#/chat?c=' + r.id; } });
  $('#chdm', page).onclick = () => c96New();
  if ($('#chrm', page)) $('#chrm', page).onclick = () => c96Rooms(() => { seen = ''; conv(); });
  $('#chq', page).oninput = e => { lq = e.target.value.trim(); list(); };
  if ($('#chup', page)) $('#chup', page).onclick = async () => { const x = await db.rpc('chat_up_people', { p_company: S.cid });
    const d = modal(tr('رسالة للإدارة'), `<p class="small muted" style="margin-top:0">${esc(tr(x.rule === 'open' ? 'تراسل مديرك أو مدير مديرك مباشرة.' : 'تراسل مديرك مباشرة، ورسالتك لمدير مديرك يكون مديرك فيها نسخة. للشكاوى الرسمية استخدم «بلاغ سري».'))}</p>
      ${(x.up || []).map(u => `<div class="row" style="justify-content:space-between;margin:6px 0"><span><b data-nt>${esc((LANG === 'en' && u.name_en) || u.name)}</b> <span class="small muted">${esc(uN(u.job) || '')} · ${esc(tr(u.level === 1 ? 'مديري' : 'مدير مديري'))}</span></span>${u.can ? `<button type="button" class="btn sm pri" data-up="${u.level}">${esc(tr('مراسلة'))}</button>` : `<span class="small muted">${esc(tr('بلا حساب في وعد'))}</span>`}</div>`).join('') || `<p class="muted">${esc(tr('لا يوجد مدير مسجل لك في الهيكل'))}</p>`}`, {});
    $$('[data-up]', d).forEach(b => b.onclick = async () => { try { const id = await db.rpc('chat_up', { p_company: S.cid, p_level: +b.dataset.up }); d.close(); location.hash = '#/chat?c=' + id; } catch (e) { toast(e.message); } }); };
  if ($('#chst', page)) $('#chst', page).onclick = () => { const d = modal(tr('إعدادات المحادثة'), `<div class="fg">
      ${field('من يفتح قنوات للمنشأة كلها', `<select name="by">${opt('managers', tr('المالك ومدير النظام والموارد البشرية والمديرون'), co.chat_channels_by)}${opt('all', tr('كل الموظفين'), co.chat_channels_by)}</select>`, 'wide')}
      ${field('رسالة الموظف لمدير مديره', `<select name="sk">${opt('copy', tr('يكون المدير المباشر نسخة فيها'), co.chat_skip_level)}${opt('open', tr('مباشرة دون المدير'), co.chat_skip_level)}</select>`, 'wide')}</div>
      <h3>${esc(tr('الاطلاع على الرسائل المحذوفة والمعدلة'))}</h3><p class="small muted">${esc(tr('نص الرسالة المحذوفة أو المعدلة يُحفظ دائما ولا يراه أحد. عند تفعيل هذا الخيار يطّلع عليه المالك ومن تسميهم هنا فقط، لتحقيق رسمي، ويُسجَّل كل اطلاع بسببه. فريق وعد لا يطّلع عليه أبدا.'))}</p>
      <label class="row small" style="gap:6px"><input type="checkbox" name="on" style="width:auto"${co.chat_review_on ? ' checked' : ''}> ${esc(tr('تفعيل الاطلاع للتحقيق الرسمي'))}</label>${ticks(people.filter(p => p.user_id !== me).map(p => [p.user_id, p.name]), co.chat_reviewers || [])}`,
    { onOk: async f => { await db.rpc('chat_review_set', { p_company: S.cid, p_on: !!f.on, p_users: $$('[data-cg]:checked', d).map(x => x.dataset.cg) });
      await db.upd('companies', { id: 'eq.' + S.cid }, { chat_channels_by: f.by, chat_skip_level: f.sk }); await loadContext(); toast(tr('تم الحفظ')); route(); } }); };
  $('#dlg').oninput = e => { if (e.target.matches('[data-tkq]')) { const l = e.target.nextElementSibling; $$('label', l).forEach(x => { x.hidden = !arHit(x.textContent, e.target.value); x.style.display = x.hidden ? 'none' : ''; }); } };
  await list(); await conv();
  x5Tick(async () => { await conv(); }, 5000, '#/chat');
};
// the reviewers' page: changed and deleted messages (no text), the kept text after a written reason, and the trail of readings
VIEWS['#/chatreview'] = async page => {
  const [rows, trail, people] = await Promise.all([db.rpc('chat_changed', { p_company: S.cid }), db.rpc('chat_review_trail', { p_company: S.cid }), db.rpc('chat_people', { p_company: S.cid }).catch(() => [])]);
  const pn = {}; people.forEach(p => pn[p.user_id] = p.name);
  const KD = { channel: 'قناة', group: 'مجموعة', dm: 'محادثة خاصة', dept: 'قسم', team: 'فريق', exec: 'الإدارة العليا', managers: 'مديرو الأقسام' };
  page.innerHTML = `<div class="head"><div><a href="#/chat" class="small back">${esc(tr('المحادثة الداخلية'))}</a><h1>${esc(tr('الرسائل المحذوفة والمعدلة'))}</h1><div class="muted small">${esc(tr('للتحقيق الرسمي فقط: لا يظهر النص إلا بعد كتابة السبب، ويُسجَّل كل اطلاع باسمك.'))}</div></div></div>
    <div class="card" id="crv">${tbl([{ t: 'الوقت', h: r => `<span class="num">${esc(saT(r.at))}</span>` }, { t: 'الكاتب', h: r => esc(pn[r.by] || '—') }, { t: 'المكان', h: r => esc(tr(KD[r.kind] || r.kind)) + (r.name ? ' · <span data-nt>' + esc(uN(r.name)) + '</span>' : '') },
      { t: 'ما حدث', h: r => r.deleted_at ? `<span class="badge bad">${esc(tr('حُذفت'))}</span>` : `<span class="badge wait">${esc(tr('عُدّلت'))}</span>` }], rows, { onRow: true, empty: 'لا توجد رسائل محذوفة أو معدلة' })}</div>
    <div class="card"><h2>${esc(tr('سجل الاطلاع'))}</h2>${tbl([{ t: 'الوقت', h: r => `<span class="num">${esc(saT(r.at))}</span>` }, { t: 'من اطّلع', k: 'by' }, { t: 'السبب', k: 'reason' }], trail, { empty: 'لا يوجد' })}</div>`;
  bindRows($('#crv', page), rows, r => modal(tr('سبب الاطلاع'), field('السبب (رقم التحقيق أو القرار)', inp('rs', '', 'required minlength="10" maxlength="500"'), 'wide'), { ok: 'اطلاع', onOk: async f => {
    const x = await db.rpc('chat_kept', { p_post: r.post, p_reason: f.rs });
    setTimeout(() => modal(tr('النصوص المحفوظة'), (x.versions || []).map(v => `<div class="card"><div class="small muted">${esc(tr(v.kind === 'delete' ? 'قبل الحذف' : 'قبل التعديل'))} · ${esc(pn[v.by] || '')} · <span class="num">${esc(saT(v.at))}</span></div><div data-nt style="white-space:pre-wrap">${esc(v.body)}</div></div>`).join('')
      + (x.deleted_at ? '' : `<div class="card"><div class="small muted">${esc(tr('النص الحالي'))}</div><div data-nt style="white-space:pre-wrap">${esc(x.now)}</div></div>`), {}), 50); } }));
};

/* ----- 4. warehouse bins and pick / pack lists (0189) ----- */
async function x5Whs() { return db.get('warehouses', { company_id: 'eq.' + S.cid, order: 'name', select: 'id,name,code' }).catch(() => []); }
VIEWS['#/bins'] = async (page, arg, q) => {
  const whs = await x5Whs(); const wh = (q && q.get('w')) || (whs[0] || {}).id;
  if (!wh) { page.innerHTML = `<div class="head"><h1>${esc(tr('مواقع التخزين'))}</h1></div><p class="muted">${esc(tr('أضف مستودعا أولا'))}</p>`; return; }
  const [bins, st] = await Promise.all([db.get('stock_bins', { warehouse_id: 'eq.' + wh, order: 'code' }), db.rpc('bin_stock', { p_company: S.cid, p_wh: wh }).catch(() => [])]);
  const live = bins.filter(b => b.active);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مواقع التخزين'))}</h1><div class="muted">${esc(tr('الرفوف والصفوف داخل المستودع. مكان الصنف سجل مستقل لا يغيّر كمية المخزون ولا قيمته.'))}</div></div>
      <div class="row" style="gap:6px"><select id="bwh" aria-label="${esc(tr('المستودع'))}">${whs.map(w => opt(w.id, uN(w.name), wh)).join('')}</select><button type="button" class="btn" id="bnew">+ ${esc(tr('موقع'))}</button><button type="button" class="btn pri" id="bput">${esc(tr('تخزين أو نقل'))}</button></div></div>
    <div class="card"><h2>${esc(tr('المواقع'))}</h2>${live.length ? `<div data-lf>${live.map(b => `<span class="badge" style="margin:2px">${esc(b.code)}${b.name ? ' · ' + esc(uN(b.name)) : ''}</span>`).join('')}</div>` : `<p class="muted">${esc(tr('لا توجد مواقع بعد'))}</p>`}</div>
    ${tbl([{ t: 'الصنف', h: x => `<span class="num">${esc(x.code)}</span> ${esc(uN(x.name))}` }, { t: 'في المستودع', r: 1, h: x => qtyTxt(x.on_hand) },
      { t: 'المواقع', h: x => x.bins.map(b => `<span class="badge">${esc(b.code)}: ${qtyTxt(b.qty)}</span>`).join(' ') || '—' },
      { t: 'غير مخزّن في موقع', r: 1, h: x => n0(x.unplaced) > 0 ? `<span class="wait">${qtyTxt(x.unplaced)}</span>` : '0' }], st, { empty: 'لا مخزون في هذا المستودع' })}`;
  $('#bwh', page).onchange = e => location.hash = '#/bins?w=' + e.target.value;
  $('#bnew', page).onclick = () => modal(tr('موقع جديد'), `<div class="fg">${field('الرمز (مثل A-01-02)', inp('c', '', 'required dir="ltr" maxlength="30" pattern="[A-Za-z0-9][A-Za-z0-9._/-]*"'))}${field('الوصف', inp('n', '', 'maxlength="80"'))}</div>`,
    { onOk: async f => { await db.ins('stock_bins', { company_id: S.cid, warehouse_id: wh, code: f.c.trim(), name: f.n.trim() || null }); route(); } });
  $('#bput', page).onclick = () => { const bo = (sel, none) => `<option value="">${esc(tr(none))}</option>` + live.map(b => opt(b.id, b.code)).join('');
    modal(tr('تخزين أو نقل'), `<div class="fg">${field('الصنف', `<select name="i" required>${st.map(x => opt(x.item, x.code + ' · ' + uN(x.name))).join('')}</select>`, 'wide')}
      ${field('من', `<select name="f">${bo('f', 'غير مخزّن في موقع')}</select>`)}${field('إلى', `<select name="t">${bo('t', 'خارج المواقع')}</select>`)}${field('الكمية', inp('q', '', 'type="number" min="0.001" step="0.001" required'))}${field('ملاحظة', inp('n', ''))}</div>`,
      { onOk: async f => { await db.rpc('bin_move', { p_company: S.cid, p_wh: wh, p_item: f.i, p_from: f.f || null, p_to: f.t || null, p_qty: +f.q, p_note: f.n }); toast(tr('تم الحفظ')); route(); } }); };
};
const PK_S = { open: ['بانتظار التجهيز', 'wait'], picked: ['جُهّزت', 'info'], packed: ['غُلّفت', 'info'], done: ['سُلّمت للشحن', 'ok'], cancelled: ['ملغاة', ''] };
VIEWS['#/picking'] = async (page, arg, q) => {
  const [rows, whs, em, orders] = await Promise.all([db.get('pick_lists', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 300 }), x5Whs(), namesMap().catch(() => ({})),
    db.get('sales_orders', { company_id: 'eq.' + S.cid, kind: 'eq.order', status: 'eq.open', order: 'date.desc', limit: 200, select: 'id,no,party_id,warehouse_id' }).catch(() => [])]);
  const whm = {}; whs.forEach(w => whm[w.id] = w.name); const pm = {}; (await db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', select: 'id,name' }).catch(() => [])).forEach(p => pm[p.id] = p.name);
  const st = (q && q.get('s')) || 'active', ls = rows.filter(r => st === 'all' || (st === 'active' ? ['open', 'picked', 'packed'].includes(r.status) : r.status === st));
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('قوائم التجهيز والتغليف'))}</h1><div class="muted">${esc(tr('أمر عمل المستودع: ما يُجمع من كل موقع لأمر البيع، ثم التغليف والتسليم للشحن. إذن التسليم أو الفاتورة يخصم المخزون كالمعتاد.'))}</div></div><button class="btn pri" id="pkn">+ ${esc(tr('قائمة تجهيز'))}</button></div>
    <div class="tabs" style="max-width:420px">${[['active', 'الجارية'], ['done', 'المنتهية'], ['all', 'الكل']].map(([k, t]) => `<button type="button" class="${st === k ? 'on' : ''}" data-go="#/picking?s=${k}">${esc(tr(t))}</button>`).join('')}</div>
    ${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'أمر البيع', h: r => esc((orders.find(o => o.id === r.order_id) || {}).no || (r.order_id ? '✓' : '—')) }, { t: 'العميل', h: r => esc(pm[r.party_id] || '—') },
      { t: 'المستودع', h: r => esc(whm[r.warehouse_id] || '') }, { t: 'المسؤول', h: r => esc(uT((em[r.assigned_to] || {}).full_name) || '—') }, { t: 'الحالة', h: r => `<span class="badge ${PK_S[r.status][1]}">${esc(tr(PK_S[r.status][0]))}</span>` }], ls, { empty: 'لا توجد قوائم', onRow: true })}`;
  const emps = Object.values(em).filter(e => onJob(e));
  $('#pkn', page).onclick = () => { const d = modal(tr('قائمة تجهيز'), `<div class="fg">${field('من أمر بيع مفتوح', `<select name="o"><option value="">${esc(tr('— أصناف يدويا —'))}</option>${orders.map(o => opt(o.id, o.no + ' · ' + (pm[o.party_id] || ''))).join('')}</select>`, 'wide')}
      ${field('المستودع', `<select name="w">${whs.map(w => opt(w.id, uN(w.name))).join('')}</select>`)}${field('المسؤول', `<select name="a"><option value="">—</option>${emps.map(e => opt(e.id, uT(e.full_name))).join('')}</select>`)}</div>
      <div id="pkman"><p class="small muted">${esc(tr('أو أصناف يدويا:'))}</p><div class="fg" id="pkl"></div></div>`,
    { onOk: async f => { const lines = []; for (let i = 0; i < 5; i++) if (f['i' + i] && +f['q' + i] > 0) lines.push({ item: f['i' + i], qty: +f['q' + i] });
      const id = await db.rpc('pick_create', { p_company: S.cid, p_order: f.o || null, p_wh: f.o ? null : f.w, p_lines: f.o ? null : lines, p_assigned: f.a || null }); toast(tr('تم الحفظ')); location.hash = '#/picking?open=' + id; } });
    db.get('items', { company_id: 'eq.' + S.cid, type: 'eq.stock', active: 'eq.true', order: 'code', select: 'id,code,name' }).then(items => {
      $('#pkl', d).innerHTML = [0, 1, 2, 3, 4].map(i => field('الصنف', `<select name="i${i}" aria-label="${esc(tr('الصنف'))} ${i + 1}"><option value="">—</option>${items.map(x => opt(x.id, x.code + ' · ' + uN(x.name))).join('')}</select>`) + field('الكمية', inp('q' + i, '', `type="number" min="0" step="0.001" aria-label="${esc(tr('الكمية'))} ${i + 1}"`))).join(''); }).catch(() => {});
    $('[name=o]', d).onchange = e => { $('#pkman', d).hidden = !!e.target.value; }; };
  const openList = async r => {
    const [lines, bins] = await Promise.all([db.get('pick_lines', { pick_id: 'eq.' + r.id, order: 'id' }), db.get('stock_bins', { warehouse_id: 'eq.' + r.warehouse_id, order: 'code' })]);
    const items = lines.length ? await db.get('items', { id: 'in.(' + [...new Set(lines.map(l => l.item_id))].join(',') + ')', select: 'id,code,name' }) : []; const im = {}; items.forEach(i => im[i.id] = i); const bm = {}; bins.forEach(b => bm[b.id] = b.code);
    lines.sort((a, b) => String(bm[a.bin_id] || '~').localeCompare(String(bm[b.bin_id] || '~')));   // walk the warehouse in bin order
    const open = r.status === 'open';
    const d = modal(r.no + ' · ' + tr(PK_S[r.status][0]), `<div id="pkp"><p class="small muted">${esc(whm[r.warehouse_id] || '')}${r.party_id ? ' · ' + esc(pm[r.party_id] || '') : ''}${r.boxes ? ' · ' + r.boxes + ' ' + esc(tr('صناديق')) + (r.weight_kg ? ' · ' + qtyTxt(r.weight_kg) + ' ' + esc(tr('كجم')) : '') : ''}</p>
      <div class="tw"><table class="lines"><thead><tr><th>${esc(tr('الموقع'))}</th><th>${esc(tr('الصنف'))}</th><th>${esc(tr('المطلوب'))}</th><th>${esc(tr('المجهّز'))}</th></tr></thead><tbody>${lines.map(l => `<tr>
        <td>${open ? `<select data-lb="${l.id}" aria-label="${esc(tr('الموقع'))}"><option value="">—</option>${bins.map(b => opt(b.id, b.code, l.bin_id || '')).join('')}</select>` : esc(bm[l.bin_id] || '—')}</td><td><span class="num">${esc((im[l.item_id] || {}).code || '')}</span> ${esc(uN((im[l.item_id] || {}).name) || '')}</td>
        <td class="num">${qtyTxt(l.qty)}</td><td>${open ? `<input data-lq="${l.id}" type="number" min="0" max="${l.qty}" step="0.001" value="${l.qty}" style="width:100px" aria-label="${esc(tr('المجهّز'))}">` : qtyTxt(l.picked)}</td></tr>`).join('')}</tbody></table></div></div>
      ${r.status === 'picked' ? `<div class="fg">${field('عدد الصناديق', inp('bx', 1, 'type="number" min="1" id="pkbx"'))}${field('الوزن (كجم)', inp('wt', '', 'type="number" min="0" step="0.01" id="pkwt"'))}</div>` : ''}
      <div class="row" style="gap:6px;flex-wrap:wrap"><button type="button" class="btn sm" id="pkpr">${esc(tr('طباعة'))}</button>${open ? `<button type="button" class="btn sm danger" id="pkcx">${esc(tr('إلغاء القائمة'))}</button>` : ''}${r.status === 'packed' ? `<button type="button" class="btn sm pri" id="pkdn">${esc(tr('سُلّمت للشحن'))}</button>` : ''}</div>`,
      { wide: true, ok: open ? 'تأكيد التجهيز' : r.status === 'picked' ? 'تأكيد التغليف' : 'إغلاق', onOk: async () => {
        if (open) await db.rpc('pick_confirm', { p_pick: r.id, p_lines: lines.map(l => ({ line: l.id, picked: +$(`[data-lq="${l.id}"]`, d).value, bin: $(`[data-lb="${l.id}"]`, d).value || null })) });
        else if (r.status === 'picked') await db.rpc('pick_pack', { p_pick: r.id, p_boxes: +$('#pkbx', d).value, p_weight: $('#pkwt', d).value === '' ? null : +$('#pkwt', d).value });
        else return; toast(tr('تم الحفظ')); route(); } });
    $('#pkpr', d).onclick = () => printBlock($('#pkp', d), r.no);
    if ($('#pkcx', d)) $('#pkcx', d).onclick = async () => { await db.rpc('pick_status', { p_pick: r.id, p_status: 'cancelled' }); d.close(); route(); };
    if ($('#pkdn', d)) $('#pkdn', d).onclick = async () => { await db.rpc('pick_status', { p_pick: r.id, p_status: 'done' }); d.close(); toast(tr('تم الحفظ')); route(); };
  };
  bindRows(page, ls, r => openList(r).catch(e => toast(e.message)));
  const o = q && q.get('open'); if (o) { const r = rows.find(x => x.id === o); if (r) openList(r).catch(() => {}); }
};

/* ----- 5. request forms built by HR (0190) ----- */
const RF_T = { text: 'نص قصير', textarea: 'نص طويل', number: 'رقم', date: 'تاريخ', select: 'قائمة اختيار', yesno: 'نعم / لا' };
const RF_STEPS = { m: 'المدير المباشر', n: 'مدير المدير المباشر', u: 'شخص محدد', b: 'مسؤول المشتريات', p: 'الموارد البشرية', h: 'مدير الموارد البشرية', f: 'المالية', g: 'المدير العام' };
const rfLabel = (f) => (LANG === 'en' && f.label_en) || uN(f.label);
VIEWS['#/reqforms'] = async page => {
  if (!has('owner', 'admin', 'hr')) { page.innerHTML = `<p class="muted">${esc(tr('غير مصرح'))}</p>`; return; }
  const rows = await db.get('request_forms', { company_id: 'eq.' + S.cid, order: 'created_at.desc' });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('منشئ الطلبات'))}</h1><div class="muted">${esc(tr('صمّم طلبا خاصا بمنشأتك بحقوله ومسار اعتماده، فيظهر للموظفين في «طلباتي» ويمر بالاعتمادات المعتادة.'))}</div></div><button class="btn pri" id="rfn">+ ${esc(tr('نموذج طلب'))}</button></div>
    ${tbl([{ t: 'الطلب', h: r => `<b>${esc(uN(r.name))}</b>${r.description ? `<div class="small muted">${esc(uT(r.description))}</div>` : ''}` }, { t: 'الحقول', h: r => r.fields.map(f => esc(uN(f.label))).join('، ') },
      { t: 'مسار الاعتماد', h: r => r.route.map(s => esc(tr(RF_STEPS[s]))).join(' ← ') }, { t: 'الحالة', h: r => r.active ? `<span class="badge ok">${esc(tr('متاح'))}</span>` : `<span class="badge">${esc(tr('موقوف'))}</span>` }], rows, { empty: 'لا توجد نماذج بعد', onRow: true })}`;
  $('#rfn', page).onclick = () => rfForm(null);
  bindRows(page, rows, r => rfForm(r));
};
function rfForm(r) {
  let fields = r ? JSON.parse(JSON.stringify(r.fields)) : [{ key: 'f1', label: '', type: 'text', required: true }];
  const d = modal(r ? uN(r.name) : tr('نموذج طلب'), `<div class="fg">${field('اسم الطلب', inp('name', r ? r.name : '', 'required maxlength="80"'))}${field('الاسم بالإنجليزية', inp('name_en', r ? r.name_en || '' : '', 'dir="ltr" maxlength="80"'))}
      ${field('وصف للموظف', inp('description', r ? r.description || '' : '', 'maxlength="500"'), 'wide')}
      <div class="wide"><b class="small">${esc(tr('مسار الاعتماد بالترتيب'))}</b><div id="rfrt"></div></div>
      ${r ? field('الحالة', `<select name="active">${opt('true', tr('متاح'), String(r.active))}${opt('false', tr('موقوف'), String(r.active))}</select>`) : ''}
      ${field('مهلة التنفيذ بالساعات بعد الاعتماد', inp('sla', r && r.sla_hours != null ? r.sla_hours : '', 'type="number" min="1" max="2160"'))}
      <div class="wide"><b class="small">${esc(tr('فريق التنفيذ (طلبات الخدمات الإدارية): يصله الطلب بعد اعتماده ويغلقه بما تم'))}</b><div id="rfteam" class="card" style="max-height:150px;overflow:auto;margin:4px 0 0"></div></div></div>
    <h3>${esc(tr('الحقول'))}</h3><div id="rff"></div><button type="button" class="btn sm" id="rfadd">+ ${esc(tr('حقل'))}</button>`,
    { wide: true, onOk: async f => {
      const g = rfGet(), route = g.route; if (!route.length) throw new Error(tr('اختر خطوة اعتماد واحدة على الأقل')); if (route.includes('u') && !g.user) throw new Error(tr('اختر الشخص المحدد'));   // 0303: any order, manager's manager, a named person
      const fl = fields.filter(x => (x.label || '').trim()).map((x, i) => Object.assign({ key: 'f' + (i + 1), label: x.label.trim(), type: x.type, required: !!x.required }, x.label_en ? { label_en: x.label_en } : {}, x.type === 'select' ? { options: String(x.opts || (x.options || []).join('، ')).split(/[،,\n]/).map(s => s.trim()).filter(Boolean) } : {}));
      if (!fl.length) throw new Error(tr('أضف حقلا واحدا على الأقل'));
      const row = { name: f.name.trim(), name_en: f.name_en.trim() || null, description: f.description.trim() || null, fields: fl, route, step_user: route.includes('u') ? g.user : null,
        fulfil_users: $$('[data-rft]:checked', d).map(x => x.dataset.rft), sla_hours: f.sla === '' || f.sla == null ? null : +f.sla };   // 0309
      if (r) await db.upd('request_forms', { id: 'eq.' + r.id }, Object.assign(row, { active: f.active === 'true' })); else await db.ins('request_forms', Object.assign(row, { company_id: S.cid }));
      toast(tr('تم الحفظ')); route_(); } });
  const route_ = () => route();
  let rfGet = () => ({ route: r ? r.route : ['m', 'p'], user: r ? r.step_user : null });
  db.get('members', { company_id: 'eq.' + S.cid, select: 'user_id,employee_id' }).then(async ms => { const em = await employeesMap();
    const people = ms.map(m => ({ id: m.user_id, name: (em[m.employee_id] || {}).full_name || '—' })).sort((a, b) => a.name.localeCompare(b.name, 'ar'));
    if ($('#rfrt', d) && typeof routeEditor === 'function') rfGet = routeEditor($('#rfrt', d), r ? r.route : ['m', 'p'], r ? r.step_user : null, people);
    if ($('#rfteam', d)) $('#rfteam', d).innerHTML = people.map(p => `<label class="row small" style="gap:6px"><input type="checkbox" data-rft="${p.id}" style="width:auto"${r && (r.fulfil_users || []).includes(p.id) ? ' checked' : ''}> <span data-nt>${esc(p.name)}</span></label>`).join(''); }).catch(() => {});
  const draw = () => {
    $('#rff', d).innerHTML = fields.map((x, i) => `<div class="fg card" style="padding:8px;margin:6px 0">${field('اسم الحقل', `<input data-rl="${i}" value="${esc(x.label || '')}" maxlength="80">`)}${field('بالإنجليزية', `<input data-re="${i}" value="${esc(x.label_en || '')}" dir="ltr" maxlength="80">`)}
      ${field('النوع', `<select data-rt="${i}">${Object.entries(RF_T).map(([k, t]) => opt(k, tr(t), x.type)).join('')}</select>`)}
      ${x.type === 'select' ? field('الخيارات (افصل بفاصلة)', `<input data-ro="${i}" value="${esc(x.opts || (x.options || []).join('، '))}">`, 'wide') : ''}
      <label class="row small" style="gap:4px"><input type="checkbox" data-rq="${i}" style="width:auto" ${x.required ? 'checked' : ''}> ${esc(tr('إلزامي'))}</label><button type="button" class="btn sm danger" data-rx="${i}">${esc(tr('حذف'))}</button></div>`).join('');
    $$('[data-rl]', d).forEach(e => e.oninput = () => fields[e.dataset.rl].label = e.value); $$('[data-re]', d).forEach(e => e.oninput = () => fields[e.dataset.re].label_en = e.value);
    $$('[data-ro]', d).forEach(e => e.oninput = () => fields[e.dataset.ro].opts = e.value); $$('[data-rq]', d).forEach(e => e.onchange = () => fields[e.dataset.rq].required = e.checked);
    $$('[data-rt]', d).forEach(e => e.onchange = () => { fields[e.dataset.rt].type = e.value; draw(); }); $$('[data-rx]', d).forEach(e => e.onclick = () => { fields.splice(+e.dataset.rx, 1); draw(); });
  };
  $('#rfadd', d).onclick = () => { if (fields.length >= 20) return; fields.push({ label: '', type: 'text' }); draw(); };
  draw();
}
// «طلباتي»: a button for the company's own forms
async function rfButton(page) {
  const fs = await db.get('request_forms', { company_id: 'eq.' + S.cid, active: 'eq.true', order: 'name' }).catch(() => []); if (!fs.length) return;
  const head = $('.head', page); const b = document.createElement('button'); b.className = 'btn'; b.id = 'rfb'; b.textContent = tr('طلبات أخرى'); head.appendChild(b);
  b.onclick = () => { const d = modal(tr('طلبات أخرى'), `${field('الطلب', `<select id="rfs">${fs.map(f => opt(f.id, (LANG === 'en' && f.name_en) || uN(f.name))).join('')}</select>`)}<div id="rfbody" class="fg"></div>`,
    { onOk: async f => { const fm = fs.find(x => x.id === $('#rfs', d).value), v = {};
      fm.fields.forEach(x => { v[x.key] = x.type === 'yesno' ? (f['v_' + x.key] || '') : (f['v_' + x.key] || '').trim(); });
      await db.rpc('submit_request', { p_company: S.cid, p_kind: 'custom', p_payload: { form: fm.id, v }, p_note: f.note || null }); toast(tr('أُرسل الطلب')); route(); } });
    const draw = () => { const fm = fs.find(x => x.id === $('#rfs', d).value);
      $('#rfbody', d).innerHTML = (fm.description ? `<p class="small muted wide">${esc(uT(fm.description))}</p>` : '') + fm.fields.map(x => field(rfLabel(x) + (x.required ? ' *' : ''),
        x.type === 'textarea' ? `<textarea name="v_${x.key}" rows="3" maxlength="2000" ${x.required ? 'required' : ''}></textarea>`
        : x.type === 'select' ? `<select name="v_${x.key}" ${x.required ? 'required' : ''}><option value="">—</option>${x.options.map(o => opt(o, o)).join('')}</select>`
        : x.type === 'yesno' ? `<select name="v_${x.key}" ${x.required ? 'required' : ''}><option value="">—</option>${opt('yes', tr('نعم'))}${opt('no', tr('لا'))}</select>`
        : inp('v_' + x.key, '', (x.type === 'number' ? 'type="number" step="any"' : x.type === 'date' ? 'type="date"' : 'maxlength="300"') + (x.required ? ' required' : '')), x.type === 'textarea' ? 'wide' : '')).join('') + field('ملاحظة', inp('note', ''), 'wide'); };
    $('#rfs', d).onchange = draw; draw(); };
}
// the answers in the request's details
async function rfAnswers(r) {
  const [fm] = await db.get('request_forms', { id: 'eq.' + (r.payload || {}).form }).catch(() => []); const v = (r.payload || {}).v || {};
  const fl = fm ? fm.fields : Object.keys(v).map(k => ({ key: k, label: k }));
  return `<div class="card" style="margin:10px 0;padding:10px 12px">${fl.filter(x => v[x.key] != null && v[x.key] !== '').map(x => `<div><span class="muted small">${esc(rfLabel(x))}:</span> ${esc(x.type === 'yesno' ? tr(v[x.key] === 'yes' ? 'نعم' : 'لا') : v[x.key])}</div>`).join('') || `<span class="muted small">—</span>`}</div>`;
}

/* ----- 6. dashboard builder (0190) ----- */
const DBM = { sales: ['المبيعات (قبل الضريبة)', 'money'], collections: ['المقبوضات', 'money'], purchases: ['المشتريات', 'money'], payments_out: ['المدفوعات', 'money'], expenses: ['المصروفات', 'money'],
  receivables: ['الذمم المدينة', 'money', 1], payables: ['الذمم الدائنة', 'money', 1], cash: ['النقد والبنوك', 'money', 1], overdue: ['فواتير متأخرة السداد', 'n', 1],
  headcount: ['عدد الموظفين', 'n', 1], new_hires: ['المعيّنون الجدد', 'n'], on_leave_today: ['في إجازة اليوم', 'n', 1], stock_value: ['قيمة المخزون', 'money', 1], low_stock: ['أصناف تحت حد الطلب', 'n', 1],
  open_tickets: ['تذاكر مفتوحة', 'n', 1], sales_by_month: ['المبيعات شهريا', 'rows'], top_customers: ['أكبر العملاء', 'rows'], top_items: ['الأصناف الأكثر مبيعا', 'rows'], headcount_by_dept: ['الموظفون حسب الإدارة', 'rowsn', 1],
  // 0304: profit, payroll, net sales and Saudization (Nitaqat's weighted ratio)
  net_sales: ['صافي المبيعات بعد المرتجعات', 'money'], profit: ['صافي الربح', 'money'], payroll: ['تكلفة الرواتب', 'money'], saudization: ['نسبة نطاقات الموزونة', 'pct', 1] };
// the screen behind each measure (0304: a figure opens what it adds up)
const DBL = (m, f, t) => { const q = 'from=' + f + '&to=' + t;
  return ({ sales: '#/sales?' + q, net_sales: '#/sales?' + q, sales_by_month: '#/sales?' + q, purchases: '#/purchases?' + q, collections: '#/payments', payments_out: '#/payments',
    expenses: '#/reports?r=is&' + q, profit: '#/reports?r=is&' + q, receivables: '#/reports?r=ar', payables: '#/reports?r=ap', cash: '#/reports?r=ledger&code=1120&' + q, overdue: '#/dunning',
    headcount: '#/employees', new_hires: '#/employees', headcount_by_dept: '#/employees', on_leave_today: '#/leavecal', stock_value: '#/items', low_stock: '#/items', top_items: '#/items',
    open_tickets: '#/tickets', top_customers: '#/parties/customer', payroll: '#/payroll', saudization: '#/nitaqat' })[m] || ''; };
const DBP = { month: 'هذا الشهر', quarter: 'هذا الربع', year: 'هذه السنة', last30: 'آخر 30 يوما', last365: 'آخر 12 شهرا' };
function dpRange(p) { const t = new Date(today()); const iso = d => d.toISOString().slice(0, 10);
  if (p === 'quarter') return [iso(new Date(Date.UTC(t.getUTCFullYear(), Math.floor(t.getUTCMonth() / 3) * 3, 1))), today()];
  if (p === 'year') return [RPX.fyBounds(today(), n0((S.company || {}).fy_end_month) || 12)[0], today()];   // 0304: the fiscal year
  if (p === 'last30') return [iso(new Date(t - 29 * 864e5)), today()];
  if (p === 'last365') return [iso(new Date(t - 364 * 864e5)), today()];
  return [today().slice(0, 8) + '01', today()]; }
VIEWS['#/mydash'] = async (page, arg, q) => {
  const boards = await db.get('dash_boards', { company_id: 'eq.' + S.cid, order: 'created_at' }).catch(() => []);
  const me = S.session.user.id, sel = boards.find(b => b.id === (q && q.get('b'))) || boards[0];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('لوحاتي'))}</h1><div class="muted">${esc(tr('اختر المقاييس التي تهمك ورتّبها في لوحة. يظهر لكل شخص ما تسمح به صلاحياته فقط.'))}</div></div>
      <div class="row" style="gap:6px">${boards.length ? `<select id="dbs" aria-label="${esc(tr('اللوحة'))}">${boards.map(b => opt(b.id, uN(b.name) + (b.shared && b.user_id !== me ? ' · ' + tr('مشتركة') : ''), sel && sel.id)).join('')}</select>` : ''}
      ${sel && sel.user_id === me ? `<button type="button" class="btn" id="dbe">${esc(tr('تعديل'))}</button>` : ''}<button type="button" class="btn pri" id="dbn">+ ${esc(tr('لوحة'))}</button></div></div>
    <div id="dbw" class="g3"></div>`;
  if ($('#dbs', page)) $('#dbs', page).onchange = e => location.hash = '#/mydash?b=' + e.target.value;
  $('#dbn', page).onclick = () => dashForm(null); if ($('#dbe', page)) $('#dbe', page).onclick = () => dashForm(sel);
  if (!sel) { $('#dbw', page).innerHTML = `<div class="card"><p class="muted">${esc(tr('لا توجد لوحات بعد. أنشئ لوحتك الأولى.'))}</p></div>`; return; }
  const ws = sel.widgets || [], [brs, deps] = await Promise.all([db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,code,name' }).catch(() => []), db.get('departments', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => [])]);
  const lab = w => [w.b && (brs.find(x => x.id === w.b) || {}).name, w.d && (deps.find(x => x.id === w.d) || {}).name].filter(Boolean).join(' · ');
  $('#dbw', page).innerHTML = ws.map((w, i) => { const [f, t] = dpRange(w.p || 'month'), h = DBL(w.m, f, t);
    return `<${h ? `a href="${esc(h)}"` : 'div'} class="card kpi" data-dw="${i}"><div class="muted small">${esc(tr((DBM[w.m] || [w.m])[0]))}${DBM[w.m] && !DBM[w.m][2] ? ' · ' + esc(tr(DBP[w.p || 'month'])) : ''}${lab(w) ? ' · <span data-nt>' + esc(lab(w)) + '</span>' : ''}${h ? ' <span class="muted">↗</span>' : ''}</div><div class="v">…</div><div class="dwx small"></div></${h ? 'a' : 'div'}>`; }).join('') || `<div class="card"><p class="muted">${esc(tr('اللوحة فارغة'))}</p></div>`;
  const fmt = (k, v) => k === 'money' ? money(v) : k === 'pct' ? r2(n0(v)) + '%' : String(n0(v));
  await Promise.all(ws.map(async (w, i) => { const card = $(`[data-dw="${i}"]`, page), box = $('.v', card), [f, t] = dpRange(w.p || 'month'), args = { p_company: S.cid, p_metric: w.m, p_branch: w.b || null, p_dept: w.d || null };
    try { const r = await db.rpc('dash_metric', Object.assign({ p_from: f, p_to: t }, args)); const k = (DBM[w.m] || [])[1];
      if (r == null) { card.hidden = true; return; }
      if (r.rows) { const mx = Math.max(1, ...r.rows.map(x => n0(x.value))); box.className = 'hbars'; box.style.fontSize = '';
        box.innerHTML = r.rows.length ? r.rows.map(x => `<div class="hb"><span class="small">${esc(uN(x.label))}</span><div class="hbt"><i style="width:${Math.max(2, Math.round(n0(x.value) / mx * 100))}%"></i></div><span class="num small">${k === 'rowsn' ? n0(x.value) : money(x.value)}</span></div>`).join('') : `<p class="muted small">${esc(tr('لا توجد بيانات في هذه الفترة'))}</p>`; return; }
      box.innerHTML = `<span class="num">${fmt(k, r.value)}</span>`;
      // 0304: against the period before or the same period last year, and against the target set for the measure
      const x = $('.dwx', card), parts = [];
      if (w.c && !(DBM[w.m] || [])[2]) { const [pf, pt] = RPX.prevRange(f, t, w.c), pr = await db.rpc('dash_metric', Object.assign({ p_from: pf, p_to: pt }, args)).catch(() => null), ch = pr ? RPX.chg(r.value, pr.value) : null;
        parts.push(`<span class="${ch == null ? 'muted' : ch >= 0 ? 'ok' : 'bad'}">${ch == null ? '—' : (ch >= 0 ? '▲ ' : '▼ ') + Math.abs(ch) + '%'}</span> <span class="muted">${esc(tr(w.c === 'ly' ? 'العام الماضي' : 'السابقة'))}: <span class="num">${pr ? fmt(k, pr.value) : '—'}</span></span>`); }
      if (w.g != null && w.g !== '') { const pc = n0(w.g) ? Math.round(n0(r.value) / n0(w.g) * 100) : null;
        parts.push(`<span class="muted">${esc(tr('الهدف'))}: <span class="num">${fmt(k, w.g)}</span></span>${pc == null ? '' : ` · <span class="${pc >= 100 ? 'ok' : 'warn'}">${pc}%</span>`}`); }
      x.innerHTML = parts.join('<br>');
    } catch (e) { box.textContent = '—'; } }));
};
async function dashForm(b) {
  let ws = b ? JSON.parse(JSON.stringify(b.widgets || [])) : [{ m: 'sales', p: 'month' }];
  const [brs, deps] = await Promise.all([db.get('branches', { company_id: 'eq.' + S.cid, order: 'code', select: 'id,code,name' }).catch(() => []), db.get('departments', { company_id: 'eq.' + S.cid, order: 'name', select: 'id,name' }).catch(() => [])]);
  const HRM = ['headcount', 'new_hires', 'on_leave_today', 'headcount_by_dept', 'payroll', 'saudization'];
  const canShare = has('owner', 'admin', 'hr', 'finance');
  const d = modal(b ? uN(b.name) : tr('لوحة جديدة'), `<div class="fg">${field('اسم اللوحة', inp('name', b ? b.name : '', 'required maxlength="60"'))}${canShare ? `<label class="row small" style="gap:6px"><input type="checkbox" name="shared" style="width:auto" ${b && b.shared ? 'checked' : ''}> ${esc(tr('مشاركتها مع أعضاء المنشأة'))}</label>` : ''}</div>
    <h3>${esc(tr('المقاييس'))}</h3><p class="muted small" style="margin:0 0 6px">${esc(tr('لكل مقياس: الفترة، والمقارنة، والهدف، والفرع، والقسم لمقاييس الموظفين. اضغط الرقم في اللوحة لفتح ما وراءه.'))}</p><div id="dbl"></div><button type="button" class="btn sm" id="dba">+ ${esc(tr('مقياس'))}</button>${b ? ` <button type="button" class="btn sm danger" id="dbd">${esc(tr('حذف اللوحة'))}</button>` : ''}`,
    { onOk: async f => { const row = { name: f.name.trim(), widgets: ws.filter(w => DBM[w.m]), shared: canShare && !!f.shared, updated_at: new Date().toISOString() };
      if (b) await db.upd('dash_boards', { id: 'eq.' + b.id }, row); else { const [n] = await db.ins('dash_boards', Object.assign(row, { company_id: S.cid })); location.hash = '#/mydash?b=' + n.id; return; }
      toast(tr('تم الحفظ')); route(); } });
  const draw = () => { $('#dbl', d).innerHTML = ws.map((w, i) => `<div class="row" style="gap:6px;margin:4px 0"><select data-wm="${i}" aria-label="${esc(tr('المقياس'))}">${Object.entries(DBM).map(([k, [t]]) => opt(k, tr(t), w.m)).join('')}</select>
      ${DBM[w.m] && !DBM[w.m][2] ? `<select data-wp="${i}" aria-label="${esc(tr('الفترة'))}">${Object.entries(DBP).map(([k, t]) => opt(k, tr(t), w.p || 'month')).join('')}</select>
        <select data-wc="${i}" aria-label="${esc(tr('المقارنة'))}">${opt('', tr('بلا مقارنة'), w.c || '')}${opt('prev', tr('مقارنة بالفترة السابقة'), w.c || '')}${opt('ly', tr('مقارنة بالعام الماضي'), w.c || '')}</select>` : ''}
      ${DBM[w.m] && !/^rows/.test(DBM[w.m][1]) ? `<input data-wg="${i}" type="number" step="any" min="0" style="width:110px" placeholder="${esc(tr('الهدف'))}" aria-label="${esc(tr('الهدف'))}" value="${esc(w.g == null ? '' : String(w.g))}">` : ''}
      ${brs.length ? `<select data-wb="${i}" aria-label="${esc(tr('الفرع'))}">${opt('', tr('كل الفروع'), w.b || '')}${brs.map(x => opt(x.id, x.code + ' · ' + uN(x.name), w.b || '')).join('')}</select>` : ''}
      ${deps.length && HRM.includes(w.m) ? `<select data-wd="${i}" aria-label="${esc(tr('القسم'))}">${opt('', tr('كل الأقسام'), w.d || '')}${deps.map(x => opt(x.id, uN(x.name), w.d || '')).join('')}</select>` : ''}
      <button type="button" class="btn sm" data-wu="${i}" aria-label="${esc(tr('أعلى'))}">↑</button><button type="button" class="btn sm danger" data-wx="${i}" aria-label="${esc(tr('حذف'))}">×</button></div>`).join('');
    $$('[data-wm]', d).forEach(e => e.onchange = () => { ws[e.dataset.wm].m = e.value; draw(); }); $$('[data-wp]', d).forEach(e => e.onchange = () => ws[e.dataset.wp].p = e.value);
    $$('[data-wc]', d).forEach(e => e.onchange = () => { ws[e.dataset.wc].c = e.value || undefined; }); $$('[data-wg]', d).forEach(e => e.oninput = () => { ws[e.dataset.wg].g = e.value === '' ? undefined : +e.value; });
    $$('[data-wb]', d).forEach(e => e.onchange = () => { ws[e.dataset.wb].b = e.value || undefined; }); $$('[data-wd]', d).forEach(e => e.onchange = () => { ws[e.dataset.wd].d = e.value || undefined; });
    $$('[data-wu]', d).forEach(e => e.onclick = () => { const i = +e.dataset.wu; if (i) { [ws[i - 1], ws[i]] = [ws[i], ws[i - 1]]; draw(); } }); $$('[data-wx]', d).forEach(e => e.onclick = () => { ws.splice(+e.dataset.wx, 1); draw(); }); };
  $('#dba', d).onclick = () => { if (ws.length < 24) { ws.push({ m: 'collections', p: 'month' }); draw(); } };
  if ($('#dbd', d)) $('#dbd', d).onclick = async () => { await db.del('dash_boards', { id: 'eq.' + b.id }); d.close(); location.hash = '#/mydash'; };
  draw();
}
