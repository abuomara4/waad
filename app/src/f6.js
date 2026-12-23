'use strict';
/* ===== 0342 (chunk f6, owner 2026-12-23): the one HR reference shown on every HR indicator screen, the invoice as a PDF/A-3 file with
   its cleared XML inside, today's exchange rates entered together, and the IAS 38 ¶57 assessment before R&D costs are capitalised ===== */

/* ---------- HR indicators: one reference (hr_kpi_ref) for headcount, turnover and Saudization ---------- */
const HRREF = {};
async function hrRef(from, to) {
  const k = S.cid + '|' + (from || '') + '|' + (to || ''), c = HRREF[k];
  if (c && Date.now() - c.at < 60000) return c.v;
  const v = await db.rpc('hr_kpi_ref', { p_company: S.cid, p_from: from || null, p_to: to || null }).catch(() => null);
  HRREF[k] = { at: Date.now(), v }; return v;
}
const hrRefNote = r => r ? `<p class="small muted" data-hrref>${esc(tr('أرقام موحدة في كل شاشات الموارد البشرية'))}: ${esc(tr('العدد = على رأس العمل في آخر يوم من الفترة؛ الدوران = المغادرون في الفترة ÷ متوسط العدد (أول يوم وكل نهاية شهر وآخر يوم) × 100؛ التوطين = نسبة نطاقات الموزونة كما في شاشة نطاقات.'))} <span class="num" dir="ltr">${esc(r.from)} → ${esc(r.to)}</span>${r.branches ? ' · ' + esc(tr('فروعك فقط')) : ''}</p>` : '';
// the analytics and the HR dashboard section read the same figures (owner, admin and HR, who see every department)
async function anHrRef(d, from, to) {
  if (!d || !d.hr || !has('owner', 'admin', 'hr')) return;
  const r = await db.rpc('hr_kpi_ref', { p_company: S.cid, p_from: from, p_to: to }).catch(() => null); if (!r) return;
  Object.assign(d.hr, { headcount: r.headcount, headcount_start: r.headcount_start, joiners: r.joiners, leavers: r.leavers, turnover: r.turnover, saudi: r.saudi, nit_pct: r.nit_pct });
}

/* ---------- the tax invoice as PDF/A-3 with the cleared (or reported) XML attached (ISO 19005-3), made on the device ---------- */
async function zatcaPdfA3(docId, no, printBtn) {
  const [z] = await db.get('zatca_docs', { doc_id: 'eq.' + docId, select: 'xml,status,inv_type,last_error' });
  if (!z || !z.xml) throw new Error(tr('لا يوجد ملف XML محفوظ لهذا المستند بعد'));
  if (zatcaHeld(z)) throw new Error(tr('لا تُسلَّم للعميل قبل اعتماد زاتكا'));
  const node = await docCapture(printBtn), pages = await pdfPages(node), nm = String(no).replace(/[^\w-]+/g, '_');
  const pdf = F6P.pdfA3(pages, tr('فاتورة') + ' ' + no, { name: nm + '.xml', data: new TextEncoder().encode(z.xml), mime: 'application/xml', desc: 'ZATCA ' + z.status + ' XML ' + nm, rel: 'Data' }, { lang: LANG === 'en' ? 'en' : 'ar' });
  anSave(new Blob([pdf], { type: 'application/pdf' }), nm + '-PDFA3.pdf');
}

/* ---------- exchange rates: the currencies without a rate for today, entered together ---------- */
function fxStaleCard(box, curs, h) {
  if (!box || !curs || !curs.length) return;
  const td = today(), last = {}; (h || []).forEach(r => { if (!last[r.code] || r.day > last[r.code].day) last[r.code] = r; });
  const stale = curs.filter(c => !last[c.code] || last[c.code].day < td); if (!stale.length) return;
  box.insertAdjacentHTML('afterbegin', `<div class="card" id="fxst" style="margin-top:14px"><h2>${esc(tr('أسعار اليوم غير مدخلة'))}</h2>
    <p class="small">${stale.map(c => `<span class="num">${esc(c.code)}</span> ${esc(tr('آخر سعر'))} ${last[c.code] ? `<span class="num">${+last[c.code].rate}</span> (${fdate(last[c.code].day)})` : '—'}`).join(' · ')}</p>
    ${can('coa') ? `<button type="button" class="btn sm pri" id="fxtd">${esc(tr('إدخال أسعار اليوم'))}</button>` : ''}
    <p class="small muted">${esc(tr('حتى تُدخل سعر اليوم تأخذ الفواتير آخر سعر قبله. وعد لا يجلب الأسعار آليا: لم نتحقق من مصدر رسمي مجاني منشور، والجلب من موقع خارجي ينتظر قرار المالك.'))}</p></div>`);
  if ($('#fxtd', box)) $('#fxtd', box).onclick = () => modal(tr('أسعار الصرف لليوم') + ' ' + td, `<div class="fg">${stale.map(c => field(c.code + ' (' + tr('ريال') + ')', `<input type="number" step="0.000001" min="0.000001" data-fxr="${esc(c.code)}" value="${last[c.code] ? +last[c.code].rate : +c.rate || ''}" required>`)).join('')}
      ${field('المصدر', inp('src', '', 'maxlength="120" placeholder="' + esc(tr('مثال: نشرة البنك')) + '"'), 'wide')}</div>`, {
    onOk: async (f, dlg) => { const rows = $$('[data-fxr]', dlg).map(i => ({ code: i.dataset.fxr, day: td, rate: +i.value, source: (f.src || '').trim() || null }));
      if (rows.some(r => !(r.rate > 0))) throw new Error(tr('أدخل سعرا أكبر من صفر'));
      const n = await db.rpc('currency_rates_import', { p_company: S.cid, p_rows: rows }); cache.cur = null; toast(tr('استُورد') + ' ' + n + ' ' + tr('سعر')); route(); } });
}

