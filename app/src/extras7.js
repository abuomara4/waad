/* ===== four gaps from the 2026-12-05 review (0207) =====
   #/labels    — barcode and price labels: a thermal roll (50×30 or 38×25 mm) or an A4 sheet of 24, from the item's barcode or code
   #/giftcards — gift cards and customer credit: issued for cash / bank / free, used at the point of sale (pos_sale_gift)
   #/safety    — workplace safety: incidents and injuries with their corrective action, and protective equipment handed to employees
   #/audit     — internal audit and the risk register: likelihood × impact, audit engagements and their findings (owner / admin) */

/* ---------- barcodes (pure): EAN-13 when the code is a valid EAN-13, else Code 128 ---------- */
const C128 = ('212222 222122 222221 121223 121322 131222 122213 122312 132212 221213 221312 231212 112232 122132 122231 113222 123122 123221 223211 221132 '
  + '221231 213212 223112 312131 311222 321122 321221 312212 322112 322211 212123 212321 232121 111323 131123 131321 112313 132113 132311 211313 231113 231311 '
  + '112133 112331 132131 113123 113321 133121 313121 211331 231131 213113 213311 213131 311123 311321 331121 312113 312311 332111 314111 221411 431111 111224 '
  + '111422 121124 121421 141122 141221 112214 112412 122114 122411 142112 142211 241211 221114 413111 241112 134111 111242 121142 121241 114212 124112 124211 '
  + '411212 421112 421211 212141 214121 412121 111143 111341 131141 114113 114311 411113 411311 113141 114131 311141 411131 211412 211214 211232 2331112').split(' ');
// Code 128 symbol values for a text: set C for an even run of digits (4+), else set B (printable ASCII); null when it cannot be encoded
function code128Values(s) {
  s = String(s || ''); if (!s || !/^[\x20-\x7e]+$/.test(s)) return null;
  const v = [], allC = /^\d+$/.test(s) && s.length % 2 === 0 && s.length >= 4;
  if (allC) { v.push(105); for (let i = 0; i < s.length; i += 2) v.push(+s.substr(i, 2)); }
  else { v.push(104); for (const ch of s) v.push(ch.charCodeAt(0) - 32); }
  let sum = v[0]; for (let i = 1; i < v.length; i++) sum += v[i] * i;
  v.push(sum % 103); v.push(106); return v;
}
// module widths (bar, space, bar, …) for the whole symbol
function code128Widths(s) { const v = code128Values(s); return v ? v.map(x => C128[x]).join('').split('').map(Number) : null; }
const EAN_L = ['0001101', '0011001', '0010011', '0111101', '0100011', '0110001', '0101111', '0111011', '0110111', '0001011'];
const EAN_G = ['0100111', '0110011', '0011011', '0100001', '0011101', '0111001', '0000101', '0010001', '0001001', '0010111'];
const EAN_R = ['1110010', '1100110', '1101100', '1000010', '1011100', '1001110', '1010000', '1000100', '1001000', '1110100'];
const EAN_P = ['LLLLLL', 'LLGLGG', 'LLGGLG', 'LLGGGL', 'LGLLGG', 'LGGLLG', 'LGGGLL', 'LGLGLG', 'LGLGGL', 'LGGLGL'];
const eanCheck = d12 => { let s = 0; for (let i = 0; i < 12; i++) s += +d12[i] * (i % 2 ? 3 : 1); return (10 - s % 10) % 10; };
const isEan13 = s => /^\d{13}$/.test(String(s || '')) && eanCheck(s) === +s[12];
// EAN-13 as a string of modules: 1 = bar, 0 = space
function ean13Bits(s) {
  if (!isEan13(s)) return null; const p = EAN_P[+s[0]]; let b = '101';
  for (let i = 1; i <= 6; i++) b += (p[i - 1] === 'L' ? EAN_L : EAN_G)[+s[i]];
  b += '01010'; for (let i = 7; i <= 12; i++) b += EAN_R[+s[i]];
  return b + '101';
}
// an SVG of the barcode (quiet zone of 10 modules on each side); empty when the value cannot be encoded
function barcodeSvg(val, { h = 40 } = {}) {
  let bits = ean13Bits(val);
  if (!bits) { const w = code128Widths(val); if (!w) return ''; bits = w.map((n, i) => (i % 2 ? '0' : '1').repeat(n)).join(''); }
  const q = 10, W = bits.length + 2 * q; let x = 0, r = '';
  while (x < bits.length) { if (bits[x] === '1') { let e = x; while (bits[e] === '1') e++; r += `<rect x="${x + q}" y="0" width="${e - x}" height="${h}"/>`; x = e; } else x++; }
  return `<svg class="bcsvg" viewBox="0 0 ${W} ${h}" preserveAspectRatio="none" role="img" aria-label="${esc(val)}" xmlns="http://www.w3.org/2000/svg" fill="#000">${r}</svg>`;
}

