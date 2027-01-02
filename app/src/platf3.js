/* ===== 0339: shared platform, partly built items (batch f3) — the letterhead designer (settings «الرسائل والطباعة»), account lock after failed
   sign-ins (settings «الأمان والدخول»), the webhook delivery log, and on the admin site: jobs on time (pg_cron + the GitHub kick),
   the status page's service figures, the paper contract's data-processing annex. Pure rules: platf3pure.js ===== */

/* ---------- the letterhead in the company's order (print_prefs.layout / align); core printHead calls this when a layout is set ---------- */
function printHeadLayout(title, ppIn) {
  const c = S.company || {}, pp = ppIn || printPrefs(), sd = layoutSides(pp.layout), al = pp.align || 'split';
  const col = /^#[0-9a-f]{6}$/i.test(pp.color || '') ? pp.color : '';
  const ids = pp.ids === false ? '' : [c.cr_no && 'السجل التجاري ' + c.cr_no, c.vat_no && 'الرقم الضريبي ' + c.vat_no].filter(Boolean).join(' · ');
  const part = k => k === 'logo' ? (c.logo && pp.logo !== 'none' ? `<img class="ph-logo" src="${esc(c.logo)}" alt="">` : '')
    : k === 'name' ? `<div class="ph-co"${col ? ` style="color:${col}"` : ''}>${esc(uN(c.name) || '')}</div>`
    : k === 'ids' ? (ids ? `<div class="ph-ids">${esc(ids)}</div>` : '')
    : k === 'address' ? (c.address ? `<div class="ph-ids">${esc(uN(c.address))}</div>` : '')
    : k === 'title' ? (title ? `<div class="ph-t">${esc(title)}</div>` : '')
    : k === 'date' ? `<div>تاريخ الطباعة: <span class="num">${esc(today())}</span>${pp.hijri ? ` <span class="num">(${esc(hijriNum(today()))})</span>` : ''}</div>`
    : k === 'label' ? (pp.label ? `<div class="plabel" style="text-align:center;font-weight:700;color:#b91c1c;letter-spacing:1px;margin-bottom:2mm">${esc(uN(pp.label))}</div>` : '') : '';
  const bd = col ? `border-bottom-color:${col};` : '';
  if (al === 'split') {
    const b = sd.brand, li = b.indexOf('logo'), rest = b.filter(k => k !== 'logo').map(part).join('');
    const brand = li === 0 ? `<div class="ph-brand">${part('logo')}<div>${rest}</div></div>` : li === b.length - 1 && li > 0 ? `<div class="ph-brand" style="flex-direction:row-reverse">${part('logo')}<div>${rest}</div></div>`
      : `<div class="ph-brand" style="flex-direction:column;align-items:flex-start;gap:1.5mm">${b.map(part).join('')}</div>`;
    return sd.top.map(part).join('') + `<div class="ph"${bd ? ` style="${bd}"` : ''}>${brand}<div class="ph-meta">${sd.meta.map(part).join('')}</div></div>`;
  }
  return sd.top.map(part).join('') + `<div class="ph" style="${bd}flex-direction:column;gap:1.5mm;align-items:${al === 'center' ? 'center' : 'flex-start'};text-align:${al === 'center' ? 'center' : 'start'}">${sd.all.map(part).join('')}</div>`;
}
const F3_PART = { logo: 'الشعار', name: 'اسم المنشأة', ids: 'السجل التجاري والرقم الضريبي', address: 'العنوان', title: 'عنوان المستند', date: 'تاريخ الطباعة', label: 'التصنيف (مثل: سري)' };
function f3Designer(box) {
  const pp0 = Object.assign({}, (S.company || {}).print_prefs);
  let lay = layoutClean(pp0.layout), al = pp0.align || 'split', drag = null;
  const draw = () => {
    const pv = Object.assign({}, (S.company || {}).print_prefs, { layout: lay, align: al });
    box.innerHTML = `<h3 style="margin:14px 0 6px">${esc(tr('مصمم الترويسة'))}</h3>
      <p class="muted small" style="margin-top:0">${esc(tr('اسحب الأجزاء لترتيبها (أو استخدم الأسهم)، وأخفِ ما لا تريده. يُطبَّق على كل المطبوعات وملفات PDF: الفواتير والخطابات والتقارير.'))}</p>
      <div class="row" style="gap:12px;align-items:flex-start;flex-wrap:wrap"><ol id="f3l" style="list-style:none;padding:0;margin:0;min-width:240px;flex:1">${lay.map((x, i) => `<li draggable="${x.k === 'label' ? 'false' : 'true'}" data-k="${x.k}" class="card" style="padding:6px 10px;margin:0 0 6px;display:flex;gap:8px;align-items:center;cursor:${x.k === 'label' ? 'default' : 'grab'}">
          <span aria-hidden="true" class="muted">${x.k === 'label' ? '📌' : '⋮⋮'}</span><label class="row small" style="gap:6px;flex:1"><input type="checkbox" data-on="${x.k}" style="width:auto" ${x.on ? 'checked' : ''}> ${esc(tr(F3_PART[x.k]))}</label>
          ${x.k === 'label' ? `<span class="small muted">${esc(tr('أعلى الصفحة دائما'))}</span>` : `<button type="button" class="btn sm" data-mv="${x.k}" data-d="-1" aria-label="${esc(tr('أعلى'))}"${i === 0 ? ' disabled' : ''}>▲</button><button type="button" class="btn sm" data-mv="${x.k}" data-d="1" aria-label="${esc(tr('أسفل'))}"${i === lay.length - 1 ? ' disabled' : ''}>▼</button>`}</li>`).join('')}</ol>
        <div style="flex:2;min-width:280px">${field('توزيع الترويسة', `<select id="f3a">${[['split', 'المنشأة في البداية والعنوان والتاريخ في النهاية'], ['start', 'كلها في عمود من البداية'], ['center', 'كلها في الوسط']].map(([k, t]) => opt(k, tr(t), al)).join('')}</select>`)}
          <div class="small muted" style="margin:6px 0 4px">${esc(tr('معاينة'))}</div><div class="pdoc" style="border:1px dashed var(--line,#ccc);padding:10px;background:#fff;color:#111;border-radius:6px">${printHeadLayout(tr('فاتورة ضريبية'), pv)}</div></div></div>
      <div class="row" style="gap:8px;margin-top:8px"><button type="button" class="btn pri sm" id="f3s">${esc(tr('حفظ الترويسة'))}</button><button type="button" class="btn sm" id="f3r">${esc(tr('الترتيب الافتراضي'))}</button></div>`;
    $$('[data-on]', box).forEach(c => c.onchange = () => { lay = lay.map(x => x.k === c.dataset.on ? { k: x.k, on: c.checked } : x); draw(); });
    $$('[data-mv]', box).forEach(b => b.onclick = () => { lay = layoutMove(lay, b.dataset.mv, +b.dataset.d); draw(); });
    $('#f3a', box).onchange = ev => { al = ev.target.value; draw(); };
    $$('#f3l li[draggable=true]', box).forEach(li => {
      li.ondragstart = ev => { drag = li.dataset.k; ev.dataTransfer.effectAllowed = 'move'; try { ev.dataTransfer.setData('text/plain', drag); } catch (_) {} };
      li.ondragover = ev => { ev.preventDefault(); li.style.outline = '2px dashed var(--pri,#1f3b57)'; };
      li.ondragleave = () => { li.style.outline = ''; };
      li.ondrop = ev => { ev.preventDefault(); li.style.outline = ''; if (drag && drag !== li.dataset.k) { lay = layoutMoveTo(lay, drag, li.dataset.k); draw(); } drag = null; };
    });
    const save = async (l, a) => { const cur = Object.assign({}, (S.company || {}).print_prefs);
      const r = await db.rpc('print_prefs_set', { p_company: S.cid, p_prefs: Object.assign(cur, { layout: l, align: a }) }); S.company.print_prefs = r || {}; toast(tr('تم الحفظ')); };
    $('#f3s', box).onclick = ev => busy(ev.target, () => save(lay, al)).catch(e => toast(e.message));
    $('#f3r', box).onclick = ev => busy(ev.target, async () => { await save(null, null); lay = layoutClean(null); al = 'split'; draw(); }).catch(e => toast(e.message));
  };
  draw();
}
{ const base = msgCard;
  msgCard = async function (el) { await base(el); const f = $('#ppf', el); if (!f) return; const d = document.createElement('div'); d.id = 'f3d'; f.insertAdjacentElement('afterend', d); f3Designer(d); }; }