/* ---------- R&D: the six conditions of IAS 38 ¶57, each with its evidence, approved by the owner or an admin who did not write it ---------- */
const RD57 = [['a', 'الجدوى الفنية لإكمال الأصل حتى يصبح متاحا للاستخدام أو البيع'], ['b', 'نية إكمال الأصل واستخدامه أو بيعه'], ['c', 'القدرة على استخدام الأصل أو بيعه'],
  ['d', 'كيف سيولّد الأصل منافع اقتصادية مستقبلية محتملة (سوق لمنتجه أو لفائدته داخل المنشأة)'], ['e', 'توفر الموارد الفنية والمالية وغيرها لإكمال التطوير واستخدام الأصل أو بيعه'],
  ['f', 'القدرة على قياس النفقات المنسوبة إلى الأصل خلال التطوير بموثوقية']];
async function rdAssessCard(el, p) {
  if (!el) return;
  const [a] = await db.get('rd_cap_assess', { project_id: 'eq.' + p.id }).catch(() => []), cr = (a && a.criteria) || {};
  const st = !a ? ['', 'لم يُقيَّم'] : a.status === 'approved' ? ['ok', 'معتمد'] : ['', 'مسودة بانتظار الاعتماد'];
  el.insertAdjacentHTML('beforeend', `<div id="rd57" style="margin-top:12px"><h3>${esc(tr('شروط رسملة تكاليف التطوير (معيار المحاسبة الدولي 38، الفقرة 57)'))} <span class="badge ${st[0]}">${esc(tr(st[1]))}</span></h3>
    ${a ? `<p class="small">${esc(tr('الإطار'))}: <b>${esc(tr(a.framework === 'ifrs_sme' ? 'المعيار الدولي للمنشآت الصغيرة والمتوسطة' : 'المعايير الدولية كاملة'))}</b></p>` : ''}
    <ul class="small" style="margin:4px 0">${RD57.map(([k, t]) => `<li>${cr[k] && cr[k].ok ? '✓' : '✗'} ${esc(tr(t))}${cr[k] && cr[k].note ? ` — <span class="muted" data-nt>${esc(cr[k].note)}</span>` : ''}</li>`).join('')}</ul>
    <div class="row" style="gap:6px">${can('je') ? `<button type="button" class="btn sm" id="rd57e">${esc(tr('تقييم الشروط'))}</button>` : ''}${a && a.status === 'draft' && has('owner', 'admin') && a.saved_by !== S.session.user.id ? `<button type="button" class="btn sm pri" id="rd57a">${esc(tr('اعتماد التقييم'))}</button>` : ''}</div>
    <p class="small muted">${esc(tr('لا تُرسمل تكاليف التطوير إلا إذا ثبتت الشروط الست كلها بدليل، ويعتمد التقييم المالك أو مدير النظام غير من كتبه. في المعيار الدولي للمنشآت الصغيرة والمتوسطة (الفقرة 18.14) تبقى نفقات البحث والتطوير مصروفا. تكاليف مرحلة البحث مصروف دائما. للتحقق مع مراجع الحسابات.'))}</p></div>`);
  if ($('#rd57e', el)) $('#rd57e', el).onclick = () => modal(tr('تقييم شروط الرسملة'), `<div class="fg">${field('الإطار المحاسبي للمنشأة', `<select name="fw">${opt('ifrs', tr('المعايير الدولية كاملة'), a && a.framework)}${opt('ifrs_sme', tr('المعيار الدولي للمنشآت الصغيرة والمتوسطة'), a && a.framework)}</select>`, 'wide')}
      ${RD57.map(([k, t]) => `<div class="wide card" style="padding:8px"><label class="row small" style="gap:6px"><input type="checkbox" data-c57="${k}" style="width:auto"${cr[k] && cr[k].ok ? ' checked' : ''}> <b>${esc(tr(t))}</b></label>
        <textarea data-n57="${k}" rows="2" maxlength="800" placeholder="${esc(tr('الدليل (دراسة، قرار، موازنة…)'))}" aria-label="${esc(tr('الدليل'))}">${esc((cr[k] && cr[k].note) || '')}</textarea></div>`).join('')}
      ${field('ملاحظة', inp('note', a && a.note, 'maxlength="2000"'), 'wide')}</div>`, { wide: true,
    onOk: async (f, d) => { const c = {}; RD57.forEach(([k]) => { c[k] = { ok: $(`[data-c57="${k}"]`, d).checked, note: $(`[data-n57="${k}"]`, d).value.trim() }; });
      await db.rpc('rd_cap_assess_save', { p_project: p.id, p_doc: { framework: f.fw, criteria: c, note: f.note || '' } }); toast(tr('تم الحفظ')); route(); } });
  if ($('#rd57a', el)) $('#rd57a', el).onclick = e => busy(e.target, async () => { try { await db.rpc('rd_cap_assess_approve', { p_project: p.id }); toast(tr('تم الاعتماد')); route(); } catch (er) { toast(er.message); } });
}
