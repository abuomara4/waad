'use strict';
/* ===== letter templates, rendered on an A4 sheet (210 × 297 mm). The sheet is always in the language chosen for the
   letter (data-nt keeps the UI translator away), so this file is skipped by i18n/extract.py. ===== */
function hijriOf(d, en) {
  try { return new Intl.DateTimeFormat(en ? 'en-GB-u-ca-islamic-umalqura' : 'ar-SA-u-ca-islamic-umalqura-nu-latn', { day: 'numeric', month: 'long', year: 'numeric' }).format(new Date(String(d).slice(0, 10) + 'T12:00:00')); } catch (e) { return ''; }
}
const gregOf = (d, en) => { const s = String(d || '').slice(0, 10); if (!s) return '—'; return en ? new Date(s + 'T12:00:00').toLocaleDateString('en-GB', { day: 'numeric', month: 'long', year: 'numeric' }) : s.slice(8, 10) + '/' + s.slice(5, 7) + '/' + s.slice(0, 4) + 'م'; };
// service length between two dates, inclusive of both ends
function servicePeriod(a, b) {
  const s = new Date(String(a).slice(0, 10) + 'T12:00:00'), e = new Date(String(b).slice(0, 10) + 'T12:00:00'); e.setDate(e.getDate() + 1);
  let y = e.getFullYear() - s.getFullYear(), m = e.getMonth() - s.getMonth(), d = e.getDate() - s.getDate();
  if (d < 0) { m--; d += new Date(e.getFullYear(), e.getMonth(), 0).getDate(); }
  if (m < 0) { y--; m += 12; }
  return { y, m, d };
}
function periodTxt(p, en) {
  if (en) return [[p.y, 'year'], [p.m, 'month'], [p.d, 'day']].filter(x => x[0]).map(([n, w]) => n + ' ' + w + (n === 1 ? '' : 's')).join(', ') || '0 days';
  const u = (n, one, two, few, many) => n === 1 ? one : n === 2 ? two : n <= 10 ? n + ' ' + few : n + ' ' + many;
  return [p.y && u(p.y, 'سنة', 'سنتان', 'سنوات', 'سنة'), p.m && u(p.m, 'شهر', 'شهران', 'أشهر', 'شهرا'), p.d && u(p.d, 'يوم', 'يومان', 'أيام', 'يوما')].filter(Boolean).join(' و') || '0';
}