/* ---------- barcode and price labels ---------- */
const LABEL_SIZES = { roll50: ['50 × 30 ملم (لفة)', 50, 30], roll38: ['38 × 25 ملم (لفة)', 38, 25], a4: ['ورقة A4 · 24 ملصقا', 66, 35] };
VIEWS['#/labels'] = async page => {
  if (!(can('stock') || can('items') || can('sales'))) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const items = await db.get('items', { company_id: 'eq.' + S.cid, active: 'eq.true', order: 'name', select: 'id,code,name,name_en,barcode,sale_price,vat_rate,unit,category' });
  const cats = [...new Set(items.map(i => i.category).filter(Boolean))].sort();
  const pin = i => r2(n0(i.sale_price) * (1 + n0(i.vat_rate == null ? 15 : i.vat_rate) / 100)), bc = i => i.barcode || i.code;
  const qty = {};
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('ملصقات الباركود والأسعار'))}</h1><div class="muted">${esc(tr('اختر الأصناف وعدد ملصقات كل صنف، ثم اطبعها على لفة ملصقات أو ورقة A4. السعر على الملصق شامل الضريبة.'))}</div></div>
      <button class="btn pri" id="lbp">${esc(tr('طباعة'))}</button></div>
    <div class="card" style="margin-bottom:12px"><div class="fg">
      ${field('حجم الملصق', `<select id="lbs">${Object.entries(LABEL_SIZES).map(([k, v]) => opt(k, tr(v[0]))).join('')}</select>`)}
      <div><label>${esc(tr('يظهر على الملصق'))}</label><div class="row" style="gap:12px;flex-wrap:wrap">
        <label class="small"><input type="checkbox" id="lbn" checked> ${esc(tr('اسم الصنف'))}</label><label class="small"><input type="checkbox" id="lbe"> ${esc(tr('الاسم بالإنجليزية'))}</label>
        <label class="small"><input type="checkbox" id="lbr" checked> ${esc(tr('السعر'))}</label><label class="small"><input type="checkbox" id="lbc" checked> ${esc(tr('اسم المنشأة'))}</label></div></div>
      ${field('بحث', `<input id="lbf" placeholder="${esc(tr('اسم الصنف أو رمزه أو الباركود'))}">`)}
      ${cats.length ? field('التصنيف', `<select id="lbk"><option value="">${esc(tr('الكل'))}</option>${cats.map(c => opt(c, c)).join('')}</select>`) : ''}
      ${field('عدد لكل صنف ظاهر', `<div class="row" style="gap:6px"><input id="lba" type="number" min="0" max="500" value="1" style="max-width:90px"><button type="button" class="btn" id="lbaa">${esc(tr('تطبيق'))}</button></div>`)}
    </div><div class="small muted" id="lbt" role="status"></div></div>
    <div class="card" id="lbl"></div>`;
  const shown = () => { const q = ($('#lbf', page).value || '').trim().toLowerCase(), k = $('#lbk', page) ? $('#lbk', page).value : '';
    return items.filter(i => (!k || i.category === k) && (!q || [i.name, i.name_en, i.code, i.barcode].some(x => String(x || '').toLowerCase().includes(q)))); };
  const total = () => { const n = Object.values(qty).reduce((a, b) => a + b, 0); $('#lbt', page).textContent = n ? tr('عدد الملصقات') + ': ' + n : ''; };
  const draw = () => { const rows = shown().slice(0, 300);
    $('#lbl', page).innerHTML = tbl([{ t: 'الصنف', h: i => esc(i.name) + `<div class="small muted num" dir="ltr">${esc(bc(i))}${isEan13(bc(i)) ? ' · EAN-13' : ''}</div>` },
      { t: 'السعر شامل الضريبة', r: 1, h: i => money(pin(i)) },
      { t: 'العدد', h: i => `<input type="number" min="0" max="500" data-q="${i.id}" value="${qty[i.id] || ''}" placeholder="0" style="max-width:80px" aria-label="${esc(tr('العدد'))}">` }], rows, { empty: 'لا توجد أصناف' });
    $$('[data-q]', page).forEach(x => x.oninput = () => { const v = Math.max(0, Math.min(500, Math.floor(n0(x.value)))); if (v) qty[x.dataset.q] = v; else delete qty[x.dataset.q]; total(); }); };
  $('#lbf', page).oninput = draw; if ($('#lbk', page)) $('#lbk', page).onchange = draw;
  $('#lbaa', page).onclick = () => { const v = Math.max(0, Math.min(500, Math.floor(n0($('#lba', page).value)))); shown().forEach(i => { if (v) qty[i.id] = v; else delete qty[i.id]; }); draw(); total(); };
  draw();
  $('#lbp', page).onclick = () => {
    const list = items.filter(i => qty[i.id]); if (!list.length) return toast(tr('أدخل عدد الملصقات لصنف واحد على الأقل'));
    const [, w, h] = LABEL_SIZES[$('#lbs', page).value], a4 = $('#lbs', page).value === 'a4', o = { n: $('#lbn', page).checked, e: $('#lbe', page).checked, p: $('#lbr', page).checked, c: $('#lbc', page).checked };
    const node = document.createElement('div'); node.className = 'lblsheet' + (a4 ? ' a4' : ''); node.dir = 'rtl';
    const one = i => `<div class="lbl" style="width:${w}mm;height:${h}mm">${o.c ? `<div class="lbc">${esc((S.company || {}).name || '')}</div>` : ''}${o.n ? `<div class="lbn">${esc(i.name)}</div>` : ''}${o.e && i.name_en ? `<div class="lbn" dir="ltr">${esc(i.name_en)}</div>` : ''}
      ${o.p ? `<div class="lbp num">${money(pin(i))}</div>` : ''}<div class="lbb">${barcodeSvg(bc(i))}</div><div class="lbv num" dir="ltr">${esc(bc(i))}</div></div>`;
    node.innerHTML = list.map(i => Array(qty[i.id]).fill(0).map(() => one(i)).join('')).join('');
    printWith(node, a4 ? '@page{size:A4;margin:10mm 6mm}' : `@page{size:${w}mm ${h}mm;margin:0}`);
  };
};

/* ---------- gift cards and customer credit ---------- */
const GC_SRC = { '1110': 'نقدا في الصندوق', '1120': 'تحويل أو شبكة إلى البنك', '5976': 'مجانا (تسويق أو تعويض)' };
function giftCardPrint(g) {
  const c = S.company || {}, node = document.createElement('div'); node.dir = 'rtl'; node.className = 'gcard';
  node.innerHTML = `<div class="gch">${c.logo ? `<img src="${esc(c.logo)}" alt="">` : ''}<b>${esc(c.name || '')}</b></div>
    <div class="gct">${esc(g.kind === 'credit' ? 'رصيد عميل · Store credit' : 'بطاقة هدية · Gift card')}</div>
    <div class="gca num">${money(g.amount)}</div><div class="gcb">${barcodeSvg(g.code, { h: 30 })}</div><div class="gcc num" dir="ltr">${esc(g.code)}</div>
    ${g.expires_on ? `<div class="gce">صالحة حتى · Valid until <span class="num">${esc(g.expires_on)}</span></div>` : ''}`;
  printWith(node, '@page{size:86mm 54mm;margin:0}');
}
VIEWS['#/giftcards'] = async page => {
  if (!can('sales')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const [cards, moves, custs] = await Promise.all([db.get('gift_cards', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }),
    db.get('gift_card_moves', { company_id: 'eq.' + S.cid, select: 'card_id,amount,kind,at,invoice_id', order: 'at.desc' }),
    db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', select: 'id,name', order: 'name' })]);
  const left = {}; moves.forEach(m => left[m.card_id] = r2(n0(left[m.card_id]) + n0(m.amount)));
  const pn = id => (custs.find(c => c.id === id) || {}).name || '', now = today();
  const live = g => g.active && (!g.expires_on || g.expires_on >= now);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('بطاقات الهدايا وأرصدة العملاء'))}</h1><div class="muted">${esc(tr('بطاقة مسبقة الدفع أو رصيد لعميل يُستخدم في نقطة البيع. بيع البطاقة ليس بيعا: لا فاتورة ولا ضريبة عند إصدارها، والضريبة على فاتورة البضاعة عند استخدامها. الرصيد التزام في حساب 2190 حتى يُستخدم.'))}</div></div>
      <button class="btn pri" id="gcn">${esc(tr('+ بطاقة'))}</button></div>
    <div class="grid" style="margin-bottom:14px">${[['بطاقات سارية', cards.filter(live).length], ['الرصيد القائم', money(cards.reduce((a, g) => a + n0(left[g.id]), 0))],
      ['أُصدر', money(cards.reduce((a, g) => a + n0(g.amount), 0))], ['استُخدم', money(-moves.filter(m => m.kind === 'redeem').reduce((a, m) => a + n0(m.amount), 0))]]
      .map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${v}</div></div>`).join('')}</div>
    <div class="card">${tbl([{ t: 'الرمز', h: g => `<span class="num" dir="ltr">${esc(g.code)}</span>` }, { t: 'النوع', h: g => esc(tr(g.kind === 'credit' ? 'رصيد عميل' : 'بطاقة هدية')) },
      { t: 'العميل', h: g => esc(pn(g.party_id)) }, { t: 'المبلغ', r: 1, h: g => money(g.amount) }, { t: 'الرصيد', r: 1, h: g => `<b>${money(left[g.id] || 0)}</b>` },
      { t: 'تنتهي', h: g => fdate(g.expires_on) }, { t: 'الحالة', h: g => !g.active ? `<span class="badge">${esc(tr('موقوفة'))}</span>` : g.expires_on && g.expires_on < now ? `<span class="badge bad">${esc(tr('منتهية'))}</span>` : `<span class="badge ok">${esc(tr('سارية'))}</span>` }],
      cards, { onRow: true, empty: 'لا توجد بطاقات بعد' })}</div>`;
  $('#gcn', page).onclick = () => modal(tr('بطاقة جديدة'), `<div class="fg">
      ${field('النوع', `<select name="kind">${opt('gift', tr('بطاقة هدية'))}${opt('credit', tr('رصيد عميل'))}</select>`)}${field('المبلغ', inp('amount', '', 'type="number" min="1" step="0.01" required'))}
      ${field('طريقة الدفع', `<select name="src">${Object.entries(GC_SRC).map(([k, v]) => opt(k, tr(v))).join('')}</select>`)}
      ${field('العميل (اختياري)', `<select name="party"><option value="">—</option>${custs.map(c => opt(c.id, c.name)).join('')}</select>`)}
      ${field('تنتهي في (اختياري)', `<input name="exp" type="date" min="${now}">`)}${field('ملاحظة', inp('note', '', 'maxlength="300"'), 'wide')}</div>
      <p class="small muted">${esc(tr('يُقيد المبلغ على الصندوق أو البنك أو مصروف البطاقات المجانية، مقابل التزام بطاقات الهدايا.'))}</p>`,
    { ok: 'إصدار', onOk: async f => { const r = await db.rpc('gift_card_issue', { p_company: S.cid, p_kind: f.kind, p_amount: +f.amount, p_source: f.src, p_party: f.party || null, p_expires: f.exp || null, p_note: f.note || null });
      toast(tr('صدرت البطاقة') + ' ' + r.code); route(); setTimeout(() => giftCardPrint({ code: r.code, amount: r.amount, kind: f.kind, expires_on: f.exp || null }), 400); } });
  bindRows(page, cards, g => {
    const mv = moves.filter(m => m.card_id === g.id);
    const d = modal(g.code, `<p class="small">${esc(tr(g.kind === 'credit' ? 'رصيد عميل' : 'بطاقة هدية'))}${g.party_id ? ' · ' + esc(pn(g.party_id)) : ''} · ${esc(tr(GC_SRC[g.source] || ''))}${g.note ? ' · ' + esc(g.note) : ''}</p>
      <p>${esc(tr('الرصيد'))} <b class="num">${money(left[g.id] || 0)}</b> ${esc(tr('من أصل'))} <span class="num">${money(g.amount)}</span></p>
      ${tbl([{ t: 'التاريخ', h: m => fdate(String(m.at).slice(0, 10)) }, { t: 'الحركة', h: m => esc(tr(m.kind === 'issue' ? 'إصدار' : 'استخدام في فاتورة')) }, { t: 'المبلغ', r: 1, h: m => money(m.amount) }], mv)}
      <div class="row" style="gap:6px;margin-top:8px"><button type="button" class="btn" id="gcpr">${esc(tr('طباعة البطاقة'))}</button>
        <button type="button" class="btn" id="gcon">${esc(tr(g.active ? 'إيقاف البطاقة' : 'تفعيل البطاقة'))}</button></div>`, { wide: true });
    $('#gcpr', d).onclick = () => { d.close(); giftCardPrint(g); };
    $('#gcon', d).onclick = () => busy($('#gcon', d), async () => { try { await db.rpc('gift_card_active', { p_card: g.id, p_on: !g.active }); d.close(); route(); } catch (er) { toast(er.message); } });
  });
};

/* ---------- workplace safety ---------- */
const SAFE_KIND = { injury: 'إصابة عمل', near_miss: 'حادث وشيك دون إصابة', illness: 'مرض مهني', damage: 'ضرر في الممتلكات' };
const SAFE_SEV = { first_aid: 'إسعافات أولية', medical: 'علاج طبي', lost_time: 'انقطاع عن العمل', serious: 'إصابة جسيمة' };
VIEWS['#/safety'] = async page => {
  if (!(isHR() || (typeof hrCan === 'function' && hrCan('hr_emp')))) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const [inc, ppe, em, pj9] = await Promise.all([db.get('safety_incidents', { company_id: 'eq.' + S.cid, order: 'occurred_on.desc' }), db.get('ppe_issues', { company_id: 'eq.' + S.cid, order: 'issued_on.desc' }), employeesMap(), db.rpc('proj_pick', { p_company: S.cid }).catch(() => [])]);
  const now = today(), y = now.slice(0, 4), en = id => (em[id] || {}).full_name || '';
  const hurt = inc.filter(i => i.kind === 'injury' || i.kind === 'illness'), lastHurt = hurt[0] && hurt[0].occurred_on;
  const free = lastHurt ? Math.round((new Date(now) - new Date(lastHurt)) / 864e5) : null;
  const needGosi = i => (i.kind === 'injury' || i.kind === 'illness') && i.severity !== 'first_aid' && !i.gosi_reported_on;
  const staff = Object.values(em).filter(e => !e.end_date || e.end_date >= now).sort((a, b) => String(a.emp_no).localeCompare(String(b.emp_no)));
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('السلامة المهنية'))}</h1><div class="muted">${esc(tr('الحوادث وإصابات العمل والإجراء التصحيحي لكل منها، ومعدات الوقاية المسلّمة للموظفين.'))}</div></div>
      <div class="row"><button class="btn" id="sfp">${esc(tr('+ تسليم معدات وقاية'))}</button><button class="btn pri" id="sfn">${esc(tr('+ حادث أو إصابة'))}</button></div></div>
    <div class="grid" style="margin-bottom:14px">${[['أيام دون إصابة', free == null ? '—' : free], ['حوادث هذه السنة', inc.filter(i => i.occurred_on.startsWith(y)).length],
      ['أيام العمل الضائعة هذه السنة', inc.filter(i => i.occurred_on.startsWith(y)).reduce((a, i) => a + n0(i.days_lost), 0)], ['إجراءات مفتوحة', inc.filter(i => i.status === 'open').length]]
      .map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${v}</div></div>`).join('')}</div>
    ${inc.some(needGosi) ? `<div class="note">${esc(tr('إصابات لم يُسجّل تاريخ إبلاغ التأمينات الاجتماعية عنها'))}: <b class="num">${inc.filter(needGosi).length}</b> · ${esc(tr('الإبلاغ يتم من موقع التأمينات الاجتماعية وفي المدد التي يحددها نظامها ولوائحه، ثم سجّل تاريخه هنا.'))}</div>` : ''}
    <div class="card" id="sfinc" style="margin-bottom:14px"><h2>${esc(tr('الحوادث والإصابات'))}</h2>${tbl([{ t: 'التاريخ', h: i => fdate(i.occurred_on) }, { t: 'النوع', h: i => esc(tr(SAFE_KIND[i.kind])) },
      { t: 'الموظف', h: i => esc(en(i.employee_id) || '—') }, { t: 'الشدة', h: i => `<span class="badge ${i.severity === 'serious' || i.severity === 'lost_time' ? 'bad' : ''}">${esc(tr(SAFE_SEV[i.severity]))}</span>` },
      { t: 'أيام ضائعة', r: 1, h: i => n0(i.days_lost) }, { t: 'إبلاغ التأمينات', h: i => i.gosi_reported_on ? fdate(i.gosi_reported_on) : needGosi(i) ? `<span class="badge wait">${esc(tr('لم يُسجّل'))}</span>` : '—' },
      { t: 'الحالة', h: i => i.status === 'closed' ? `<span class="badge ok">${esc(tr('مغلق'))}</span>` : `<span class="badge wait">${esc(tr('مفتوح'))}</span>` + (i.action_due && i.action_due < now ? ` <span class="badge bad">${esc(tr('متأخر'))}</span>` : '') }],
      inc, { onRow: true, empty: 'لا توجد حوادث مسجلة' })}</div>
    <div class="card" id="sfppe"><h2>${esc(tr('معدات الوقاية الشخصية'))}</h2>${tbl([{ t: 'الموظف', h: p => esc(en(p.employee_id)) }, { t: 'المعدة', h: p => esc(p.item) + (p.size ? ` <span class="muted small">${esc(p.size)}</span>` : '') },
      { t: 'العدد', r: 1, h: p => p.qty }, { t: 'سُلّمت', h: p => fdate(p.issued_on) }, { t: 'الاستبدال', h: p => fdate(p.replace_on) + (!p.returned_on && p.replace_on && p.replace_on <= now ? ` <span class="badge wait">${esc(tr('حان'))}</span>` : '') },
      { t: 'أُعيدت', h: p => fdate(p.returned_on) }, { t: '', h: p => `<button type="button" class="btn sm" data-pr="${p.id}">${esc(tr('سند استلام'))}</button>` }], ppe, { empty: 'لا توجد معدات مسلّمة' })}</div>`;
  const incForm = i => dlg(i ? tr(SAFE_KIND[i.kind]) + ' · ' + fdate(i.occurred_on) : tr('حادث أو إصابة'), `<div class="fg">
      ${field('النوع', `<select name="kind">${Object.entries(SAFE_KIND).map(([k, v]) => opt(k, tr(v), i ? i.kind : 'injury')).join('')}</select>`)}
      ${field('الشدة', `<select name="sev">${Object.entries(SAFE_SEV).map(([k, v]) => opt(k, tr(v), i ? i.severity : 'first_aid')).join('')}</select>`)}
      ${field('التاريخ', `<input name="on" type="date" max="${now}" value="${i ? i.occurred_on : now}" required>`)}${field('المكان', inp('place', i ? i.place || '' : '', 'maxlength="200"'))}
      ${field('الموظف المصاب', `<select name="emp"><option value="">${esc(tr('لا أحد'))}</option>${staff.concat(i && i.employee_id && !staff.find(e => e.id === i.employee_id) && em[i.employee_id] ? [em[i.employee_id]] : []).map(e => opt(e.id, e.full_name + ' (' + e.emp_no + ')', i ? i.employee_id : '')).join('')}</select>`)}
      ${field('أيام العمل الضائعة', inp('days', i ? i.days_lost : 0, 'type="number" min="0"'))}${pj9.length ? field('المشروع (موقع العمل)', `<select name="pj"><option value="">—</option>${pj9.map(x => opt(x.id, x.no + ' · ' + x.name, i ? i.project_id || '' : '')).join('')}</select>`) : ''}
      ${field('ماذا حدث', `<textarea name="desc" maxlength="2000" required rows="3">${esc(i ? i.description : '')}</textarea>`, 'wide')}
      ${field('السبب', `<textarea name="cause" maxlength="1000" rows="2">${esc(i ? i.cause || '' : '')}</textarea>`, 'wide')}
      ${field('الإجراء التصحيحي', `<textarea name="act" maxlength="1000" rows="2">${esc(i ? i.action || '' : '')}</textarea>`, 'wide')}
      ${field('مسؤول الإجراء', inp('own', i ? i.action_owner || '' : '', 'maxlength="100"'))}${field('موعد الإجراء', `<input name="due" type="date" value="${i ? i.action_due || '' : ''}">`)}
      ${field('أبلغ الموظف صاحب العمل في', `<input name="told" type="date" max="${now}" value="${i ? i.told_employer_on || '' : ''}">`)}
      ${field('أُبلغت التأمينات الاجتماعية في', `<input name="gosi" type="date" max="${now}" value="${i ? i.gosi_reported_on || '' : ''}">`)}
      ${i && i.employee_id && (i.kind === 'injury' || i.kind === 'illness') ? `<div class="wide"><b class="small">${esc(tr('العلاج والتعويض (م133 إلى م138)'))}</b></div>${field('بداية العلاج أو الانقطاع', `<input name="tf" type="date" max="${now}" value="${i.treat_from || ''}">`)}${field('نهاية العلاج', `<input name="tt" type="date" max="${now}" value="${i.treat_to || ''}">`)}${field('جهة العلاج', inp('tp', i.treat_place || '', 'maxlength="200"'))}${field('نفقات العلاج', inp('tc', i.treat_cost == null ? '' : i.treat_cost, 'type="number" step="0.01" min="0"'))}
        ${field('النتيجة', `<select name="oc"><option value="">—</option>${Object.entries({ treating: 'تحت العلاج', recovered: 'شُفي', partial: 'عجز دائم جزئي', total: 'عجز دائم كلي', death: 'وفاة' }).map(([k, t]) => opt(k, tr(t), i.outcome)).join('')}</select>`)}${field('نسبة العجز % (من التقرير الطبي)', inp('dp', i.disability_pct == null ? '' : i.disability_pct, 'type="number" step="0.1" min="0" max="100"'))}
        ${field('من يتحمل التعويض', `<select name="cb"><option value="">—</option>${opt('gosi', tr('التأمينات الاجتماعية'), i.comp_by)}${opt('employer', tr('المنشأة'), i.comp_by)}</select>`)}${field('تعويض مدفوع', inp('cp', i.comp_paid == null ? '' : i.comp_paid, 'type="number" step="0.01" min="0"'))}${field('تاريخ دفعه', `<input name="co" type="date" max="${now}" value="${i.comp_paid_on || ''}">`)}<div class="wide small" id="injc"></div>` : ''}
      ${i ? field('الحالة', `<select name="st">${opt('open', tr('مفتوح'), i.status)}${opt('closed', tr('مغلق'), i.status)}</select>`) : ''}</div>`,
    async f => { if ((f.desc || '').length < 3) throw new Error(tr('اكتب ماذا حدث'));
      const row = { kind: f.kind, severity: f.sev, occurred_on: f.on, place: blank(f.place), employee_id: f.emp || null, days_lost: Math.max(0, Math.floor(n0(f.days))), description: f.desc,
        cause: blank(f.cause), action: blank(f.act), action_owner: blank(f.own), action_due: blank(f.due), told_employer_on: blank(f.told), gosi_reported_on: blank(f.gosi) };
      if (f.pj !== undefined) row.project_id = blank(f.pj);   // 0309: the project's site
      if (i && f.oc !== undefined) Object.assign(row, { treat_from: blank(f.tf), treat_to: blank(f.tt), treat_place: blank(f.tp), treat_cost: f.tc === '' ? null : +f.tc, outcome: blank(f.oc), disability_pct: f.dp === '' ? null : +f.dp, comp_by: blank(f.cb), comp_paid: f.cp === '' ? null : +f.cp, comp_paid_on: blank(f.co) });
      if (i) { row.status = f.st; row.closed_on = f.st === 'closed' ? (i.closed_on || now) : null; await db.upd('safety_incidents', { id: 'eq.' + i.id }, row); }
      else await db.ins('safety_incidents', Object.assign(row, { company_id: S.cid })); }, { wide: true });
  $('#sfn', page).onclick = () => incForm(null);
  bindRows($('#sfinc', page), inc, i => { incForm(i); const b = $('#dlg #injc'); if (b) db.rpc('injury_calc', { p_id: i.id }).then(x => { b.innerHTML = `<div class="note">${esc(tr('التقدير من البيانات المحفوظة'))}: ${esc(tr('معونة العجز المؤقت'))} <b class="num">${money(x.allowance)}</b> (<span class="num">${x.days_full}</span> ${esc(tr('يوما بأجر كامل'))}${x.days_75 ? ` + <span class="num">${x.days_75}</span> ${esc(tr('يوما بـ75%'))}` : ''}، م137)${n0(x.compensation) ? ` · ${esc(tr('التعويض'))} <b class="num">${money(x.compensation)}</b> (م138)` : ''}${x.over_year ? ` · <span class="bad">${esc(tr('بلغ العلاج سنة: تُعد الإصابة عجزا كليا (م137)'))}</span>` : ''}
      <div class="small muted">${esc(tr('إذا كان المصاب مشتركا في فرع الأخطار المهنية فالتعويض على التأمينات الاجتماعية حسب نظامها، فراجعها قبل الصرف (للتحقق). ولا يلزم صاحب العمل إذا ثبت التعمد أو سوء السلوك المقصود أو رفض العلاج دون سبب (م139).'))}</div></div>`; }).catch(() => {}); });
  $('#sfp', page).onclick = () => dlg(tr('تسليم معدات وقاية'), `<div class="fg">
      ${field('الموظف', `<select name="emp" required><option value="">—</option>${staff.map(e => opt(e.id, e.full_name + ' (' + e.emp_no + ')')).join('')}</select>`)}
      ${field('المعدة', `<input name="item" list="ppel" maxlength="100" required><datalist id="ppel">${['خوذة', 'حذاء سلامة', 'سترة عاكسة', 'نظارة واقية', 'قفازات', 'كمامة', 'سدادات أذن', 'حزام أمان للعمل على ارتفاع'].map(x => `<option value="${esc(tr(x))}">`).join('')}</datalist>`)}
      ${field('العدد', inp('qty', 1, 'type="number" min="1" required'))}${field('المقاس', inp('size', '', 'maxlength="20"'))}
      ${field('تاريخ التسليم', `<input name="on" type="date" value="${now}" required>`)}${field('موعد الاستبدال', '<input name="rep" type="date">')}${field('ملاحظة', inp('note', '', 'maxlength="300"'), 'wide')}</div>`,
    async f => { if (!f.emp) throw new Error(tr('اختر الموظف'));
      await db.ins('ppe_issues', { company_id: S.cid, employee_id: f.emp, item: f.item, qty: Math.max(1, Math.floor(n0(f.qty))), size: blank(f.size), issued_on: f.on, replace_on: blank(f.rep), note: blank(f.note) }); });
  // a receipt the employee signs for the equipment handed over
  $$('[data-pr]', page).forEach(b => b.onclick = () => { const p = ppe.find(x => x.id === b.dataset.pr), e = em[p.employee_id] || {};
    const n = document.createElement('div'); n.innerHTML = `<h2 style="text-align:center">${esc(tr('سند استلام معدات وقاية شخصية'))}</h2>
      <p>${esc(tr('أقر أنا'))} <b>${esc(e.full_name || '')}</b> (${esc(tr('الرقم الوظيفي'))} <span class="num">${esc(e.emp_no || '')}</span>) ${esc(tr('بأنني استلمت معدات الوقاية التالية، وأتعهد باستعمالها أثناء العمل والمحافظة عليها.'))}</p>
      ${tbl([{ t: 'المعدة', k: 'item' }, { t: 'المقاس', h: x => esc(x.size || '') }, { t: 'العدد', r: 1, h: x => x.qty }, { t: 'تاريخ التسليم', h: x => fdate(x.issued_on) }], [p])}
      <div style="display:flex;justify-content:space-between;margin-top:40px"><div>${esc(tr('توقيع الموظف'))}: ____________</div><div>${esc(tr('المسلّم'))}: ____________</div></div>`;
    printBlock(n, tr('سند استلام معدات وقاية')); });
};

/* ---------- internal audit and the risk register ---------- */
const RISK_CAT = { strategic: 'استراتيجي', financial: 'مالي', operational: 'تشغيلي', compliance: 'امتثال ونظامي', it: 'تقنية المعلومات', people: 'الموارد البشرية', safety: 'السلامة', reputation: 'السمعة' };
const RISK_TRT = { reduce: 'تخفيف', accept: 'قبول', transfer: 'نقل (تأمين أو تعاقد)', avoid: 'تجنب' };
const AUD_ST = { planned: 'مخطط', fieldwork: 'قيد التنفيذ', reported: 'صدر التقرير', closed: 'مغلق' };
const FIND_RT = { high: 'عالية', medium: 'متوسطة', low: 'منخفضة' };
// a risk's level from likelihood × impact (1–25)
const riskLevel = s => s >= 15 ? ['حرج', 'bad'] : s >= 10 ? ['عالٍ', 'bad'] : s >= 5 ? ['متوسط', 'wait'] : ['منخفض', 'ok'];
VIEWS['#/audit'] = async page => {
  if (!grcAny()) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const [us, risks, engs, finds] = await Promise.all([memberNames(), db.get('risks', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), db.get('audit_engagements', { company_id: 'eq.' + S.cid, order: 'planned_on.desc.nullslast' }),
    db.get('audit_findings', { company_id: 'eq.' + S.cid, order: 'due.asc.nullslast' })]);   // one round (speed review 2026-12-19)
  GRC_US = us;
  const now = today(), sc = r => r.likelihood * r.impact, open = risks.filter(r => r.status === 'open').sort((a, b) => sc(b) - sc(a));
  const openF = finds.filter(f => f.status !== 'closed'), late = openF.filter(f => f.due && f.due < now);
  // 5×5 heat map: impact across, likelihood down (5 at the top)
  const cell = (l, i) => { const n = open.filter(r => r.likelihood === l && r.impact === i).length, s = l * i, c = s >= 15 ? '#c0392b' : s >= 10 ? '#e67e22' : s >= 5 ? '#d4a017' : '#27ae60';
    return `<td style="background:${c};color:#fff;text-align:center;width:40px;height:32px;opacity:${n ? 1 : .35}" class="num" title="${l} × ${i}">${n || ''}</td>`; };
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('التدقيق الداخلي والمخاطر'))}</h1><div class="muted">${esc(tr('سجل مخاطر المنشأة بالاحتمال والأثر، ومهام التدقيق الداخلي وملاحظاتها حتى تُغلق. لفرق الحوكمة والمخاطر والتدقيق.'))}</div></div>
      <div class="row"><button class="btn" id="aun">${esc(tr('+ مهمة تدقيق'))}</button><button class="btn pri" id="rkn">${esc(tr('+ خطر'))}</button></div></div>
    <div class="grid" style="margin-bottom:14px">${[['مخاطر مفتوحة', open.length], ['مخاطر حرجة وعالية', open.filter(r => sc(r) >= 10).length], ['ملاحظات تدقيق مفتوحة', openF.length], ['ملاحظات متأخرة', late.length]]
      .map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${v}</div></div>`).join('')}</div>
    <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,300px),1fr));gap:14px;align-items:start;margin-bottom:14px">
      <div class="card"><h2>${esc(tr('خريطة المخاطر'))}</h2><table style="border-collapse:separate;border-spacing:3px;margin-inline:auto" dir="ltr"><tbody>
        ${[5, 4, 3, 2, 1].map(l => `<tr><th class="small muted num" style="padding:0 6px">${l}</th>${[1, 2, 3, 4, 5].map(i => cell(l, i)).join('')}</tr>`).join('')}
        <tr><th></th>${[1, 2, 3, 4, 5].map(i => `<th class="small muted num">${i}</th>`).join('')}</tr></tbody></table>
        <div class="small muted" style="margin-top:6px">${esc(tr('عمودي: الاحتمال · أفقي: الأثر'))}</div></div>
      <div class="card" id="rkt"><h2>${esc(tr('سجل المخاطر'))}</h2>${tbl([{ t: 'الخطر', h: r => `<span class="num small muted">${esc(r.no || '')}</span> ${esc(r.title)}<div class="small muted">${esc(tr(RISK_CAT[r.category]))}${r.owner ? ' · ' + esc(r.owner) : ''}</div>` },
        { t: 'الدرجة', r: 1, h: r => { const [t, c] = riskLevel(sc(r)); return `<span class="num">${sc(r)}</span> <span class="badge ${c}">${esc(tr(t))}</span>`; } },
        { t: 'المعالجة', h: r => esc(tr(RISK_TRT[r.treatment])) }, { t: 'المراجعة', h: r => fdate(r.review_on) + (r.status === 'open' && r.review_on && r.review_on < now ? ` <span class="badge wait">${esc(tr('حان'))}</span>` : '') },
        { t: 'الحالة', h: r => r.status === 'closed' ? `<span class="badge">${esc(tr('مغلق'))}</span>` : `<span class="badge ok">${esc(tr('مفتوح'))}</span>` }],
        open.concat(risks.filter(r => r.status !== 'open')), { onRow: true, empty: 'لا توجد مخاطر مسجلة' })}</div></div>
    <div class="card" id="aut" style="margin-bottom:14px"><h2>${esc(tr('مهام التدقيق الداخلي'))}</h2>${tbl([{ t: 'المهمة', h: a => esc(a.title) + (a.area ? `<div class="small muted">${esc(a.area)}</div>` : '') },
      { t: 'المدقق', h: a => esc(a.auditor || '') }, { t: 'الموعد', h: a => fdate(a.planned_on) }, { t: 'الملاحظات المفتوحة', r: 1, h: a => openF.filter(f => f.engagement_id === a.id).length },
      { t: 'الحالة', h: a => `<span class="badge ${a.status === 'closed' ? '' : a.status === 'reported' ? 'ok' : 'wait'}">${esc(tr(AUD_ST[a.status]))}</span>` }], engs, { onRow: true, empty: 'لا توجد مهام تدقيق' })}</div>
    <div class="card" id="auext" style="margin-bottom:14px"></div>
    <div class="card"><h2>${esc(tr('الملاحظات المفتوحة'))}</h2>${tbl([{ t: 'الملاحظة', h: f => esc(f.title) + `<div class="small muted">${esc((engs.find(a => a.id === f.engagement_id) || {}).title || '')}</div>` },
      { t: 'الأهمية', h: f => `<span class="badge ${f.rating === 'high' ? 'bad' : f.rating === 'medium' ? 'wait' : ''}">${esc(tr(FIND_RT[f.rating]))}</span>` }, { t: 'المسؤول', h: f => esc(f.owner || '') },
      { t: 'الموعد', h: f => fdate(f.due) + (f.due && f.due < now ? ` <span class="badge bad">${esc(tr('متأخر'))}</span>` : '') }], openF, { empty: 'لا توجد ملاحظات مفتوحة' })}</div>`;
  const lv = (n, v) => `<select name="${n}" required>${[1, 2, 3, 4, 5].map(x => opt(x, x + ' · ' + tr(['نادر', 'غير مرجح', 'ممكن', 'مرجح', 'شبه مؤكد'][x - 1]), v)).join('')}</select>`;
  const lvI = (n, v) => `<select name="${n}" required>${[1, 2, 3, 4, 5].map(x => opt(x, x + ' · ' + tr(['ضئيل', 'محدود', 'متوسط', 'كبير', 'جسيم'][x - 1]), v)).join('')}</select>`;
  const riskForm = r => { const d = dlg(r ? r.title : tr('خطر جديد'), `<div class="fg">${field('الخطر', inp('title', r ? r.title : '', 'maxlength="200" required'), 'wide')}
      ${field('التصنيف', `<select name="cat">${Object.entries(RISK_CAT).map(([k, v]) => opt(k, tr(v), r ? r.category : 'operational')).join('')}</select>`)}${field('المسؤول', inp('owner', r ? r.owner || '' : '', 'maxlength="100"'))}
      ${field('مالك الخطر (مستخدم يُنبَّه)', `<select name="ou"><option value="">—</option>${GRC_US.map(u => opt(u.user_id, u.name, r ? r.owner_user || '' : '')).join('')}</select>`)}
      ${field('الاحتمال', lv('lik', r ? r.likelihood : 3))}${field('الأثر', lvI('imp', r ? r.impact : 3))}
      ${field('الوصف', `<textarea name="desc" rows="2" maxlength="2000">${esc(r ? r.description || '' : '')}</textarea>`, 'wide')}
      ${field('الضوابط الحالية', `<textarea name="ctl" rows="2" maxlength="2000">${esc(r ? r.controls || '' : '')}</textarea>`, 'wide')}
      ${field('الاحتمال بعد الضوابط', `<select name="rl"><option value="">—</option>${[1, 2, 3, 4, 5].map(x => opt(x, x, r ? r.res_likelihood || '' : '')).join('')}</select>`)}${field('الأثر بعد الضوابط', `<select name="ri"><option value="">—</option>${[1, 2, 3, 4, 5].map(x => opt(x, x, r ? r.res_impact || '' : '')).join('')}</select>`)}
      ${field('فاعلية الضوابط', `<select name="ce"><option value="">—</option>${Object.entries(CEFF).map(([k, v]) => opt(k, tr(v), r ? r.control_eff || '' : '')).join('')}</select>`)}
      ${field('المعالجة', `<select name="trt">${Object.entries(RISK_TRT).map(([k, v]) => opt(k, tr(v), r ? r.treatment : 'reduce')).join('')}</select>`)}${field('موعد الإجراء', `<input name="due" type="date" value="${r ? r.due || '' : ''}">`)}
      ${field('الإجراء المطلوب', `<textarea name="act" rows="2" maxlength="2000">${esc(r ? r.action || '' : '')}</textarea>`, 'wide')}
      ${field('موعد المراجعة القادمة', `<input name="rev" type="date" value="${r ? r.review_on || '' : ''}">`)}
      ${r ? field('الحالة', `<select name="st">${opt('open', tr('مفتوح'), r.status)}${opt('closed', tr('مغلق'), r.status)}</select>`) : ''}</div>`,
    async f => { const row = { title: f.title, category: f.cat, owner: blank(f.owner), likelihood: +f.lik, impact: +f.imp, description: blank(f.desc), controls: blank(f.ctl), treatment: f.trt, due: blank(f.due), action: blank(f.act), review_on: blank(f.rev),
        owner_user: blank(f.ou), res_likelihood: f.rl ? +f.rl : null, res_impact: f.ri ? +f.ri : null, control_eff: blank(f.ce), ...riskRow7(f) };
      if (r) await db.upd('risks', { id: 'eq.' + r.id }, Object.assign(row, { status: f.st })); else await db.ins('risks', Object.assign(row, { company_id: S.cid })); }, { wide: true }); riskExtras(d, r); return d; };   // 0307: causes, links and several actions
  const engForm = a => dlg(a ? a.title : tr('مهمة تدقيق'), `<div class="fg">${field('المهمة', inp('title', a ? a.title : '', 'maxlength="200" required'), 'wide')}
      ${field('المجال', `<input name="area" list="aual" maxlength="100" value="${esc(a ? a.area || '' : '')}"><datalist id="aual">${['المشتريات', 'المخزون', 'الرواتب', 'النقدية والبنوك', 'المبيعات والتحصيل', 'الأصول الثابتة', 'الصلاحيات وتقنية المعلومات'].map(x => `<option value="${esc(tr(x))}">`).join('')}</datalist>`)}
      ${field('المدقق', inp('aud', a ? a.auditor || '' : '', 'maxlength="100"'))}${field('الموعد', `<input name="on" type="date" value="${a ? a.planned_on || '' : ''}">`)}
      ${a ? field('الحالة', `<select name="st">${Object.entries(AUD_ST).filter(([k]) => ['reported', 'closed'].includes(a.status) ? ['reported', 'closed'].includes(k) : ['planned', 'fieldwork'].includes(k)).map(([k, v]) => opt(k, tr(v), a.status)).join('')}</select>`) : ''}
      ${field('النطاق', `<textarea name="scope" rows="2" maxlength="2000">${esc(a ? a.scope || '' : '')}</textarea>`, 'wide')}
      ${a ? field('الخلاصة', `<textarea name="concl" rows="2" maxlength="2000">${esc(a.conclusion || '')}</textarea>`, 'wide') : ''}</div>`,
    async f => { const row = { title: f.title, area: blank(f.area), auditor: blank(f.aud), planned_on: blank(f.on), scope: blank(f.scope) };
      if (a) await db.upd('audit_engagements', { id: 'eq.' + a.id }, Object.assign(row, { status: f.st, conclusion: blank(f.concl) })); else await db.ins('audit_engagements', Object.assign(row, { company_id: S.cid })); }, { wide: true });
  const findForm = (a, x) => dlg(x ? x.title : tr('ملاحظة تدقيق'), `<div class="fg">${field('الملاحظة', inp('title', x ? x.title : '', 'maxlength="200" required'), 'wide')}
      ${field('الأهمية', `<select name="rt">${Object.entries(FIND_RT).map(([k, v]) => opt(k, tr(v), x ? x.rating : 'medium')).join('')}</select>`)}
      ${field('الخطر المرتبط', `<select name="risk"><option value="">—</option>${risks.map(r => opt(r.id, r.title, x ? x.risk_id : '')).join('')}</select>`)}
      ${field('التفاصيل', `<textarea name="det" rows="2" maxlength="2000">${esc(x ? x.detail || '' : '')}</textarea>`, 'wide')}
      ${field('التوصية', `<textarea name="rec" rows="2" maxlength="2000">${esc(x ? x.recommendation || '' : '')}</textarea>`, 'wide')}
      ${field('المسؤول', inp('owner', x ? x.owner || '' : '', 'maxlength="100"'))}${field('المسؤول عن المعالجة (مستخدم يُنبَّه)', `<select name="ou"><option value="">—</option>${GRC_US.map(u => opt(u.user_id, u.name, x ? x.owner_user || '' : '')).join('')}</select>`)}${field('الموعد', `<input name="due" type="date" value="${x ? x.due || '' : ''}">`)}
      ${field('رد الإدارة', `<textarea name="resp" rows="2" maxlength="2000">${esc(x ? x.response || '' : '')}</textarea>`, 'wide')}
      ${x ? field('الحالة', `<select name="st">${Object.entries(FND_ST).map(([k, v]) => opt(k, tr(v), x.status)).join('')}</select>`) : ''}</div>`,
    async f => { const row = { title: f.title, rating: f.rt, risk_id: f.risk || null, detail: blank(f.det), recommendation: blank(f.rec), owner: blank(f.owner), owner_user: blank(f.ou), due: blank(f.due), response: blank(f.resp) };
      if (x) await db.upd('audit_findings', { id: 'eq.' + x.id }, Object.assign(row, { status: f.st, closed_on: f.st === 'closed' ? (x.closed_on || now) : null }));
      else await db.ins('audit_findings', Object.assign(row, { company_id: S.cid, engagement_id: a.id })); }, { wide: true });
  if (typeof auditorAccessCard === 'function') auditorAccessCard($('#auext', page));
  $('#rkn', page).onclick = () => riskForm(null);
  $('#aun', page).onclick = () => engForm(null);
  bindRows($('#rkt', page), open.concat(risks.filter(r => r.status !== 'open')), riskForm);
  bindRows($('#aut', page), engs, a => {
    const fs = finds.filter(f => f.engagement_id === a.id);
    const d = modal(a.title, `<p class="small">${esc(tr(AUD_ST[a.status]))}${a.auditor ? ' · ' + esc(a.auditor) : ''}${a.planned_on ? ' · ' + fdate(a.planned_on) : ''}</p>${a.scope ? `<p class="small muted">${esc(a.scope)}</p>` : ''}
      <div id="auf">${tbl([{ t: 'الملاحظة', h: f => esc(f.title) }, { t: 'الأهمية', h: f => esc(tr(FIND_RT[f.rating])) }, { t: 'المسؤول', h: f => esc(f.owner || '') }, { t: 'الموعد', h: f => fdate(f.due) },
        { t: 'الحالة', h: f => esc(tr(FND_ST[f.status])) }], fs, { onRow: true, empty: 'لا توجد ملاحظات' })}</div>
      <div class="row" style="gap:6px;margin-top:8px"><button type="button" class="btn pri" id="afn">${esc(tr('+ ملاحظة'))}</button><button type="button" class="btn" id="aed">${esc(tr('تعديل المهمة'))}</button><button type="button" class="btn" id="apr">${esc(tr('طباعة التقرير'))}</button><a class="btn" href="#/grc?t=eng&id=${a.id}">${esc(tr('ملف عمل التدقيق'))}</a></div>`, { wide: true });
    bindRows($('#auf', d), fs, f => findForm(a, f));
    $('#afn', d).onclick = () => findForm(a, null);
    $('#aed', d).onclick = () => engForm(a);
    $('#apr', d).onclick = () => { const n = document.createElement('div');
      n.innerHTML = `<h2>${esc(a.title)}</h2><p>${esc(tr('المجال'))}: ${esc(a.area || '—')} · ${esc(tr('المدقق'))}: ${esc(a.auditor || '—')} · ${esc(tr('الموعد'))}: ${fdate(a.planned_on)}</p>${a.scope ? `<p><b>${esc(tr('النطاق'))}:</b> ${esc(a.scope)}</p>` : ''}
        ${fs.map((f, k) => `<div style="border:1px solid #ccc;border-radius:6px;padding:8px;margin:8px 0"><b>${k + 1}. ${esc(f.title)}</b> · ${esc(tr('الأهمية'))}: ${esc(tr(FIND_RT[f.rating]))}
          ${f.detail ? `<p>${esc(f.detail)}</p>` : ''}${f.recommendation ? `<p><b>${esc(tr('التوصية'))}:</b> ${esc(f.recommendation)}</p>` : ''}${f.response ? `<p><b>${esc(tr('رد الإدارة'))}:</b> ${esc(f.response)}</p>` : ''}
          <p class="small">${esc(tr('المسؤول'))}: ${esc(f.owner || '—')} · ${esc(tr('الموعد'))}: ${fdate(f.due)}</p></div>`).join('')}
        ${a.conclusion ? `<p><b>${esc(tr('الخلاصة'))}:</b> ${esc(a.conclusion)}</p>` : ''}`;
      d.close(); printBlock(n, tr('تقرير تدقيق داخلي')); };
  });
};
