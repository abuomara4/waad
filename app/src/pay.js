'use strict';
/* ===== Paying the Waad subscription by card through Moyasar (0230). The owner/admin picks a plan; Moyasar's form (a fixed copy served
   by Waad, mpf/moyasar-1.19.0.*) sends the card straight to Moyasar with the publishable key; Moyasar returns the browser to
   ?waadpay=<request>&id=<payment>; the server function «pay» fetches the payment with the secret key and only then extends the
   subscription. Not in the store apps (their own payment rules). ===== */
const MPF = 'mpf/moyasar-1.19.0';
let MPF_P = null;
const mpfLoad = () => MPF_P || (MPF_P = new Promise((ok, no) => {
  const l = document.createElement('link'); l.rel = 'stylesheet'; l.href = MPF + '.css'; document.head.appendChild(l);
  const s = document.createElement('script'); s.src = MPF + '.js'; s.onload = ok; s.onerror = () => { MPF_P = null; no(new Error(tr('تعذر تحميل نموذج الدفع، تحقق من الاتصال'))); }; document.head.appendChild(s);
}));

// the button on the subscription bar and card: card payment when Waad has switched it on, else the contact page
async function cardPayOpen() {
  if (IN_APP || DEMO) return;
  let x; try { x = await db.rpc('card_plans', { p_company: S.cid }); } catch (e) { toast(e.message); return; }
  // 0340: under a paper contract in force the renewal or a plan change is a new contract, asked for in «دعم وعد» (never by card)
  if (S.renew && S.renew.covered_by) { toast(tr('اشتراك هذه المنشأة ضمن اشتراك المجموعة، ويُجدد من المنشأة الرئيسية')); return; }   // 0350
  if (x.contract) { toast(tr('لمنشأتك عقد اشتراك ورقي ساري: التجديد وتغيير الباقة بعقد جديد، اطلبه من «دعم وعد»')); salesAsk(tr('تجديد عقد الاشتراك أو تغيير الباقة')); return; }
  // 0351: without card payment the request goes to the Waad team from inside, with the plan that fits and its price
  if (!x.on || !x.plans.length) { const p = x.plans.find(y => S.sub && y.id === S.sub.plan_id) || x.plans.find(y => y.fits);
    salesAsk(tr('طلب اشتراك أو تجديد'), p ? `${tr('الباقة')}: ${p.name} · ${tr('الموظفون')}: ${x.employees} · ${tr('شهريا')} ${p.monthly} · ${tr('مرة واحدة للسنة')} ${p.yearly} ${tr('ريال')}` : ''); return; }
  const fits = x.plans.filter(p => p.fits), cur = S.sub && S.sub.plan_id;
  const d = modal(tr('ادفع اشتراكك بالبطاقة'), `${x.test ? `<div class="note warn small">${esc(tr('وضع التجربة: لا يُخصم مبلغ حقيقي.'))}</div>` : ''}
    <p class="muted small" style="margin-top:0">${esc(tr('السعر محسوب على عدد موظفيك النشطين'))}: <b class="num">${x.employees}</b>. ${esc(tr('الأسعار شاملة الضريبة.'))}</p>
    <div class="fg">${field('الباقة', `<select id="cpp">${x.plans.map(p => `<option value="${p.id}" ${p.fits ? '' : 'disabled'} ${p.id === cur || (!cur && fits[0] && p.id === fits[0].id) ? 'selected' : ''}>${esc(uN(p.name))}${p.fits ? '' : ' · ' + esc(tr('أكثر من حدها'))}</option>`).join('')}</select>`)}
      ${field('المدة', `<select id="cpy">${opt('false', tr('شهر'), 'false')}${opt('true', tr('سنة (تدفع 10 أشهر)'), 'false')}</select>`)}</div>
    <p style="font-size:1.1em">${esc(tr('المبلغ'))}: <b class="num" id="cpa"></b></p>
    <div id="cpf"></div><p class="muted small">${esc(tr('بيانات البطاقة تذهب مباشرة إلى ميسّر (بوابة دفع سعودية مرخصة) ولا يحفظها وعد. بعد الدفع تصلك فاتورة وعد الضريبية.'))}</p>`,
    { ok: tr('متابعة للدفع'), wide: true, onOk: () => {} });
  const dd = $('#dlg'), amt = () => { const p = x.plans.find(z => z.id === $('#cpp', dd).value); return p ? (($('#cpy', dd).value === 'true') ? p.yearly : p.monthly) : 0; };
  const show = () => { $('#cpa', dd).textContent = money(amt()); }; show();
  $('#cpp', dd).onchange = show; $('#cpy', dd).onchange = show;
  // «متابعة للدفع»: fix the amount on the server, then draw Moyasar's form in place
  $('#mform', dd).onsubmit = async ev => { ev.preventDefault(); const b = $('#mok', dd);
    try { await busy(b, async () => {
      const r = await db.rpc('card_pay_start', { p_company: S.cid, p_plan: $('#cpp', dd).value, p_yearly: $('#cpy', dd).value === 'true' });
      await mpfLoad();
      $('#cpp', dd).disabled = $('#cpy', dd).disabled = true; b.hidden = true;
      $('#cpf', dd).innerHTML = '<div class="mysr-form"></div>';
      const back = location.origin + location.pathname + '?waadpay=' + r.id;
      LS.set('waad.cardpay', { id: r.id, at: Date.now() });
      window.Moyasar.init({ element: '.mysr-form', amount: r.halalas, currency: 'SAR', description: r.description, publishable_api_key: r.pk, callback_url: back,
        methods: ['creditcard'], supported_networks: ['mada', 'visa', 'mastercard'], metadata: { waad_id: r.id }, language: LANG === 'en' ? 'en' : 'ar',
        on_completed: p => { LS.set('waad.cardpay', { id: r.id, payment: p && p.id, at: Date.now() }); } });
    }); } catch (e) { showErr($('#merr', dd), e); } };
  return d;
}