function letterHtml(l, { head = true } = {}) {
  const D = l.data || {}, c = D.company || {}, e = D.employee || {}, x = D.en || {}, en = l.lang === 'en', f = e.gender === 'f';
  const w = D.wage && typeof D.wage === 'object' ? D.wage : null, svc = l.kind === 'service';
  const logo = S.company && S.company.id === l.company_id ? S.company.logo : null;   // the company's current logo
  const g = (m, fm) => f ? fm : m, b = s => `<b>${esc(s)}</b>`;
  const comp = en ? (x.company || c.name) : c.name, name = en ? (x.name || e.full_name) : e.full_name, job = en ? (x.job || e.job_title) : e.job_title;
  let nat = e.nationality || ''; if (en && (nat === 'سعودي' || (e.is_saudi && !nat))) nat = 'Saudi'; else if (!en && f && nat === 'سعودي') nat = 'سعودية';
  const sar = v => `<span class="num">${money(v)}</span>`, num = v => `<span class="num">${moneyN(v)}</span>`;   // 0369: the currency once: the sign in the table, the words in the sentence
  const wageRows = w ? [[en ? 'Basic salary' : 'الراتب الأساسي', w.basic], [en ? 'Housing allowance' : 'بدل السكن', w.housing], [en ? 'Transport allowance' : 'بدل النقل', w.transport], [en ? 'Other allowances' : 'بدلات أخرى', w.other]]
    .filter(r => +r[1]).map(r => `<tr><td>${r[0]}</td><td class="amt">${sar(r[1])}</td></tr>`).join('') : '';
  const wageTbl = w ? `<table class="lt-tbl"><thead><tr><th>${en ? 'Item' : 'البند'}</th><th class="amt">${en ? 'Amount' : 'المبلغ'}</th></tr></thead><tbody>${wageRows}</tbody>
    <tfoot><tr><td>${en ? 'Total monthly salary' : 'إجمالي الراتب الشهري'}</td><td class="amt">${sar(w.gross)}</td></tr></tfoot></table>` : '';
  const idLbl = e.is_saudi ? (en ? 'National ID' : 'هوية وطنية') : (en ? 'Iqama' : 'إقامة');
  const M = D.more || {}, emb = l.kind === 'embassy' && M.from, bnk = l.kind === 'bank';
  const title = emb ? (en ? 'Employment Letter for Visa Application' : 'خطاب تعريف للسفارة') : bnk ? (en ? 'Salary Letter to the Bank' : 'خطاب تعريف للبنك') : svc ? (en ? 'Service Certificate' : 'شهادة خدمة') : w ? (en ? 'Salary Certificate' : 'تعريف بالراتب') : (en ? 'Employment Certificate' : 'خطاب تعريف');
  const to = l.addressee ? (en ? 'To: ' + esc(l.addressee) : 'السادة / ' + esc(l.addressee) + ' &nbsp; المحترمين') : (en ? 'To Whom It May Concern' : 'إلى من يهمه الأمر');
  let body;
  if (!en) {
    const who = `${g('السيد', 'السيدة')}/ ${b(name)}${nat ? '، الجنسية: ' + esc(nat) : ''}${e.national_id ? `، ${g('ويحمل', 'وتحمل')} ${idLbl} رقم (<span class="num">${esc(e.national_id)}</span>)` : ''}`;
    const jobTxt = job ? `بوظيفة (${b(job)})` : '';
    body = svc
      ? `<p>تشهد ${b(comp)} بأن ${who}، قد ${g('عمل', 'عملت')} لديها ${jobTxt} خلال الفترة من ${b(gregOf(e.hire_date))} إلى ${b(gregOf(e.end_date))}، ومدة ${g('خدمته', 'خدمتها')} ${b(periodTxt(servicePeriod(e.hire_date, e.end_date)))}، وكان آخر أجر شهري ${g('تقاضاه', 'تقاضته')} (${num(w.gross)}) ريال سعودي، على النحو الآتي:</p>
         ${wageTbl}<p>وقد أُعطيت ${g('له', 'لها')} هذه الشهادة بناء على ${g('طلبه', 'طلبها')} دون مقابل، وفقا للمادة الرابعة والستين من نظام العمل.</p>`
      : `<p>تفيد ${b(comp)} بأن ${who}، ${g('يعمل', 'تعمل')} لديها ${jobTxt} اعتبارا من ${b(gregOf(e.hire_date))}، ${g('ولا يزال', 'ولا تزال')} على رأس العمل حتى تاريخه${w ? `، ${g('ويتقاضى', 'وتتقاضى')} راتبا شهريا إجماليا قدره (${num(w.gross)}) ريال سعودي، على النحو الآتي:` : '.'}</p>
         ${wageTbl}${emb ? `<p>${g('ويرغب المذكور', 'وترغب المذكورة')} في السفر من ${b(gregOf(M.from))} إلى ${b(gregOf(M.until))}${M.purpose ? ` لغرض (${esc(uT(M.purpose))})` : ''}، ومن المتوقع أن ${g('يعود إلى عمله', 'تعود إلى عملها')} بعد ذلك، ونأمل التكرم بالنظر في طلب التأشيرة.</p>` : ''}${bnk ? `<p>${M.iban ? `ورقم الآيبان المسجل لدينا لصرف ${g('راتبه', 'راتبها')} (<span class="num" dir="ltr">${esc(M.iban)}</span>). ` : ''}ولا يعد هذا الخطاب ضمانا من المنشأة لأي تمويل ولا التزاما باستمرار تحويل الراتب.</p>` : ''}<p>وقد أُعطي هذا الخطاب بناء على ${g('طلبه', 'طلبها')} دون أدنى مسؤولية على المنشأة تجاه الغير.</p>`;
    body = `<p>السلام عليكم ورحمة الله وبركاته، وبعد:</p>${body.replace(/ ،/g, '،')}<p class="lt-close">وتفضلوا بقبول فائق الاحترام والتقدير،</p>`;
  } else {
    const t = g('Mr.', 'Ms.'), his = g('his', 'her'), His = g('His', 'Her');
    const who = `${t} ${b(name)}${nat ? ', ' + esc(nat) + ' national' : ''}${e.national_id ? `, holder of ${idLbl} No. <span class="num">${esc(e.national_id)}</span>` : ''}`;
    const jobTxt = job ? ` as ${b(job)}` : '';
    body = svc
      ? `<p>This is to certify that ${who}, was employed by ${b(comp)}${jobTxt} from ${b(gregOf(e.hire_date, 1))} to ${b(gregOf(e.end_date, 1))}, a period of service of ${b(periodTxt(servicePeriod(e.hire_date, e.end_date), 1))}. ${His} last monthly wage was SAR ${num(w.gross)}, as follows:</p>
         ${wageTbl}<p>This certificate is issued upon ${his} request, free of charge, in accordance with Article 64 of the Saudi Labor Law.</p>`
      : `<p>This is to certify that ${who}, has been employed by ${b(comp)}${jobTxt} since ${b(gregOf(e.hire_date, 1))}, and is still in service as of the date of this letter.${w ? ` ${His} total monthly salary is SAR ${num(w.gross)}, as follows:` : ''}</p>
         ${wageTbl}${emb ? `<p>${g('He', 'She')} intends to travel from ${b(gregOf(M.from, 1))} to ${b(gregOf(M.until, 1))}${M.purpose ? ` for ${esc(uT(M.purpose))}` : ''} and is expected to resume ${his} duties afterwards. We would appreciate your consideration of the visa application.</p>` : ''}${bnk ? `<p>${M.iban ? `The IBAN on our records for ${his} salary is <span class="num" dir="ltr">${esc(M.iban)}</span>. ` : ''}This letter is not a guarantee of any financing, nor an undertaking to keep transferring the salary.</p>` : ''}<p>This letter is issued upon ${his} request without any liability on the company towards third parties.</p>`;
    body = `<p>Dear Sir/Madam,</p>${body}<p class="lt-close">Yours faithfully,</p>`;
  }
  const ids = [c.cr_no && (en ? 'C.R. ' : 'س.ت ') + `<span class="num">${esc(c.cr_no)}</span>`, c.vat_no && (en ? 'VAT ' : 'الرقم الضريبي ') + `<span class="num">${esc(c.vat_no)}</span>`].filter(Boolean).join(' &nbsp;·&nbsp; ');
  return dlApply('letter', `<div class="a4${head ? '' : ' nohead'}" lang="${en ? 'en' : 'ar'}" dir="${en ? 'ltr' : 'rtl'}" data-nt>
    <header class="lt-head"><div class="lt-brand">${logo ? `<img class="lt-logo" src="${esc(logo)}" alt="">` : ''}<div><div class="lt-co">${esc(comp)}</div>${ids ? `<div class="lt-ids">${ids}</div>` : ''}</div></div>
      <div class="lt-meta"><div>${en ? 'Ref.' : 'الرقم'}: <span class="num">${esc(l.ref_no)}</span></div><div>${en ? 'Date' : 'التاريخ'}: <bdi class="num">${gregOf(D.date, en).replace(/م$/, '')}</bdi>${en ? '' : 'م'}</div><div>${en ? 'Hijri' : 'الموافق'}: <bdi>${esc(hijriOf(D.date, en).replace(/\s*(هـ|AH)$/, '') + (en ? ' AH' : 'هـ'))}</bdi></div></div></header>
    <main class="lt-main"><h1 class="lt-title">${title}</h1><p class="lt-to">${to}</p>${body}
      <div class="lt-sign"><div><div class="lt-by">${en ? 'Human Resources' : 'إدارة الموارد البشرية'}</div><div class="lt-line">${en ? 'Name' : 'الاسم'}:</div><div class="lt-line">${en ? 'Signature' : 'التوقيع'}:</div></div>${l.verify_token && typeof verifyQr === 'function' ? `<div class="lt-qr" style="max-width:62mm">${verifyQr(l.verify_token, en, 64)}</div>` : ''}<div class="lt-stamp">${en ? 'Company stamp' : 'ختم المنشأة'}</div></div>
      ${l.revoked_at ? `<div style="color:#b91c1c;font-weight:700;border:2px solid #b91c1c;padding:2mm;text-align:center;margin:3mm 0">${en ? 'Withdrawn by the company' : 'سحبته المنشأة'}</div>` : ''}</main>
    <footer class="lt-foot">${c.address ? esc(uN(c.address)) + ' &nbsp;·&nbsp; ' : ''}${en ? 'Reference' : 'رقم مرجعي'} <span class="num">${esc(l.ref_no)}</span> · ${en ? 'not valid without signature and stamp' : 'لا يعتد به دون توقيع وختم المنشأة'}</footer></div>`, { en, head });
}

