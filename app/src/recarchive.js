'use strict';
/* «الأرشيف» (#/archive, 0161): one tab per department the reader may open. Each tab gathers what is finished on its own —
   former employees, approved payrolls, void or past-year invoices, closed orders, finished projects, ended contracts, disposed assets —
   shows what was archived by hand (customers, suppliers and items set inactive) with «استرجاع», and keeps the department's archived
   documents in any common format. Everything filters by year and text and leaves as Excel, Word, CSV or PDF. */
// files of posted books documents stay with them (0316 posted_doc_files_keep): no delete button
const ARCH_KEEP = new Set(['journal', 'payment', 'sales_inv', 'purch_bill']);
const ARCH_TABS = [
  { k: 'hr', t: 'الموارد البشرية', ok: () => isHR() || (typeof hrCan === 'function' && (hrCan('hr_emp') || hrCan('hr_cdocs'))) },
  { k: 'finance', t: 'المالية', ok: () => can('je') },
  { k: 'sales', t: 'المبيعات', ok: () => navCan('sales') },
  { k: 'purch', t: 'المشتريات', ok: () => navCan('purch') },
  { k: 'stock', t: 'المخزون', ok: () => navCan('stock') || navCan('items') },
  { k: 'proj', t: 'المشاريع', ok: () => navCan('proj') },
  { k: 'admin', t: 'الإدارة العامة', ok: () => has('owner', 'admin') },
];
const archTabs = () => (S.cid ? ARCH_TABS.filter(x => x.ok()) : []);
const ARCH_MIME = { pdf: 'application/pdf', jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png', webp: 'image/webp', gif: 'image/gif', doc: 'application/msword',
  docx: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', xls: 'application/vnd.ms-excel', xlsx: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  ppt: 'application/vnd.ms-powerpoint', pptx: 'application/vnd.openxmlformats-officedocument.presentationml.presentation', csv: 'text/csv', txt: 'text/plain', rtf: 'application/rtf',
  odt: 'application/vnd.oasis.opendocument.text', ods: 'application/vnd.oasis.opendocument.spreadsheet' };
const ARCH_ACCEPT = Object.keys(ARCH_MIME).map(x => '.' + x).join(',');
const archYear = d => (d ? String(d).slice(0, 4) : '');
const archName = r => (LANG === 'en' && (r.full_name_en || r.name_en)) || uT(r.full_name) || uN(r.name) || '';
const archDl = (blob, name) => { const a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = name; document.body.appendChild(a); a.click(); setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 1500); };

// a document file from the archive, downloaded with its own name
async function archOpen(id) {
  accessNote('file', { ref: 'archive_docs:' + id, label: 'archive' });
  try { const a = await fileBytes('archive_docs', id);
    const inline = /^(application\/pdf|image\/(jpeg|png|webp|gif))$/.test(a.mime), blob = new Blob([a.u], { type: inline ? a.mime : 'application/octet-stream' });
    if (inline) { const w = window.open(URL.createObjectURL(blob), '_blank'); if (!w) archDl(blob, a.name); } else archDl(blob, a.name);
  } catch (er) { toast(er.message); }
}