// back from Moyasar: confirm on the server, then show the new end date
async function cardReturn() {
  const q = new URLSearchParams(location.search), id = q.get('waadpay'), pay = q.get('id') || (LS.get('waad.cardpay') || {}).payment;
  if (!id) return;
  history.replaceState(null, '', location.pathname + (location.hash || '#/home'));
  if (!pay) { toast(tr('لم تكتمل عملية الدفع')); return; }
  modal(tr('تأكيد الدفع'), `<p id="cprs">${esc(tr('جاري التأكد من الدفع مع ميسّر'))}…</p>`, { ok: null });
  const out = $('#cprs');
  for (let i = 0; i < 6; i++) {
    try {
      const r = await fnCall('pay', { id, payment: pay });
      if (r.status === 'paid') { LS.set('waad.cardpay', null); out.innerHTML = `<b class="ok">${esc(tr('تم الدفع وتجدد اشتراكك'))}</b>${r.sub_ends ? ` · ${esc(tr('ينتهي الاشتراك'))} <span class="num">${esc(r.sub_ends)}</span>` : ''}<p class="muted small">${esc(tr('تجد الفاتورة في الإعدادات ← فواتير اشتراك وعد.'))}</p>`;
        const [sub] = await db.get('company_subscriptions', { company_id: 'eq.' + S.cid }).catch(() => []); if (sub) { S.sub = sub; drawSubBar(); } return; }
      if (r.status === 'failed') { out.innerHTML = `<b class="bad">${esc(tr('لم يتم الدفع'))}</b>${r.message ? ' · ' + esc(r.message) : ''}<p class="muted small">${esc(tr('لم يُخصم شيء من اشتراكك. يمكنك المحاولة مرة أخرى.'))}</p>`; return; }
    } catch (e) { if (i === 5) { out.innerHTML = `${esc(tr('تعذر التأكد من الدفع الآن. إذا خُصم المبلغ فسيُثبت تلقائيا، أو تواصل مع إدارة وعد برقم العملية'))}: <span class="num" dir="ltr">${esc(pay)}</span>`; return; } }
    await new Promise(r => setTimeout(r, 2500));
  }
  out.textContent = tr('الدفع قيد المعالجة لدى البنك، سيُثبت تلقائيا عند اكتماله.');
}