/* print exactly one A4 page with zero page margins (the sheet carries its own) */
function printSheet(sheet) { const cp = sheet.cloneNode(true); cp.style.zoom = ''; printWith(cp, '@page{size:A4 portrait;margin:' + (cp.classList.contains('dl') ? '12mm' : '0') + '}'); }

/* 0358: the company's layout of the body (companies.doc_layouts, designer #/doclayout, geometry in priv58pure.js). The standard sheet is made
   first and its own parts are moved into place, so the words and figures come from one template only; if a required part is not found, or
   anything fails, the standard sheet is printed as it is */
function dlApply(kind, html, { lay, en, head = true } = {}) {
  const raw = lay || ((S.company || {}).doc_layouts || {})[kind]; if (!raw || (!lay && !raw.on)) return html;
  try {
    const l = dlClean(kind, raw), inv = kind === 'invoice'; if (dlIssues(kind, l).length) return html;
    const w = document.createElement('div'); w.innerHTML = html; const root = w.querySelector(inv ? '.iv' : '.a4'); if (!root) return html;
    const box = {}, q = x => root.querySelector(x), take = (k, el) => { if (!el) return; const d = document.createElement('div'); d.appendChild(el); box[k] = d; };
    const two = (a, b) => { const p = [a, b].map(x => String(x || '').trim()).filter(Boolean); return inv ? p.map((x, i) => `<div${i || (!a && b) ? ' class="iv-en" dir="ltr"' : ''}>${esc(x)}</div>`).join('') : esc((en ? p[p.length - 1] : p[0]) || ''); };
    let top = [], mid = [], end = [];
    if (inv) {
      take('logo', q('.ph-logo')); take('seller', q('.ph-brand > div')); take('title', q('.iv-title'));
      const meta = q('.iv-meta'), side = { info: '', buyer: '' };
      if (meta) { meta.querySelectorAll('tr').forEach(r => { const c = Array.from(r.children); if (c.length === 1) { c[0].setAttribute('colspan', '2'); side.info += `<tr>${c[0].outerHTML}</tr>`; return; }
        for (let i = 0; i + 1 < c.length; i += 2) { c[i + 1].removeAttribute('colspan'); side[c[i].hasAttribute('data-b') ? 'buyer' : 'info'] += `<tr>${c[i].outerHTML}${c[i + 1].outerHTML}</tr>`; } });
        ['info', 'buyer'].forEach(k => { if (side[k]) { box[k] = document.createElement('div'); box[k].innerHTML = `<table class="iv-meta"><tbody>${side[k]}</tbody></table>`; } }); meta.remove(); }
      const items = q('.iv-lines'); if (!items) return html; const mark = document.createComment(''); items.before(mark); take('items', items);
      if (!l.cols.total) { const hs = Array.from(items.querySelectorAll('thead th')), i = hs.findIndex(h => /شامل الضريبة|Total incl/.test(h.textContent)); if (i > 0 && i === hs.length - 1) items.querySelectorAll('tr').forEach(r => { if (r.children.length === hs.length) r.children[i].remove(); }); }
      if (l.cols.code) items.querySelectorAll('tbody tr[data-code]').forEach(r => { const c = r.getAttribute('data-code'), f = r.firstElementChild; if (c && f && !f.textContent.includes(c)) f.insertAdjacentHTML('afterbegin', `<div class="small num" dir="ltr">${esc(c)}</div>`); });
      take('totals', q('.iv-tot')); take('qr', q('.iv-qr')); take('note', q('[data-dl=note]')); take('bank', q('[data-dl=bank]'));
      const lab = (a, b) => { const d = document.createElement('div'); d.className = 'dl-sg'; d.innerHTML = two(a, b); return d; }; box.sign = lab('التوقيع', 'Signature'); box.stamp = lab('الختم', 'Stamp');
      ['.iv-head', '.iv-bot'].forEach(x => { const e = q(x); if (e) e.remove(); });
      let after = false; Array.from(root.childNodes).forEach(x => { if (x === mark) { after = true; return; } if (x.nodeType !== 1) return; if (x.tagName === 'STYLE' || x.classList.contains('iv-draft')) top.push(x); else (after ? end : mid).push(x); });
      if (!box.seller || !box.title || !box.info || !box.buyer || !box.totals) return html;
    } else {
      take('logo', q('.lt-logo')); take('company', q('.lt-brand > div')); take('meta', q('.lt-meta')); take('title', q('.lt-title')); take('to', q('.lt-to')); take('qr', q('.lt-qr')); take('stamp', q('.lt-stamp'));
      const sg = q('.lt-sign'), main = q('.lt-main'); if (!sg || !main) return html; const b = document.createElement('div'); let past = false;
      Array.from(main.childNodes).forEach(x => { if (x === sg) { past = true; return; } if (past) { if (x.nodeType === 1) top.push(x); } else b.appendChild(x); }); box.body = b;
      take('sign', sg.firstElementChild); take('foot', q('.lt-foot')); if (!box.meta || !box.title || !box.to || !b.textContent.trim()) return html;
      if (!head) ['logo', 'company', 'foot'].forEach(k => { if (box[k]) box[k].style.visibility = 'hidden'; });
    }
    ['t1', 't2', 't3'].forEach(k => { const x = l.blocks.find(y => y.k === k), t = x && two(x.ar, x.en); if (t) { box[k] = document.createElement('div'); box[k].className = 'dl-tx'; box[k].innerHTML = t; } });
    const z = dlZones(l, k => !!box[k]), out = root.cloneNode(false); out.classList.add('dl'); out.classList.remove('nohead'); out.style.fontSize = l.size === 10 ? '' : (inv ? l.size : l.size + 2) + 'pt';
    const zone = (parts, from) => { const g = dlGrid(parts); if (!g) return null; const d = document.createElement('div'); d.className = 'dl-z';
      d.style.cssText = `display:grid;margin-top:${Math.max(0, g.top - from)}mm;grid-template-columns:${g.cols.map(c => `minmax(0,${c}fr)`).join(' ')};grid-template-rows:${g.rows.map(r => `minmax(${r}mm,auto)`).join(' ')}`;
      parts.forEach(p => { const c = box[p.k]; c.classList.add('dl-b', 'dl-' + p.k); c.style.gridArea = g.at[p.k].join('/'); if (p.k === 'qr') c.style.setProperty('--qr', Math.min(p.w, p.h - 9) + 'mm'); d.appendChild(c); }); return d; };
    top.forEach(x => out.appendChild(x)); const hz = zone(z.head, 0); if (hz) out.appendChild(hz); mid.forEach(x => out.appendChild(x));
    if (z.table) { const t = box.items, hb = z.head.length ? Math.max(...z.head.map(b => b.y + b.h)) : 0; t.className = 'dl-items'; t.style.cssText = `margin-top:${Math.max(0, z.table.y - hb)}mm;margin-inline-start:${(z.table.x / DL_W * 100).toFixed(3)}%;width:${(z.table.w / DL_W * 100).toFixed(3)}%`; out.appendChild(t);
      const fz = zone(z.foot, z.table.y + z.table.h); if (fz) { fz.classList.add('dl-foot'); out.appendChild(fz); } }
    end.forEach(x => out.appendChild(x)); return out.outerHTML;
  } catch (e) { return html; }
}