// what finished on its own in each department: [title, columns, rows, date of the row]
async function archAuto(k) {
  const C = { company_id: 'eq.' + S.cid }, td = today(), y0 = td.slice(0, 4) + '-01-01', q = (t, o) => db.get(t, Object.assign({}, C, o)).catch(() => []);
  const [pm] = await Promise.all([q('parties', { select: 'id,name,name_en' })]); const pn = id => { const p = pm.find(x => x.id === id); return p ? archName(p) : ''; };
  const link = (h, t) => `<a href="${h}">${esc(t)}</a>`;
  if (k === 'hr') {
    const [em, jo] = await Promise.all([q('employees', { end_date: 'lt.' + td, order: 'end_date.desc', select: 'id,emp_no,full_name,full_name_en,job_title,job_title_en,hire_date,end_date,end_reason' }),
      q('job_openings', { status: 'eq.closed', order: 'created_at.desc', select: 'id,title,created_at' })]);
    return [['الموظفون السابقون', [{ t: 'الموظف', h: e => link('#/emp/' + e.id, archName(e)) + ` <span class="num muted small">${esc(e.emp_no || '')}</span>` },
        { t: 'الوظيفة', h: e => esc((LANG === 'en' && e.job_title_en) || uN(e.job_title) || '') }, { t: 'المباشرة', h: e => fdate(e.hire_date) }, { t: 'آخر يوم عمل', h: e => fdate(e.end_date) },
        { t: 'سبب الانتهاء', h: e => esc(tr(e.end_reason || '—')) }], em, e => e.end_date],
      ['الوظائف المغلقة', [{ t: 'الوظيفة', h: j => link('#/recruit', j.title) }, { t: 'تاريخ الإعلان', h: j => fdate(j.created_at) }], jo, j => j.created_at]];
  }
  if (k === 'finance') {
    const [pr, pl, fa] = await Promise.all([q('payroll_runs', { status: 'in.(approved,paid)', order: 'year.desc,month.desc', select: 'id,year,month,status,pay_date' }),
      q('period_locks', { order: 'at.desc', select: 'action,through,reason,at' }), q('fixed_assets', { status: 'eq.disposed', order: 'disposed_on.desc', select: 'id,code,name,name_en,cost,disposed_on' })]);
    return [['مسيرات الرواتب المعتمدة', [{ t: 'المسير', h: r => link('#/payroll/' + r.id, r.month + '/' + r.year) }, { t: 'تاريخ الصرف', h: r => (r.pay_date || r.paid_at ? fdate(r.pay_date || saT(r.paid_at).slice(0, 10)) : '—') }, { t: 'الحالة', h: r => badge(r.status) }], pr, r => r.year + '-' + String(r.month).padStart(2, '0') + '-01'],
      ['إقفال الفترات المالية', [{ t: 'حتى تاريخ', h: r => fdate(r.through) }, { t: 'الإجراء', h: r => esc(tr(r.action === 'lock' ? 'إقفال' : r.action === 'unlock' ? 'فتح' : r.action || '')) }, { t: 'السبب', h: r => esc(uN(r.reason) || '—') }, { t: 'في', h: r => fdate(r.at) }], pl, r => r.through || r.at],
      ['الأصول المستبعدة', [{ t: 'الأصل', h: r => esc((r.code ? r.code + ' · ' : '') + archName(r)) }, { t: 'التكلفة', r: 1, h: r => money(r.cost) }, { t: 'تاريخ الاستبعاد', h: r => fdate(r.disposed_on) }], fa, r => r.disposed_on]];
  }
  if (k === 'sales' || k === 'purch') {
    const sale = k === 'sales', tb = sale ? 'sales_invoices' : 'purchase_bills', base = sale ? '#/sales/' : '#/purchases/';
    const [docs, ord, ag] = await Promise.all([q(tb, { or: `(status.eq.void,date.lt.${y0})`, order: 'date.desc', limit: 2000, select: 'id,no,date,total,party_id,status' }),
      sale ? Promise.resolve([]) : q('purchase_orders', { status: 'in.(closed,cancelled)', order: 'date.desc', limit: 1000, select: 'id,no,date,party_id,status' }),
      q('agreements', { direction: 'eq.' + (sale ? 'sale' : 'purchase'), status: 'in.(ended,terminated)', order: 'end_date.desc', select: 'id,no,title,party_id,end_date,value,status' })]);
    const out = [[sale ? 'فواتير المبيعات الملغاة أو من سنوات سابقة' : 'فواتير المشتريات الملغاة أو من سنوات سابقة', [{ t: 'الفاتورة', h: r => link(base + r.id, r.no) }, { t: 'التاريخ', h: r => fdate(r.date) },
        { t: sale ? 'العميل' : 'المورد', h: r => esc(pn(r.party_id)) }, { t: 'الإجمالي', r: 1, h: r => money(r.total) }, { t: 'الحالة', h: r => (r.status === 'void' ? `<span class="badge bad">${esc(tr('ملغاة'))}</span>` : `<span class="badge">${esc(tr('سنة سابقة'))}</span>`) }], docs, r => r.date]];
    if (!sale) out.push(['أوامر الشراء المغلقة', [{ t: 'الأمر', h: r => link('#/porders/' + r.id, r.no) }, { t: 'التاريخ', h: r => fdate(r.date) }, { t: 'المورد', h: r => esc(pn(r.party_id)) }, { t: 'الحالة', h: r => badge(r.status) }], ord, r => r.date]);
    out.push(['العقود المنتهية', [{ t: 'العقد', h: r => link('#/agreements', r.no + ' ' + r.title) }, { t: 'الطرف', h: r => esc(pn(r.party_id)) }, { t: 'انتهى في', h: r => (r.end_date ? fdate(r.end_date) : '—') }, { t: 'القيمة', r: 1, h: r => money(r.value) }], ag, r => r.end_date]);
    return out;
  }
  if (k === 'proj') {
    const pj = await q('projects', { status: 'in.(done,cancelled)', order: 'due_date.desc', select: 'id,no,name,party_id,status,start_date,due_date' });
    return [['المشاريع المنتهية والملغاة', [{ t: 'المشروع', h: r => link('#/projects/' + r.id, (r.no ? r.no + ' · ' : '') + r.name) }, { t: 'العميل', h: r => esc(pn(r.party_id)) }, { t: 'المدة', h: r => `<span class="num">${esc((r.start_date || '') + (r.due_date ? ' – ' + r.due_date : ''))}</span>` }, { t: 'الحالة', h: r => badge(r.status) }], pj, r => r.due_date || r.start_date]];
  }
  return [];
}