/* ---------- account lock after failed sign-ins (settings «الأمان والدخول») ---------- */
async function f3LockCard(box) {
  const co = S.company || {}, locks = await db.rpc('company_locks', { p_company: S.cid }).catch(() => []);
  box.innerHTML = `<h3 style="margin:14px 0 6px">${esc(tr('قفل الحساب بعد محاولات دخول فاشلة'))}</h3>
    <p class="muted small" style="margin-top:0">${esc(tr('إذا تكررت كلمة مرور خاطئة على حساب، توقف الدخول إليه من الشبكة نفسها حتى تنتهي المدة، أو يفكه المالك أو مدير النظام. وهو يعمل تلقائيا بعد 10 محاولات لمدة 30 دقيقة، ولك تغييره أو إيقافه.'))}</p>
    <ul class="muted small" style="margin:0 0 8px;padding-inline-start:18px">${['يشمل كل الحسابات: المالك والإدارة والموظفين. والقفل يخص هذه المنشأة وحدها.',
      'من هو داخل النظام الآن يكمل عمله، والدخول من شبكة أخرى لا يتأثر. فلا يستطيع غريب يعرف بريد أحدكم أن يمنعه من الدخول.',
      'جهاز البصمة وكشك الحضور لا علاقة لهما بهذا القفل.',
      'الدخول بالتحقق بخطوتين، أو بحساب جوجل، أو من رابط استعادة كلمة المرور، لا يُقفل.',
      'بعد فك القفل يبقى الحساب بلا قفل 24 ساعة.',
      'من يدخل برقمه الوظيفي ليس له رابط استعادة: ينتظر المدة، أو يفك قفله المالك أو مدير النظام.'].map(t => `<li>${esc(tr(t))}</li>`).join('')}</ul>
    <div class="fg">${field('القفل بعد', `<select id="lka">${opt('', tr('متوقف'), co.lock_after == null ? '' : String(co.lock_after))}${[...new Set([3, 5, 7, 10, 15, 20].concat(co.lock_after || []))].sort((a, b) => a - b).map(n => opt(String(n), n + ' ' + tr('محاولات فاشلة'), co.lock_after == null ? '' : String(co.lock_after))).join('')}</select>`)}
      ${field('مدة القفل', `<select id="lkm">${[[15, '15 دقيقة'], [30, '30 دقيقة'], [60, 'ساعة'], [240, '4 ساعات'], [1440, '24 ساعة']].map(([n, t]) => opt(String(n), tr(t), String(co.lock_minutes || 30))).join('')}</select>`)}
      <div class="wide"><button type="button" class="btn pri sm" id="lks">${esc(tr('حفظ'))}</button></div></div>
    ${locks.length ? `<h3 style="margin:10px 0 6px">${esc(tr('المقفلة الآن'))}</h3>` + tbl([{ t: 'الشخص', h: x => esc(uN(x.name) || '') }, { t: 'حتى', h: x => `<span class="num">${esc(atLocal(x.until).replace('T', ' '))}</span>` },
      { t: '', h: x => `<button type="button" class="btn sm" data-ulk="${esc(x.user_id)}">${esc(tr('فك القفل'))}</button>` }], locks, { search: false }) : ''}`;
  $('#lks', box).onclick = async ev => { const a = $('#lka', box).value, m = +$('#lkm', box).value;
    try { await busy(ev.target, () => db.rpc('lock_policy_set', { p_company: S.cid, p_after: a ? +a : null, p_minutes: m })); Object.assign(S.company, { lock_after: a ? +a : null, lock_minutes: m }); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } };
  $$('[data-ulk]', box).forEach(b => b.onclick = async () => { try { await db.rpc('acct_unlock', { p_company: S.cid, p_user: b.dataset.ulk }); toast(tr('فُك القفل')); f3LockCard(box); } catch (e) { toast(e.message); } });
}
{ const base = secCard;
  secCard = function (el) { base(el); if (!has('owner', 'admin')) return; const d = document.createElement('div'); d.id = 'f3lk'; el.appendChild(d); f3LockCard(d).catch(e => { d.innerHTML = `<div class="err">${esc(e.message)}</div>`; }); }; }
{ const base = secNotifs;
  secNotifs = async function (add, safe) { await base(add, safe); if (!S.role) return;
    const ls = await safe(db.rpc('lock_state')); const lm = ls && (ls.companies || {})[S.cid]; if (lm) add(tr('حسابك مقفل مؤقتا') + '. ' + tr('الدقائق المتبقية') + ': ' + lm + '. ' + tr('يفكه المالك أو مدير النظام، أو انتظر انتهاء المدة.'), '#/sessions', { hot: 1 }); }; }