/* company logo: resize in the browser (≤ 800×300) and keep it as a small raster data URL */
async function imgToLogo(file) {
  const url = URL.createObjectURL(file);
  try {
    const im = new Image();
    await new Promise((ok, no) => { im.onload = ok; im.onerror = () => no(new Error('تعذّر قراءة الصورة')); im.src = url; });
    let w = im.naturalWidth || 600, h = im.naturalHeight || 240; const k = Math.min(1, 800 / w, 300 / h); w = Math.max(1, Math.round(w * k)); h = Math.max(1, Math.round(h * k));
    const cv = document.createElement('canvas'); cv.width = w; cv.height = h; const g = cv.getContext('2d'); g.drawImage(im, 0, 0, w, h);
    let d = cv.toDataURL('image/png');
    if (d.length > 190000) { const x = cv.toDataURL('image/webp', 0.9); if (x.startsWith('data:image/webp')) d = x; }
    if (d.length > 190000) { g.globalCompositeOperation = 'destination-over'; g.fillStyle = '#fff'; g.fillRect(0, 0, w, h); d = cv.toDataURL('image/jpeg', 0.85); }
    if (d.length > 190000) throw new Error('الصورة كبيرة جدا');
    return d;
  } finally { URL.revokeObjectURL(url); }
}