// archived by hand: customers / suppliers / items set inactive, with restore
async function archManual(k) {
  const C = { company_id: 'eq.' + S.cid, active: 'eq.false' };
  if (k === 'sales' || k === 'purch') { const kind = k === 'sales' ? 'customer' : 'supplier', rows = await db.get('parties', Object.assign({ kind: 'eq.' + kind, order: 'name', select: 'id,name,name_en,vat_no,phone' }, C)).catch(() => []);
    return { t: k === 'sales' ? 'العملاء المؤرشفون' : 'الموردون المؤرشفون', table: 'parties', rows, cols: [{ t: 'الاسم', h: r => `<a href="#/${k === 'sales' ? 'customer/' + r.id : 'parties/supplier'}">${esc(archName(r))}</a>` }, { t: 'الرقم الضريبي', h: r => `<span class="num">${esc(r.vat_no || '—')}</span>` }] }; }
  if (k === 'stock') { const rows = await db.get('items', Object.assign({ order: 'code', select: 'id,code,name,name_en,type' }, C)).catch(() => []);
    return { t: 'الأصناف المؤرشفة', table: 'items', rows, cols: [{ t: 'الصنف', h: r => esc((r.code ? r.code + ' · ' : '') + archName(r)) }] }; }
  return null;
}

VIEWS['#/archive'] = async (page, arg, qs) => {
  const tabs = archTabs(); if (!tabs.length) { page.innerHTML = `<div class="note">${esc(tr('لا يوجد أرشيف متاح لصلاحياتك.'))}</div>`; return; }
  const k = (qs && qs.get('s') && tabs.find(x => x.k === qs.get('s'))) ? qs.get('s') : tabs[0].k, tab = tabs.find(x => x.k === k), boss = has('owner', 'admin');
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الأرشيف'))}</h1><div class="muted">${esc(tr('ما انتهى في كل قسم يُجمع هنا تلقائيا، وما أرشفته بنفسك تسترجعه متى شئت، ومستندات القسم بأي صيغة: PDF وWord وExcel وصور وغيرها.'))}</div></div>
      <button class="btn pri" id="arnew" disabled>+ ${esc(tr('مستند للأرشيف'))}</button></div>
    <div class="tabs" role="tablist">${tabs.map(x => `<a role="tab" class="tab${x.k === k ? ' on' : ''}" aria-selected="${x.k === k}" href="#/archive?s=${x.k}">${esc(tr(x.t))}</a>`).join('')}</div>
    <div class="row" style="gap:8px;margin:12px 0;flex-wrap:wrap"><input type="search" id="arq" placeholder="${esc(tr('بحث في الأرشيف'))}" aria-label="${esc(tr('بحث في الأرشيف'))}" style="max-width:280px">
      <select id="ary" aria-label="${esc(tr('السنة'))}" style="width:auto"><option value="">${esc(tr('كل السنوات'))}</option></select>
      <span style="flex:1"></span><button class="btn sm" data-ex="xlsx" disabled>Excel</button><button class="btn sm" data-ex="doc" disabled>Word</button><button class="btn sm" data-ex="csv" disabled>CSV</button><button class="btn sm" data-ex="pdf" disabled>PDF</button></div>
    <div id="arbody"><p class="muted">${esc(tr('جارٍ التحميل…'))}</p></div>`;
  const [auto, man, docs, emps, parties] = await Promise.all([archAuto(k), archManual(k),
    db.get('archive_docs', { company_id: 'eq.' + S.cid, section: 'eq.' + k, order: 'created_at.desc', select: 'id,title,doc_date,ref,note,employee_id,party_id,file_name,mime,size,created_at,doc_kind' }).catch(() => []),
    k === 'hr' ? employeesMap().catch(() => ({})) : {}, ['sales', 'purch'].includes(k) ? db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.' + (k === 'sales' ? 'customer' : 'supplier'), select: 'id,name,name_en', order: 'name' }).catch(() => []) : []]);
  const years = new Set(); auto.forEach(([, , rows, dt]) => rows.forEach(r => { const y = archYear(dt(r)); if (y) years.add(y); })); docs.forEach(d => years.add(archYear(d.doc_date || d.created_at)));
  $('#ary', page).insertAdjacentHTML('beforeend', [...years].filter(Boolean).sort().reverse().map(y => `<option class="num">${y}</option>`).join(''));
  const who = d => (d.employee_id && emps[d.employee_id] ? archName(emps[d.employee_id]) : d.party_id ? archName(parties.find(p => p.id === d.party_id) || {}) : '');
  const draw = () => {
    const y = $('#ary', page).value, keep = (rows, dt) => (y ? rows.filter(r => archYear(dt(r)) === y) : rows);
    const dcols = [{ t: 'المستند', h: d => `<a href="#" data-ao="${d.id}">${esc(uT(d.title))}</a><div class="small muted" data-nt>${esc(d.file_name)} · ${Math.max(1, Math.round(d.size / 1024))} KB</div>` },
      { t: 'التاريخ', h: d => (d.doc_date ? fdate(d.doc_date) : '—') }, { t: 'المرجع', h: d => `<span class="num">${esc(d.ref || '—')}</span>` },
      { t: k === 'hr' ? 'الموظف' : ['sales', 'purch'].includes(k) ? 'الطرف' : 'ملاحظة', h: d => esc(who(d) || uN(d.note) || '—') }, { t: 'أُضيف', h: d => fdate(d.created_at) },
      ...(boss ? [{ t: '', h: d => ARCH_KEEP.has(d.doc_kind) ? `<span class="small muted" title="${esc(tr('المرفقات تبقى مع المستند المرحّل ولا تُحذف'))}">🔒</span>`
        : `<button class="btn sm danger" data-ad="${d.id}" aria-label="${esc(tr('حذف'))}">×</button>` }] : [])];
    $('#arbody', page).innerHTML = `<section class="arsec"><h2>${esc(tr('مستندات أرشيف') + ' ' + tr(tab.t))}</h2>${tbl(dcols, keep(docs, d => d.doc_date || d.created_at), { empty: 'لا توجد مستندات مؤرشفة بعد' })}</section>
      ${auto.map(([t, cols, rows, dt]) => `<section class="arsec"><h2>${esc(tr(t))} <span class="badge num">${keep(rows, dt).length}</span></h2>${tbl(cols, keep(rows, dt), { empty: 'لا يوجد' })}</section>`).join('')}
      ${man ? `<section class="arsec"><h2>${esc(tr(man.t))} <span class="badge num">${man.rows.length}</span></h2><p class="muted small">${esc(tr('تؤرشفها بإلغاء «نشط» في ملفها، فتختفي من الفواتير والأوامر الجديدة وتبقى في السجلات القديمة.'))}</p>
        ${tbl(man.cols.concat([{ t: '', h: r => `<button class="btn sm" data-ar="${r.id}">${esc(tr('استرجاع'))}</button>` }]), man.rows, { empty: 'لا يوجد' })}</section>` : ''}`;
    $$('[data-ao]', page).forEach(a => a.onclick = e => { e.preventDefault(); archOpen(a.dataset.ao); });
    $$('[data-ad]', page).forEach(b => b.onclick = async () => { if (!(await confirmBox(tr('حذف من الأرشيف'), tr('يُحذف المستند نهائيا ولا يمكن استرجاعه.'), tr('حذف')))) return;
      try { await db.del('archive_docs', { id: 'eq.' + b.dataset.ad }); toast(tr('تم الحذف')); route(); } catch (er) { toast(er.message); } });
    $$('[data-ar]', page).forEach(b => b.onclick = async () => { try { await db.upd(man.table, { id: 'eq.' + b.dataset.ar }, { active: true }); toast(tr('أُعيد إلى السجلات النشطة')); route(); } catch (er) { toast(er.message); } });
    filter();
  };
  const filter = () => { const s = $('#arq', page).value, w = arWords(s); $$('#arbody tbody tr', page).forEach(tr0 => { tr0.hidden = !arHit(tr0.textContent, w); }); };
  $('#arq', page).oninput = filter; $('#ary', page).onchange = draw; draw();
  // the archive leaves as Excel, Word, CSV or PDF (only what the year and search show)
  const sheetName = 'waad-archive-' + k + ($('#ary', page).value ? '-' + $('#ary', page).value : '');
  const visible = () => { const c = $('#arbody', page).cloneNode(true); $$('tr[hidden]', c).forEach(x => x.remove()); $$('button', c).forEach(x => x.remove()); return c; };
  $$('[data-ex]', page).forEach(b => b.onclick = () => { const f = b.dataset.ex, c = visible(), name = sheetName + '-' + today();
    if (f === 'xlsx') return tablesXlsx(c, name);
    if (f === 'csv') { const lines = []; $$('section', c).forEach(sec => { lines.push('"' + $('h2', sec).textContent.trim().replace(/"/g, '""') + '"'); $$('tr', sec).forEach(r => lines.push([...r.children].map(x => '"' + x.textContent.trim().replace(/\s+/g, ' ').replace(/"/g, '""') + '"').join(','))); lines.push(''); });
      return archDl(new Blob(['﻿' + lines.join('\r\n')], { type: 'text/csv;charset=utf-8' }), name + '.csv'); }
    if (f === 'doc') { const html = `<html xmlns:o="urn:schemas-microsoft-com:office:office" xmlns:w="urn:schemas-microsoft-com:office:word"><head><meta charset="utf-8"><title>${esc(tr('الأرشيف'))}</title>
        <style>body{font-family:Arial,sans-serif;direction:${LANG === 'en' ? 'ltr' : 'rtl'}}table{border-collapse:collapse;width:100%;margin-bottom:14px}td,th{border:1px solid #999;padding:4px 6px;font-size:11pt}h2{font-size:14pt}</style></head>
        <body><h1>${esc(tr('الأرشيف') + ' · ' + tr(tab.t))}</h1><p>${esc(uN((S.company || {}).name) || '')} · ${esc(today())}</p>${c.innerHTML}</body></html>`;
      return archDl(new Blob(['﻿' + html], { type: 'application/msword' }), name + '.doc'); }
    const doc = document.createElement('div'); doc.className = 'pdoc'; doc.innerHTML = printHead(tr('الأرشيف') + ' · ' + tr(tab.t)) + c.innerHTML; printWith(doc, '@page{size:A4 landscape;margin:10mm}'); });
  // a document of any common format into this department's archive
  $$('#arnew,[data-ex]', page).forEach(x => { x.disabled = false; });   // they wait for the records: greyed until these are here
  $('#arnew', page).onclick = () => {
    const sel = k === 'hr' ? field('الموظف (اختياري)', `<select name="emp"><option value="">—</option>${Object.values(emps).sort((a, b) => archName(a).localeCompare(archName(b))).map(e => opt(e.id, archName(e) + (e.end_date && e.end_date < today() ? ' (' + tr('سابق') + ')' : ''))).join('')}</select>`)
      : ['sales', 'purch'].includes(k) ? field(k === 'sales' ? 'العميل (اختياري)' : 'المورد (اختياري)', `<select name="party"><option value="">—</option>${parties.map(p => opt(p.id, archName(p))).join('')}</select>`) : '';
    modal(tr('مستند للأرشيف') + ' · ' + tr(tab.t), `<div class="fg">${field('العنوان', inp('title', '', 'required maxlength="150"'), 'wide')}${field('تاريخ المستند', '<input type="date" name="d">')}${field('المرجع أو الرقم', inp('ref', '', 'maxlength="60"'))}${sel}
      ${field('ملاحظة', inp('note', '', 'maxlength="500"'), 'wide')}<div class="wide"><label for="arf">${esc(tr('الملفات'))}</label><input type="file" id="arf" multiple accept="${ARCH_ACCEPT}">
      <p class="muted small" style="margin:4px 0 0">${esc(tr('PDF أو Word أو Excel أو PowerPoint أو صور أو نص أو CSV، حتى 5 ميجابايت للملف، وحتى 10 ملفات.'))}</p></div></div>`, {
      ok: 'حفظ في الأرشيف', onOk: async f => {
        const fl = [...($('#arf').files || [])].slice(0, 10); if (!fl.length) throw new Error(tr('اختر ملفا واحدا على الأقل'));
        if ((f.title || '').trim().length < 2) throw new Error(tr('اكتب عنوان المستند'));
        for (const file of fl) {
          const ext = (file.name.split('.').pop() || '').toLowerCase(), mime = ARCH_MIME[ext]; if (!mime) throw new Error(tr('صيغة غير مدعومة') + ': ' + file.name);
          let data, m = mime;
          if (/^image\//.test(mime) && file.size > 5 * 1048576) { const a = await readAttachment(file); data = a.data; m = a.mime; }
          else { if (file.size > 5 * 1048576) throw new Error(tr('حجم الملف أكبر من 5 ميجابايت') + ': ' + file.name); data = await blobB64(file); }
          await db.ins('archive_docs', { company_id: S.cid, section: k, title: (fl.length > 1 ? f.title.trim() + ' · ' + file.name : f.title.trim()).slice(0, 150), doc_date: f.d || null, ref: blank(f.ref), note: blank(f.note),
            employee_id: f.emp || null, party_id: f.party || null, file_name: file.name.slice(0, 200), mime: m, size: Math.round(data.length * 3 / 4), data });
        }
        toast(tr('حُفظ في الأرشيف')); route(); } });
  };
};
