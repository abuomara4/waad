'use strict';
/* 0416: the quotation as the customer sees it. The one drawing of it: the admin site shows and saves it, and the mail job
   (notify_new_companies.py) runs this same file to make the PDF, so what is seen is what is sent. No other file is needed here. */
const QUOTE_MODS = {
  hr: ['الموارد البشرية: الموظفون والعقود والحضور والإجازات والرواتب', 'Human resources: employees, contracts, attendance, leave and payroll'],
  finance: ['المالية والمحاسبة: الفواتير والقيود والتقارير المالية', 'Finance and accounting: invoices, entries and financial reports'],
  sales: ['المبيعات: العملاء وعروض الأسعار ونقاط البيع', 'Sales: customers, quotations and points of sale'],
  purch: ['المشتريات: الموردون والطلبات وأوامر الشراء', 'Purchasing: suppliers, requests and purchase orders'],
  stock: ['المخزون: الأصناف والمستودعات والجرد', 'Inventory: items, warehouses and stock counts'],
  proj: ['المشاريع: المهام والتكاليف والمستخلصات', 'Projects: tasks, costs and progress claims'] };
// the ready wording, until the owner saves his own
function quoteText(lang, mods) {
  const en = lang === 'en';
  return { intro: en ? 'Greetings,\nThank you for your interest in Waad. We are pleased to offer {company} a subscription on the terms below.' : 'السلام عليكم ورحمة الله وبركاته،\nنشكر لكم اهتمامكم بنظام وعد، ويسرنا أن نقدم إلى {المنشأة} عرضنا للاشتراك في النظام وفق التفاصيل التالية.',
    items: (mods || []).filter(m => QUOTE_MODS[m]).map(m => QUOTE_MODS[m][en ? 1 : 0]).join('\n'),
    terms: en ? 'The subscription is yearly. It starts once the contract is signed and the payment has arrived.\nPrices are in Saudi riyals.\nThis quotation is valid until the date shown above.' : 'الاشتراك سنوي، ويبدأ بعد توقيع العقد ووصول الدفعة.\nالأسعار بالريال السعودي.\nيسري هذا العرض حتى التاريخ المذكور أعلاه.',
    closing: en ? 'We are glad to answer any question, and look forward to working with you.' : 'يسعدنا الرد على أي استفسار، ونتطلع إلى العمل معكم.' };
}
const QUOTE_CSS = `.qdoc{font:14px/1.85 "Noto Sans Arabic","IBM Plex Sans Arabic","Noto Naskh Arabic",system-ui,Arial,sans-serif;color:#142039;background:#fff;text-align:start}
.qdoc *{box-sizing:border-box}.qdoc p{margin:0 0 10px;color:inherit}.qdoc .qh{display:flex;justify-content:space-between;align-items:center;gap:16px;border-bottom:3px solid #1B6CC9;padding-bottom:12px;margin-bottom:16px}
.qdoc .qh img{height:54px;width:auto}.qdoc .qt{font-size:25px;font-weight:700;line-height:1.4}.qdoc .qm{color:#5a6478;font-size:12.5px}.qdoc .qs{font-size:15.5px;font-weight:700;color:#1B6CC9;margin:16px 0 6px}
.qdoc table{width:100%;border-collapse:collapse;margin:6px 0 4px;font-size:14px}.qdoc td{border:0;border-bottom:1px solid #dfe4ec;padding:7px 4px;background:none;color:inherit;text-align:start}.qdoc td:last-child{text-align:end;font-weight:600}
.qdoc .qz td{font-size:17px;border:0;color:#1B6CC9;font-weight:700}.qdoc ul{margin:0;padding-inline-start:20px}.qdoc li{margin:0 0 3px}
.qdoc .qg{display:flex;justify-content:space-between;align-items:flex-end;gap:24px;margin-top:20px;break-inside:avoid}.qdoc .qg>div{flex:0 1 230px;min-width:0;text-align:center}.qdoc .qg img{max-height:110px;max-width:100%;width:auto;object-fit:contain}
.qdoc .qf{border-top:1px solid #dfe4ec;margin-top:18px;padding-top:8px;text-align:center}`;
function quoteDoc(q) {
  const en = q.lang === 'en', t = (a, e) => en ? e : a, x = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c])), ltr = s => `<bdi dir="ltr">${x(s)}</bdi>`;
  const mn = v => ltr((Math.round(+v * 100) / 100).toLocaleString('en-US', { minimumFractionDigits: +v % 1 ? 2 : 0, maximumFractionDigits: 2 })) + ' ' + t('ريال', 'SAR');
  const b = q.body || {}, se = q.seller || {}, sg = q.sign || {}, rate = +q.rate || 0, tot = +q.total, fill = s => String(s || '').replace(/\{(المنشأة|company)\}/g, q.company_name || ''), img = s => /^data:image\/(png|webp|jpeg);base64,[A-Za-z0-9+/=]+$/.test(s || '') ? s : '';
  const paras = s => fill(s).split('\n').map(l => l.trim()).filter(Boolean).map(l => `<p>${x(l)}</p>`).join(''), list = s => { const l = fill(s).split('\n').map(i => i.replace(/^[-•]\s*/, '').trim()).filter(Boolean); return l.length ? `<ul>${l.map(i => `<li>${x(i)}</li>`).join('')}</ul>` : ''; };
  const d = quoteText(q.lang, []), intro = b.intro == null ? d.intro : b.intro, terms = b.terms == null ? d.terms : b.terms, closing = b.closing == null ? d.closing : b.closing;
  const rows = [[t('الباقة', 'Plan'), x(q.plan_name)], [t('عدد الموظفين', 'Employees'), ltr(q.employees)], [t('طريقة الدفع', 'Payment'), x(q.bill === 'y' ? t('مرة واحدة للسنة', 'Once for the year') : t('12 قسطا شهريا لاشتراك سنوي', '12 monthly instalments of a yearly subscription'))], [t('سعر السنة', 'Price for the year'), mn(q.year)]];
  if (+q.discount > 0) rows.push([t('الخصم', 'Discount'), mn(q.discount)]);
  if (q.bill !== 'y') rows.push([t('القسط الشهري', 'Monthly instalment'), mn(tot / 12)]);
  if (rate > 0) { const net = Math.round(tot / (1 + rate / 100) * 100) / 100; rows.push([t('قبل الضريبة', 'Before VAT'), mn(net)], [t('ضريبة القيمة المضافة', 'VAT') + ' ' + ltr(rate + '%'), mn(tot - net)]); }
  const ids = [se.address ? x(se.address) : '', se.cr ? t('السجل التجاري', 'CR') + ' ' + ltr(se.cr) : '', se.vat ? t('الرقم الضريبي', 'VAT no.') + ' ' + ltr(se.vat) : ''].filter(Boolean).join(' · ');
  const s1 = img(sg.sign_img), s2 = img(sg.stamp_img), li = list(b.items), lt = list(terms);
  return `<div class="qdoc" lang="${en ? 'en' : 'ar'}" dir="${en ? 'ltr' : 'rtl'}" data-nt><style>${QUOTE_CSS}</style>
<div class="qh"><div><div class="qt">${t('عرض سعر', 'Quotation')}</div><div class="qm">${t('رقم', 'No.')} ${ltr(q.no || '—')} · ${t('التاريخ', 'Date')} ${ltr(q.today)} · ${t('ساري حتى', 'Valid until')} ${ltr(q.expires_on)}</div></div>${q.logo ? `<img src="${x(q.logo)}" alt="">` : ''}</div>
<p><b>${t('السادة', 'To')}: ${x(q.company_name)}</b>${q.to_name ? `<br>${t('عناية', 'Attention')}: ${x(q.to_name)}` : ''}</p>${paras(intro)}
${li ? `<div class="qs">${t('ما يشمله العرض', 'What is included')}</div>${li}` : ''}<div class="qs">${t('السعر', 'Price')}</div>
<table><tbody>${rows.map(r => `<tr><td>${r[0]}</td><td>${r[1]}</td></tr>`).join('')}<tr class="qz"><td>${t('الإجمالي للسنة', 'Total for the year')}</td><td>${mn(tot)}</td></tr></tbody></table>
${lt ? `<div class="qs">${t('الشروط', 'Terms')}</div>${lt}` : ''}<div style="height:10px"></div>${paras(closing)}
${s1 || s2 || sg.name ? `<div class="qg"><div>${sg.name ? `<b>${x(sg.name)}</b><br>` : ''}${sg.title ? `<span class="qm">${x(sg.title)}</span><br>` : ''}${s1 ? `<img src="${s1}" alt="">` : ''}</div><div>${s2 ? `<img src="${s2}" alt="">` : ''}</div></div>` : ''}
<div class="qf qm">${x(se.name || t('وعد', 'Waad'))}${ids ? ' · ' + ids : ''}</div></div>`;
}