/* bilingual tax invoice / purchase bill printout: Arabic and English side by side whatever the interface language
   (a tax invoice must be in Arabic; the English is alongside) */
function invoiceSheet({ key, doc, lines, party, im, am, paid, cn, ref, held }) {
  const c = S.company || {}, sale = key === 'sales', b2b = !!(party && party.vat_no) || (sale && F74.std(lines)), src = doc;   // 0374: an export is a tax invoice, never a simplified one
 
  const ct = sale && typeof cpContact === 'function' ? cpContact() : {}, wn = sale && !cn && typeof cpWarrantyNote === 'function' ? cpWarrantyNote(party, doc.date) : '';   // 0360: the seller's contact and what was paid
  if (cn) { doc = Object.assign({}, cn, { due_date: null, status: 'posted' }); paid = 0; }
  const enOf = nameEn;
  const two = (ar, en) => `<div>${esc(ar)}</div>${en && en !== ar ? `<div class="iv-en" dir="ltr">${esc(en)}</div>` : ''}`;
  const L = (ar, en) => `<div>${ar}</div><div class="iv-en" dir="ltr">${en}</div>`;
  const dn = !cn && doc.doc_type === 'debit';
  const title = dn ? (b2b ? ['إشعار مدين للفاتورة الضريبية', 'Tax Invoice Debit Note'] : ['إشعار مدين للفاتورة الضريبية المبسطة', 'Simplified Tax Invoice Debit Note']) : cn ? (b2b ? ['إشعار دائن للفاتورة الضريبية', 'Tax Invoice Credit Note'] : ['إشعار دائن للفاتورة الضريبية المبسطة', 'Simplified Tax Invoice Credit Note'])
    : sale ? (!vatReg() ? ['فاتورة', 'Invoice'] : b2b ? ['فاتورة ضريبية', 'Tax Invoice'] : ['فاتورة ضريبية مبسطة', 'Simplified Tax Invoice']) : ['فاتورة مشتريات', 'Purchase Bill'];
  const qr = sale && !held ? zatcaQr(doc, 118) : '';   // 0306: a draft carries no QR code
  const nm = l => { if (l.item_id) { const it = im[l.item_id] || {}; return [it.name || '', it.name_en || enOf(it.name || '')]; } const a = am[l.account_code] || ''; return [l.account_code + ' · ' + a, l.account_code + ' · ' + enOf(a)]; };
  const vat = l => l.vat != null ? n0(l.vat) : Math.round(n0(l.amount) * n0(l.vat_rate)) / 100;   // the posted line VAT (0268: VAT is rounded per document)
  const row = (ar, en, v) => `<tr><td>${L(esc(ar), esc(en))}</td><td class="num r">${v}</td></tr>`;
  const html = `<div class="iv${held ? ' iv-held' : ''}" dir="rtl" data-nt>${held ? `<div class="iv-draft">${L('مسودة غير معتمدة من زاتكا، لا تُسلَّم للعميل', 'DRAFT, not cleared by ZATCA. Not for the customer')}</div>` : ''}
    <div class="iv-head"><div class="ph-brand">${c.logo ? `<img class="ph-logo" src="${esc(c.logo)}" alt="">` : ''}<div><div class="ph-co">${esc(uN(c.name) || '')}</div>${c.name_en ? `<div class="iv-en" dir="ltr"><b>${esc(c.name_en)}</b></div>` : ''}
      <div class="ph-ids">${c.vat_no ? 'الرقم الضريبي <bdi dir="ltr">VAT No.</bdi> <span class="num">' + esc(c.vat_no) + '</span>' : ''}${c.cr_no ? ' · س.ت <bdi dir="ltr">C.R.</bdi> <span class="num">' + esc(c.cr_no) + '</span>' : ''}</div>${addrLine(c) || c.address ? `<div class="ph-ids">${esc(addrLine(c) || uN(c.address))}</div>` : ''}${ct.phone || ct.email ? `<div class="ph-ids">${ct.phone ? 'هاتف <bdi dir="ltr">Tel.</bdi> <bdi dir="ltr" class="num">' + esc(ct.phone) + '</bdi>' : ''}${ct.phone && ct.email ? ' · ' : ''}${ct.email ? '<bdi dir="ltr">' + esc(ct.email) + '</bdi>' : ''}</div>` : ''}</div></div>
      <div class="iv-title">${L(title[0], title[1])}</div></div>
    <table class="iv-meta"><tbody>
      <tr><td>${cn ? L('رقم الإشعار', 'Credit note No.') : dn ? L('رقم الإشعار', 'Debit note No.') : L('رقم الفاتورة', 'Invoice No.')}</td><td class="num">${esc(doc.no)}</td><td>${L('تاريخ الإصدار', 'Issue date')}</td><td class="num">${esc(fdate(doc.date))}${sale && doc.created_at ? ' <span class="small">' + esc(new Date(doc.created_at).toTimeString().slice(0, 5)) + '</span>' : ''}</td></tr>
      <tr><td data-b>${L(sale ? 'العميل' : 'المورد', sale ? 'Customer' : 'Supplier')}</td><td>${two(party ? party.name : '', party ? (party.name_en || enOf(party.name)) : '')}</td>${cn ? `<td>${L('الفاتورة الأصلية', 'Original invoice')}</td><td class="num">${esc(src.no)} · ${esc(fdate(src.date))}</td>` : `<td>${L('تاريخ الاستحقاق', 'Due date')}</td><td class="num">${esc(fdate(doc.due_date))}</td>`}</tr>
      ${cn ? `<tr><td>${L('سبب الإصدار', 'Reason')}</td><td colspan="3">${esc(uN(cn.reason))}</td></tr>` : ''}
      ${dn ? `<tr><td>${L('الفاتورة الأصلية', 'Original invoice')}</td><td class="num">${esc(ref ? ref.no : '')}</td><td>${L('سبب الإصدار', 'Reason')}</td><td>${esc(uN(doc.reason) || '')}</td></tr>` : ''}
      ${party && party.vat_no ? `<tr><td data-b>${L(sale ? 'الرقم الضريبي للعميل' : 'الرقم الضريبي للمورد', sale ? "Buyer's VAT No." : "Supplier's VAT No.")}</td><td class="num">${esc(party.vat_no)}</td><td data-b>${L('السجل التجاري', 'C.R. No.')}</td><td class="num">${esc(party.cr_no || '—')}</td></tr>` : ''}
      ${party && addrLine(party) ? `<tr><td data-b>${L(sale ? 'عنوان العميل' : 'عنوان المورد', sale ? "Buyer's address" : "Supplier's address")}</td><td colspan="3">${esc(addrLine(party))}${party.country && party.country !== 'SA' ? ' · <span class="num">' + esc(party.country) + '</span>' : ''}</td></tr>` : ''}
      ${doc.supplier_ref ? `<tr><td>${L('رقم فاتورة المورد', "Supplier's ref.")}</td><td class="num" colspan="3">${esc(doc.supplier_ref)}</td></tr>` : ''}
      ${doc.status === 'void' ? `<tr><td colspan="4"><b>${L('ملغاة', 'VOID')}</b></td></tr>` : ''}</tbody></table>
    <table class="iv-lines"><thead><tr><th>${L('البند', 'Item')}</th><th class="r">${L('الكمية', 'Qty')}</th><th class="r">${L('سعر الوحدة', 'Unit price')}</th><th class="r">${L('المبلغ قبل الضريبة', 'Taxable amount')}</th><th class="r">${L('نسبة الضريبة', 'VAT rate')}</th><th class="r">${L('مبلغ الضريبة', 'VAT amount')}</th><th class="r">${L('الإجمالي شامل الضريبة', 'Total incl. VAT')}</th></tr></thead>
      <tbody>${lines.map(l => { const [a, e] = nm(l); const w = f74Why(l); return `<tr data-code="${esc((im[l.item_id] || {}).code || '')}"><td>${two(a, e)}${w ? `<div class="iv-en">ضريبة 0%: ${esc(w[1])} <bdi dir="ltr">${esc(w[2])}</bdi></div>` : ''}</td><td class="num r">${+l.qty}</td><td class="num r">${unitPx(l, src, sale)}</td><td class="num r">${money(l.amount)}</td><td class="num r">${n0(l.vat_rate)}%</td><td class="num r">${money(vat(l))}</td><td class="num r">${money(n0(l.amount) + vat(l))}</td></tr>`; }).join('')}</tbody></table>
    <div class="iv-bot">${qr ? `<div class="iv-qr">${qr}<div class="small">${L('رمز الفاتورة الإلكترونية', 'E-invoice QR')}</div></div>` : ''}<table class="iv-tot"><tbody>${row('الإجمالي قبل الضريبة', 'Total excl. VAT', money(doc.subtotal))}${row('ضريبة القيمة المضافة', 'VAT', money(doc.vat))}
      <tr class="iv-grand"><td>${cn ? L('إجمالي الإشعار', 'Credit total') : L('الإجمالي المستحق', 'Total due')}</td><td class="num r">${money(doc.total)}</td></tr>
      ${doc.currency && !cn ? row('الإجمالي بالعملة', 'Total in currency', moneyN(doc.fx_total) + ' ' + esc(doc.currency)) + row('سعر الصرف', 'Exchange rate', String(+doc.fx_rate)) : ''}
      ${n0(paid) || (sale && !cn && !dn && CP6.buyer(party) === 'consumer') ? row('المسدد', 'Paid', money(n0(paid))) + row('المتبقي', 'Balance', money(n0(doc.total) - n0(paid))) : ''}</tbody></table></div>
    ${doc.note ? `<p class="small" data-dl="note">${esc(uN(doc.note))}</p>` : ''}
    ${wn ? `<p class="small" style="white-space:pre-wrap">${esc(wn)}</p>` : ''}
    ${sale && !cn && c.iban ? `<p class="small" data-dl="bank">${L('للتحويل: الآيبان <span class="num">' + esc(c.iban) + '</span>' + (ibanBank(c.iban) ? ' · ' + esc(ibanBank(c.iban)) : ''), 'Bank transfer: IBAN <span class="num">' + esc(c.iban) + '</span>')}</p>` : ''}
    <div class="iv-foot">${L('صدرت من نظام وعد · تاريخ الطباعة <span class="num">' + esc(today()) + '</span>', 'Issued by Waad · printed <span class="num">' + esc(today()) + '</span>')}</div></div>`;
  // 0310: the company's template for its own sales invoices and notes (the tax title and Arabic are always kept on these)
  const out = sale && typeof docTpl === 'function' ? docTpl(cn ? 'credit' : 'invoice', html) : html;
  return sale ? dlApply('invoice', out) : out;   // 0358: the company's own layout of the body
}
// 0360: the notice to the other trader (CTL arts. 58, 59); opened from #/consumer
function tradeLetter(c, p, doc, kind) {
  const co = S.company || {}, ct = cpContact(), ex = c.kind === 'excess', w = document.createElement('div'); w.dir = 'rtl'; w.setAttribute('data-nt', ''); w.className = 'cnl';
  w.innerHTML = `<div style="border-bottom:1px solid #999;padding-bottom:4mm;margin-bottom:8mm">${co.logo ? `<img src="${esc(co.logo)}" alt="" style="max-height:18mm">` : ''}<div style="font-weight:700;font-size:14pt">${esc(uN(co.name) || '')}</div><div>${co.cr_no ? 'السجل التجاري ' + esc(co.cr_no) : ''} ${ct.phone ? ' · هاتف <bdi dir="ltr">' + esc(ct.phone) + '</bdi>' : ''}${ct.email ? ' · <bdi dir="ltr">' + esc(ct.email) + '</bdi>' : ''}</div></div>
    <p>الرقم: ${esc(c.no)}<br>التاريخ: ${esc(c.notified_on || today())}</p><p>السادة ${esc(uN((p || {}).name) || '')}</p><p>السلام عليكم ورحمة الله وبركاته،</p><h2 style="font-size:14pt">الموضوع: إخطار ${ex ? 'بكمية زائدة في المبيع' : 'بنقص أو عيب في المبيع'}</h2>
    <p>${ex ? 'نشير إلى ما سلمناه لكم' : 'نشير إلى ما استلمناه منكم'} بتاريخ ${esc(c.delivered_on)} بموجب السند رقم ${esc((doc || {}).no || '')}${doc && doc.supplier_doc ? ' (إشعاركم رقم ' + esc(doc.supplier_doc) + ')' : ''}، ونخطركم بما يأتي:</p>
    <p style="border:1px solid #999;padding:4mm;white-space:pre-wrap"><b>${esc(kind)}</b>\n${esc(uT(c.detail))}${c.amount ? '\nالقيمة: ' + money(c.amount) : ''}\nتاريخ الاكتشاف: ${esc(c.found_on)}</p>
    <p>${ex ? 'ونطلب تكملة ثمن الكمية الزائدة أو إعادتها إلينا.' : 'ونطلب معالجة ذلك وإفادتنا كتابة، مع احتفاظنا بحقوقنا كافة.'}${c.notify_by || c.suit_by ? ` ويأتي هذا الإخطار وفق المادة (${ex ? 'التاسعة والخمسين' : 'الثامنة والخمسين'}) من نظام المعاملات التجارية.` : ''}</p><p>وتقبلوا تحياتنا،</p><p style="margin-top:14mm">الاسم: ______________________<br><br>التوقيع والختم: ______________________</p>`;
  printWith(w, '@page{size:A4 portrait;margin:20mm}.cnl{font-family:WaadSAR,"IBM Plex Sans Arabic",Tahoma,Arial,sans-serif;font-size:12pt;line-height:1.9;color:#000}');
}
// the PDF made in the browser is one long drawing cut every page: here a designed sheet gets its own breaks (rows whole, header repeated)
function dlPages(doc) {
  if (!doc.classList.contains('dl')) return;
  const top0 = doc.getBoundingClientRect().top, H = PDF_H, M = 45, y = el => el.getBoundingClientRect().top - top0, end = el => el.getBoundingClientRect().bottom - top0;
  const tb = doc.querySelector('.dl-items table'), hd = tb && tb.querySelector('thead tr');
  if (tb && hd) for (const r of Array.from(tb.querySelectorAll('tbody tr'))) { const p = Math.floor(y(r) / H), lim = (p + 1) * H - M; if (end(r) > lim && end(r) - y(r) < H - 2 * M - 60) {
    const g = document.createElement('tr'); g.innerHTML = `<td colspan="${hd.children.length}" style="border:0;padding:0;height:${Math.ceil((p + 1) * H + M - y(r))}px;background:#fff"></td>`; r.before(g); g.after(hd.cloneNode(true)); } }
  doc.querySelectorAll('.dl-foot').forEach(f => { const p = Math.floor(y(f) / H); if (end(f) > (p + 1) * H - M && end(f) - y(f) < H - 2 * M) { const g = document.createElement('div'); g.style.height = Math.ceil((p + 1) * H + M - y(f)) + 'px'; f.before(g); } });
}
/* 0380: the draft statement filed with the deposit when no auditor is required (executive regulation of the Companies Law, art. 7/2). Arabic only: it goes
   to the Saudi Business Center. y = the financial year, a = the answers and figures of #/acctfirm?t=need, end = the year's last day */