{ const base = secNotifs;   // 0426: a claim waiting for its payment (never inside the store apps: no prices there)
  secNotifs = async function (add, safe) { await base(add, safe); if (!has('owner', 'admin') || IN_APP || DEMO) return;
    const b = (await safe(db.rpc('my_seat_bills', { p_company: S.cid })) || []).filter(x => x.status === 'issued'); if (b.length) add(tr('مطالبة زيادة الموظفين بانتظار السداد') + ': ' + b.map(x => x.no).join('، '), '#/settings', { hot: 1 }); }; }

/* ---------- webhooks: the delivery log of one endpoint, resend, a test message ---------- */
const WH_ST = { ok: ['وصلت', 'ok'], retry: ['ستُعاد المحاولة', 'wait'], failed: ['لم يُرسل', 'bad'], queued: ['بالانتظار', ''] };
async function whLog(ep, after) {
  const draw = async () => {
    const rows = await db.rpc('webhook_log', { p_company: S.cid, p_endpoint: ep.id });
    const ts = v => v ? `<span class="num">${esc(saT(v))}</span>` : '—';
    return `<p class="muted small" style="margin-top:0" dir="ltr">${esc(ep.url)}</p>
      <p class="muted small">${esc(tr('إذا لم يرد رابطك بنجاح يُعاد الإرسال بعد دقيقة ثم 5 دقائق ثم 30 دقيقة ثم ساعتين ثم 6 ثم 12 ثم 24 ساعة (8 محاولات)، ثم يُحفظ في «لم يُرسل» لتعيد إرساله بنفسك.'))}</p>
      ${tbl([{ t: 'الوقت', h: r => ts(r.created_at) }, { t: 'الحدث', h: r => `<span class="num small" dir="ltr">${esc(r.event)}</span>` },
        { t: 'الحالة', h: r => { const [t, c] = WH_ST[r.state] || [r.state, '']; return `<span class="badge ${c}">${esc(tr(t))}</span>`; } },
        { t: 'المحاولات', h: r => `<span class="num">${r.attempts}</span>` }, { t: 'آخر رد', h: r => r.error ? `<span class="small" dir="ltr">${esc(r.error)}</span>` : r.status ? `<span class="num">${r.status}</span>` : '—' },
        { t: 'المحاولة التالية', h: r => ts(r.next_at) },
        { t: '', h: r => r.state === 'failed' || r.state === 'retry' ? `<button type="button" class="btn sm" data-whr="${r.id}">${esc(tr('أعد الإرسال الآن'))}</button>` : '' }], rows, { empty: 'لم تُرسل رسائل بعد', search: false })}
      <button type="button" class="btn sm" id="wht">${esc(tr('أرسل رسالة تجربة'))}</button>`;
  };
  const d = modal(tr('سجل الإرسال'), await draw(), { wide: true, ok: null });
  const bind = () => {
    $$('[data-whr]', d).forEach(b => b.onclick = async () => { try { await db.rpc('webhook_redeliver', { p_company: S.cid, p_id: +b.dataset.whr }); toast(tr('ستُرسل في الدورة القادمة خلال دقائق')); d.close(); whLog(ep, after); } catch (e) { toast(e.message); } });
    const t = $('#wht', d); if (t) t.onclick = async () => { try { await db.rpc('webhook_test', { p_company: S.cid, p_endpoint: ep.id }); toast(tr('ستُرسل رسالة التجربة خلال دقائق')); } catch (e) { toast(e.message); } };
  };
  bind();
  if (after) d.addEventListener('close', () => { if (!$('#dlg[open]')) after(); }, { once: true });
}

/* ---------- approvals: a phone alert's «اعتماد» button opens the document with the approve button ready ---------- */
function f3ApprFocus(q) {
  if (!q || !q.get || q.get('do') !== 'ok') return;
  let n = 0; const t = setInterval(() => { const b = document.querySelector('#dlg[open] #apok');
    if (b) { clearInterval(t); b.scrollIntoView({ block: 'center' }); b.focus(); b.style.outline = '3px solid var(--pri,#1f3b57)'; b.style.outlineOffset = '2px'; } else if (++n > 30) clearInterval(t); }, 150);
}