function auditExemptDoc(y, a, end) {
  const co = S.company || {}, d = document.createElement('div'), two = !a.first, row = (t, k, f) => `<tr><td>${t}</td><td class="num">${f(a.now[k])}</td>${two ? `<td class="num">${f(a.prev[k])}</td>` : ''}</tr>`, m = v => money(+v);
  d.className = 'pdoc'; d.dir = 'rtl'; d.lang = 'ar'; d.setAttribute('data-nt', '');
  d.innerHTML = `<section style="padding:10mm">${printHead('إفادة بعدم انطباق شرط مراجع الحسابات')}<p>السنة المالية المنتهية في <b class="num">${esc(end)}</b></p>
    <p>تفيد ${esc(uN(co.name) || "")}${co.cr_no ? `، سجل تجاري رقم <span class="num">${esc(co.cr_no)}</span>` : ''}، بما يلي استنادا إلى الفقرة 2 من المادة 7 من اللائحة التنفيذية لنظام الشركات:</p>
    <ol><li>أن شرط تعيين مراجع حسابات لا ينطبق عليها لهذه السنة، لتحقق وصف الشركة المتناهية الصغر أو الصغيرة فيها، ولأنها ليست من الحالات المستثناة في الفقرة 1 من المادة 19 من نظام الشركات.</li>
    <li>أن أحدا من الشركاء أو المساهمين المالكين 10% على الأقل من الحصص أو الأسهم التي لها حق التصويت لم يطلب كتابة تعيين مراجع حسابات لهذه السنة.</li></ol>
    <table class="lines"><thead><tr><th>البيان</th><th class="num">${y}</th>${two ? `<th class="num">${y - 1}</th>` : ''}</tr></thead><tbody>${row('الإيرادات السنوية', 'revenue', m)}${row('مجموع الأصول', 'assets', m)}${row('عدد الموظفين', 'staff', v => esc(v))}</tbody></table>
    <p>الاسم: ........................................</p><p>الصفة (المدير أو رئيس مجلس الإدارة): ........................................</p><p>التوقيع والتاريخ: ........................................</p></section>`;
  return d;
}
