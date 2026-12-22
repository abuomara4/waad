void 'v';   // not strict, as inside the page
/* Finance and accounting gaps of the department review (0286, owner's request 2026-12-18):
   formal statements with comparatives, statement-line mapping, indirect cash flow, end-of-service provision, sub-ledger
   reconciliation, asset operations (categories, CWIP, impairment, revaluation, counts), budget control, close tasks and module
   close, attachments on books documents, foreign-currency accounts, treasury, bank rules, netting and early discount, supplier
   statements, segregation of duties, zakat/tax books, the auditor pack. Every action goes through its database function. */

const FG_NIL = '00000000-0000-0000-0000-000000000000';
const fgYearAgo = d => { const x = new Date(d); x.setFullYear(x.getFullYear() - 1); return x.toISOString().slice(0, 10); };
const fgNum = v => `<span class="num ${n0(v) < 0 ? 'bad' : ''}">${money(v)}</span>`;
const fgCash = async () => (await accounts()).filter(a => a.parent_code === '1100' && !a.is_header);
const fgDeny = page => { page.innerHTML = '<div class="err">غير مصرح</div>'; };
const fgSeg = (tabs, cur, base) => `<div class="seg" style="margin-bottom:14px">${tabs.map(([k, t]) => `<a href="${base}?t=${k}" class="${k === cur ? 'on' : ''}">${esc(tr(t))}</a>`).join('')}</div>`;

/* ---------- attachments on a books document (archive_docs linked by doc_kind / doc_id) ---------- */
async function finFiles(box, kind, id, section = 'finance', canAdd = true) {
  if (!box || !id) return;
  const rows = await db.get('archive_docs', { company_id: 'eq.' + S.cid, doc_kind: 'eq.' + kind, doc_id: 'eq.' + id, select: 'id,file_name,size,created_at', order: 'created_at' }).catch(() => []);
  box.innerHTML = `<div class="small"><b>${esc(tr('المرفقات'))}</b> ${rows.map(r => `<button type="button" class="btn sm" data-ff="${r.id}">📎 ${esc(r.file_name)}</button>`).join(' ') || `<span class="muted">${esc(tr('لا توجد مرفقات'))}</span>`}
    ${canAdd ? `<label class="btn sm" style="margin:0">${esc(tr('+ إرفاق مستند'))}<input type="file" hidden accept="${typeof ARCH_ACCEPT === 'string' ? ARCH_ACCEPT : ''}"></label>` : ''}</div>`;
  $$('[data-ff]', box).forEach(b => b.onclick = () => archOpen(b.dataset.ff));
  const fi = $('input[type=file]', box);
  if (fi) fi.onchange = async () => { const file = fi.files[0]; if (!file) return;
    try { const ext = (file.name.split('.').pop() || '').toLowerCase(), mime = ARCH_MIME[ext]; if (!mime) throw new Error(tr('صيغة غير مدعومة') + ': ' + file.name);
      let data, m = mime;
      if (/^image\//.test(mime) && file.size > 5 * 1048576) { const a = await readAttachment(file); data = a.data; m = a.mime; }
      else { if (file.size > 5 * 1048576) throw new Error(tr('حجم الملف أكبر من 5 ميجابايت')); data = await blobB64(file); }
      await db.ins('archive_docs', { company_id: S.cid, section, title: file.name.slice(0, 150), file_name: file.name.slice(0, 200), mime: m, size: Math.round(data.length * 3 / 4), data, doc_kind: kind, doc_id: id });
      toast(tr('أُرفق المستند')); finFiles(box, kind, id, section, canAdd);
    } catch (e) { toast(e.message); } };
}

/* ---------- formal financial statements (IAS 1), mapping, indirect cash flow, notes, XBRL ---------- */
const FS_SEC = { ca: 'الأصول المتداولة', nca: 'الأصول غير المتداولة', cl: 'الخصوم المتداولة', ncl: 'الخصوم غير المتداولة', eq: 'حقوق الملكية', rev: 'الإيرادات', cogs: 'تكلفة الإيرادات', opex: 'المصروفات التشغيلية', oth: 'إيرادات ومصروفات أخرى', fin: 'التمويل', tax: 'الزكاة والضريبة' };
const fsName = l => (LANG === 'en' && l.name_en) || l.name;
VIEWS['#/fs'] = async (page, arg, q) => {
  if (!can('reports') && !can('coa')) return fgDeny(page);
  const t = q.get('t') || 'st', to = q.get('to') || today(), from = q.get('from') || fyStart(to), cmpOn = q.get('c') !== '0';
  const tabs = [['st', 'القوائم المالية'], ['cf', 'التدفقات النقدية (غير مباشرة)'], ['int', 'القوائم الأولية (ربع سنوية)'], ['notes', 'الإيضاحات'], ['map', 'ربط الحسابات بالبنود']].concat((S.company || {}).group_id ? [['grp', 'دليل المجموعة']] : []);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('القوائم المالية'))}</h1><div class="muted small">${esc(tr('وفق المعايير الدولية للتقارير المالية المعتمدة في المملكة: مركز مالي مصنف، ربح أو خسارة ودخل شامل آخر، تغيرات حقوق الملكية، تدفقات نقدية، إيضاحات، مع عمود المقارنة.'))}</div></div></div>
    ${fgSeg(tabs, t, '#/fs')}
    ${['st', 'cf', 'notes'].includes(t) ? `<form id="fsf" class="row card" style="padding:12px;flex-wrap:wrap;gap:6px"><input type="hidden" name="t" value="${t}"><label style="margin:0">${esc(tr('من'))}</label><input type="date" name="from" value="${from}" style="width:auto">
      <label style="margin:0">${esc(tr('إلى'))}</label><input type="date" name="to" value="${to}" style="width:auto"><label class="row" style="margin:0"><input type="checkbox" name="c"${cmpOn ? ' checked' : ''}> ${esc(tr('مقارنة بالسنة السابقة'))}</label>
      <button class="btn">${esc(tr('عرض'))}</button><button type="button" class="btn" id="fsx">Excel</button><button type="button" class="btn" id="fsp">${esc(tr('طباعة'))}</button>${t === 'st' ? `<button type="button" class="btn" id="fsxb">XBRL</button>` : ''}</form>` : ''}<div id="fsb">${esc(tr('جاري التحميل…'))}</div>`;
  const b = $('#fsb', page);
  if (t === 'int') { await fsInterim(b, q).catch(e => showErr(b, e)); return; }
  if ($('#fsf', page)) { $('#fsf', page).onsubmit = e => { e.preventDefault(); const f = formData(e.target); location.hash = '#/fs?' + qs({ t, from: f.from, to: f.to, c: f.c ? 1 : 0 }); };
    $('#fsx', page).onclick = () => tablesXlsx(b, tr('القوائم المالية') + ' ' + to); $('#fsp', page).onclick = () => printBlock(b, tr('القوائم المالية') + ' · ' + from + ' → ' + to); }
  try {
    if (t === 'st' || t === 'notes') {
      const x = await db.rpc('fin_statements', { p_company: S.cid, p_from: from, p_to: to, p_cmp_from: fgYearAgo(from), p_cmp_to: fgYearAgo(to), p_branch: null });
      const L = x.lines, sec = s => L.filter(l => l.section === s), sum = (ls, k) => ls.reduce((a, l) => a + n0(l[k]), 0);
      const th = `<tr><th></th><th class="r">${esc(fdate(to))}</th>${cmpOn ? `<th class="r">${esc(fdate(x.cmp_to))}</th>` : ''}</tr>`;
      const row = (name, c, p, cls = '') => `<tr class="${cls}"><td>${cls ? '<b>' + esc(name) + '</b>' : '&nbsp;&nbsp;' + esc(name)}</td><td class="r">${fgNum(c)}</td>${cmpOn ? `<td class="r">${fgNum(p)}</td>` : ''}</tr>`;
      const block = (secs, title) => secs.map(s => { const ls = sec(s).filter(l => n0(l.cur) || n0(l.prev)); return ls.length ? `<tr><th colspan="3" style="text-align:start">${esc(tr(FS_SEC[s]))}</th></tr>` + ls.map(l => row(fsName(l), l.cur, l.prev)).join('') + row(tr('مجموع') + ' ' + tr(FS_SEC[s]), sum(ls, 'cur'), sum(ls, 'prev'), 'tot') : ''; }).join('');
      if (t === 'st') {
        const isl = ['rev', 'cogs', 'opex', 'oth', 'fin', 'tax'], gp = sum(sec('rev').concat(sec('cogs')), 'cur'), gpp = sum(sec('rev').concat(sec('cogs')), 'prev');
        const ocl = L.filter(l => l.oci);
        b.innerHTML = `${x.balanced ? '' : `<div class="note bad">${esc(tr('القائمة غير متوازنة: راجع ربط الحسابات'))}</div>`}
          <h2>${esc(tr('قائمة المركز المالي'))}</h2><div class="tw"><table>${th}${block(['ca', 'nca'])}${row(tr('مجموع الأصول'), sum(sec('ca').concat(sec('nca')), 'cur'), sum(sec('ca').concat(sec('nca')), 'prev'), 'tot')}
            ${block(['cl', 'ncl', 'eq'])}${row(tr('مجموع الخصوم وحقوق الملكية'), sum(['cl', 'ncl', 'eq'].flatMap(sec), 'cur'), sum(['cl', 'ncl', 'eq'].flatMap(sec), 'prev'), 'tot')}</table></div>
          <h2>${esc(tr('قائمة الربح أو الخسارة والدخل الشامل الآخر'))}</h2><div class="tw"><table>${th}${isl.map(s => sec(s).filter(l => n0(l.cur) || n0(l.prev)).map(l => row(fsName(l), l.cur, l.prev)).join('') + (s === 'cogs' ? row(tr('مجمل الربح'), gp, gpp, 'tot') : '')).join('')}
            ${row(tr('صافي ربح (خسارة) الفترة'), x.profit, x.profit_prev, 'tot')}${ocl.map(l => row(tr('الدخل الشامل الآخر') + ': ' + fsName(l), x.socie[l.code] ? x.socie[l.code].oci : 0, x.socie_prev[l.code] ? x.socie_prev[l.code].oci : 0)).join('')}
            ${row(tr('إجمالي الدخل الشامل'), n0(x.profit) + n0(x.oci), n0(x.profit_prev) + n0(x.oci_prev), 'tot')}</table></div>
          <h2>${esc(tr('قائمة التغيرات في حقوق الملكية'))}</h2>${[[x.socie, from, to], ...(cmpOn ? [[x.socie_prev, x.cmp_from, x.cmp_to]] : [])].map(([so, f0, t0]) => { const cs = sec('eq').filter(l => so[l.code] && (n0(so[l.code].open) || n0(so[l.code].close)));
            const r = (k, lab) => `<tr><td>${esc(tr(lab))}</td>${cs.map(l => `<td class="r">${fgNum(k === 'other' ? n0(so[l.code].close) - n0(so[l.code].open) - n0(so[l.code].profit) - n0(so[l.code].oci) : so[l.code][k])}</td>`).join('')}<td class="r"><b>${fgNum(cs.reduce((a, l) => a + (k === 'other' ? n0(so[l.code].close) - n0(so[l.code].open) - n0(so[l.code].profit) - n0(so[l.code].oci) : n0(so[l.code][k])), 0))}</b></td></tr>`;
            return `<p class="small muted num">${esc(f0)} → ${esc(t0)}</p><div class="tw"><table><tr><th></th>${cs.map(l => `<th class="r">${esc(fsName(l))}</th>`).join('')}<th class="r">${esc(tr('الإجمالي'))}</th></tr>
              ${r('open', 'الرصيد أول الفترة')}${r('profit', 'ربح الفترة')}${r('oci', 'الدخل الشامل الآخر')}${r('other', 'معاملات أخرى مع الملاك وتحويلات')}${r('close', 'الرصيد آخر الفترة')}</table></div>`; }).join('')}
          ${await depNote(to)}`;
        $('#fsxb', page).onclick = () => fsXbrl(x);
      } else {
        const notes = Object.assign({ basis: tr('أُعدت هذه القوائم وفق المعايير الدولية للتقارير المالية المعتمدة في المملكة العربية السعودية والمعايير والإصدارات الأخرى المعتمدة من الهيئة السعودية للمراجعين والمحاسبين، على أساس التكلفة التاريخية ما لم يُذكر خلاف ذلك، بالريال السعودي.'), policies: '' }, x.settings.notes || {});
        let n = 2;
        b.innerHTML = `<div class="card"><h2>1. ${esc(tr('أسس الإعداد'))}</h2><p>${esc(notes.basis)}</p>${notes.policies ? `<h2>2. ${esc(tr('السياسات المحاسبية الهامة'))}</h2><p style="white-space:pre-wrap">${esc(notes.policies)}</p>` : ''}
          ${can('coa') ? `<button class="btn sm" id="fsne">${esc(tr('تعديل نصوص الإيضاحات'))}</button>` : ''}</div>
          <div id="n24"></div>
          ${L.filter(l => l.accounts.length).map(l => `<div class="card"><h2>${notes.policies ? ++n : n++}. ${esc(fsName(l))}</h2><div class="tw"><table>${th}${l.accounts.map(a => row(a.code + ' · ' + a.name, a.cur, a.prev)).join('')}${row(tr('الإجمالي'), l.cur, l.prev, 'tot')}</table></div></div>`).join('')}`;
        fsNote24($('#n24', b), from, to, notes.policies ? ++n : n++).catch(e => showErr($('#n24', b), e));
        if ($('#fsne', b)) $('#fsne', b).onclick = () => modal(tr('نصوص الإيضاحات'), `${field('أسس الإعداد', `<textarea name="basis" rows="4">${esc(notes.basis)}</textarea>`, 'wide')}${field('السياسات المحاسبية الهامة', `<textarea name="policies" rows="8">${esc(notes.policies)}</textarea>`, 'wide')}`,
          { wide: true, onOk: async f => { await db.rpc('fin_settings_save', { p_company: S.cid, p_doc: { fs_notes: Object.assign({}, x.settings.notes || {}, { basis: f.basis, policies: f.policies }) } }); toast(tr('تم الحفظ')); route(); } });
      }
    }
    if (t === 'cf') {
      const [c, cp] = await Promise.all([db.rpc('cash_flow_indirect', { p_company: S.cid, p_from: from, p_to: to }), cmpOn ? db.rpc('cash_flow_indirect', { p_company: S.cid, p_from: fgYearAgo(from), p_to: fgYearAgo(to) }) : null]);
      const pick = (o, k, line) => o ? n0(((o[k] || []).find(r => r.line === line) || {}).amount) : 0, s = (o, k) => o ? (o[k] || []).reduce((a, r) => a + n0(r.amount), 0) : 0;
      const keys = k => [...new Set((c[k] || []).concat(cp ? cp[k] || [] : []).map(r => r.line))], nm = (k, line) => { const r = (c[k] || []).concat(cp ? cp[k] || [] : []).find(x => x.line === line); return (LANG === 'en' && r.name_en) || r.name; };
      const row = (lab, a, p, cls = '') => `<tr class="${cls}"><td>${cls ? '<b>' + esc(lab) + '</b>' : '&nbsp;&nbsp;' + esc(lab)}</td><td class="r">${fgNum(a)}</td>${cmpOn ? `<td class="r">${fgNum(p)}</td>` : ''}</tr>`;
      const op = o => o ? n0(o.profit) + n0(o.noncash) + s(o, 'provisions') + s(o, 'wc') : 0;
      b.innerHTML = `<div class="tw"><table><tr><th></th><th class="r">${esc(from)} → ${esc(to)}</th>${cmpOn ? `<th class="r">${esc(tr('السنة السابقة'))}</th>` : ''}</tr>
        <tr><th colspan="3" style="text-align:start">${esc(tr('الأنشطة التشغيلية'))}</th></tr>${row(tr('صافي ربح الفترة'), c.profit, cp && cp.profit)}
        ${row(tr('الإهلاك وهبوط القيمة وبنود غير نقدية أخرى'), c.noncash, cp && cp.noncash)}${keys('provisions').map(l => row(tr('التغير في') + ' ' + nm('provisions', l), pick(c, 'provisions', l), pick(cp, 'provisions', l))).join('')}
        ${keys('wc').map(l => row(tr('التغير في') + ' ' + nm('wc', l), pick(c, 'wc', l), pick(cp, 'wc', l))).join('')}${row(tr('صافي النقد من الأنشطة التشغيلية'), op(c), op(cp), 'tot')}
        <tr><th colspan="3" style="text-align:start">${esc(tr('الأنشطة الاستثمارية'))}</th></tr>${keys('investing').map(l => row(nm('investing', l), pick(c, 'investing', l), pick(cp, 'investing', l))).join('')}${row(tr('صافي النقد من الأنشطة الاستثمارية'), s(c, 'investing'), s(cp, 'investing'), 'tot')}
        <tr><th colspan="3" style="text-align:start">${esc(tr('الأنشطة التمويلية'))}</th></tr>${keys('financing').map(l => row(nm('financing', l), pick(c, 'financing', l), pick(cp, 'financing', l))).join('')}${row(tr('صافي النقد من الأنشطة التمويلية'), s(c, 'financing'), s(cp, 'financing'), 'tot')}
        ${row(tr('صافي التغير في النقدية'), n0(c.cash_close) - n0(c.cash_open), cp ? n0(cp.cash_close) - n0(cp.cash_open) : 0, 'tot')}${row(tr('النقدية أول الفترة'), c.cash_open, cp && cp.cash_open)}${row(tr('النقدية آخر الفترة'), c.cash_close, cp && cp.cash_close, 'tot')}</table></div>
        <p class="small muted">${esc(tr('الطريقة غير المباشرة (معيار المحاسبة الدولي رقم 7): يبدأ من صافي الربح ويضيف البنود غير النقدية والتغير في رأس المال العامل، ثم النقد المدفوع والمقبوض فعلا للأنشطة الاستثمارية والتمويلية حسب ربط الحسابات بالبنود.'))}</p>`;
    }
    if (t === 'map') {
      const m = await db.rpc('fs_map', { p_company: S.cid }), lm = {}; m.lines.forEach(l => lm[l.code] = l);
      b.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2 style="margin:0">${esc(tr('بنود القوائم'))}</h2>${can('coa') ? `<button class="btn sm" id="fsnl">${esc(tr('+ بند'))}</button>` : ''}</div>
          ${tbl([{ t: 'الرمز', h: l => `<span class="num">${esc(l.code)}</span>` }, { t: 'البند', h: l => esc(fsName(l)) }, { t: 'القسم', h: l => esc(tr(FS_SEC[l.section])) }, { t: 'التدفق النقدي', h: l => esc(tr({ cash: 'نقد', op: 'تشغيلي', inv: 'استثماري', fin: 'تمويلي', noncash: 'غير نقدي' }[l.cf])) }, { t: 'XBRL', h: l => `<span dir="ltr" class="small">${esc(l.xbrl || '')}</span>` }], m.lines, { onRow: can('coa') })}</div>
        <div class="card"><h2>${esc(tr('الحسابات وبنودها'))}</h2>${tbl([{ t: 'الحساب', h: a => `<span class="num">${esc(a.code)}</span> ${esc(a.name)}` }, { t: 'البند', h: a => esc(lm[a.line] ? fsName(lm[a.line]) : a.line) + (a.own ? '' : ` <span class="badge">${esc(tr('افتراضي'))}</span>`) }], m.accounts)}</div>`;
      const lineForm = l => modal(l ? tr('تعديل بند') : tr('بند جديد'), `<div class="fg">${field('الرمز (حروف إنجليزية كبيرة)', inp('code', l && l.code, 'dir="ltr" maxlength="24" required' + (l ? ' readonly' : '')))}${field('الاسم', inp('name', l && l.name, 'required'))}${enF('name_en', l && l.name_en)}
          ${field('القسم', `<select name="section">${Object.keys(FS_SEC).map(k => opt(k, tr(FS_SEC[k]), l && l.section)).join('')}</select>`)}${field('الترتيب', inp('sort', l ? l.sort : 500, 'type="number"'))}
          ${field('التدفق النقدي', `<select name="cf">${[['op', 'تشغيلي'], ['inv', 'استثماري'], ['fin', 'تمويلي'], ['noncash', 'غير نقدي'], ['cash', 'نقد']].map(([k, x]) => opt(k, tr(x), l ? l.cf : 'op')).join('')}</select>`)}
          ${field('عنصر تصنيف XBRL (للتحقق من منصة قوائم)', inp('xbrl', l && l.xbrl, 'dir="ltr"'), 'wide')}<label class="row"><input type="checkbox" name="oci"${l && l.oci ? ' checked' : ''}> ${esc(tr('احتياطي دخل شامل آخر'))}</label></div>`, {
        onOk: async f => { await db.rpc('fs_line_save', { p_company: S.cid, p_doc: { code: f.code.trim().toUpperCase(), name: f.name, name_en: blank(f.name_en), section: f.section, sort: +f.sort || 0, cf: f.cf, oci: !!f.oci, xbrl: blank(f.xbrl) } }); toast(tr('تم الحفظ')); route(); } });
      if ($('#fsnl', b)) $('#fsnl', b).onclick = () => lineForm(null);
      if (can('coa')) bindRows($$('.card', b)[0], m.lines, lineForm);
      if (can('coa')) bindRows($$('.card', b)[1], m.accounts, async a => { const acc = (await accounts()).find(x => x.code === a.code); if (acc) acctMeta(acc); });
    }
    if (t === 'grp') await fsGroupMap(b);
  } catch (e) { showErr(b, e); }
};
// an XBRL instance from the statements: each line with an element (taxonomy, namespace and schema entered by the company: to verify
// against the Qawaim platform's published taxonomy), contexts for the current and the comparative period
function fsXbrl(x) {
  const st = x.settings || {}, pre = st.xbrl_prefix || 'qw', ns = st.xbrl_ns, sch = st.xbrl_schema, id = (x.company.cr || '').replace(/\D/g, '');
  if (!ns || !sch) return toast(tr('أدخل نطاق التصنيف ورابط المخطط من منصة قوائم في إعدادات XBRL أولا'));
  const ls = x.lines.filter(l => l.xbrl && (n0(l.cur) || n0(l.prev))); if (!ls.length) return toast(tr('اربط البنود بعناصر التصنيف أولا'));
  const miss = x.lines.filter(l => !l.xbrl && (n0(l.cur) || n0(l.prev)));   // 0306: a line left out is said, not dropped silently
  if (miss.length) toast(tr('بنود بلا عنصر تصنيف لن تدخل الملف') + ': ' + miss.map(fsName).join('، '));
  const xe = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  const ctx = (k, a, b, inst) => `<xbrli:context id="${k}"><xbrli:entity><xbrli:identifier scheme="http://mc.gov.sa/cr">${xe(id)}</xbrli:identifier></xbrli:entity><xbrli:period>${inst ? `<xbrli:instant>${b}</xbrli:instant>` : `<xbrli:startDate>${a}</xbrli:startDate><xbrli:endDate>${b}</xbrli:endDate>`}</xbrli:period></xbrli:context>`;
  const fact = (l, v, c) => `<${pre}:${xe(l.xbrl)} contextRef="${c}${l.stmt === 'bs' ? 'I' : 'D'}" unitRef="SAR" decimals="2">${n0(v).toFixed(2)}</${pre}:${xe(l.xbrl)}>`;
  const xml = `<?xml version="1.0" encoding="UTF-8"?>\n<xbrli:xbrl xmlns:xbrli="http://www.xbrl.org/2003/instance" xmlns:link="http://www.xbrl.org/2003/linkbase" xmlns:xlink="http://www.w3.org/1999/xlink" xmlns:iso4217="http://www.xbrl.org/2003/iso4217" xmlns:${pre}="${xe(ns)}">
<link:schemaRef xlink:type="simple" xlink:href="${xe(sch)}"/>
${ctx('CD', x.from, x.to)}${ctx('CI', null, x.to, true)}${ctx('PD', x.cmp_from, x.cmp_to)}${ctx('PI', null, x.cmp_to, true)}
<xbrli:unit id="SAR"><xbrli:measure>iso4217:SAR</xbrli:measure></xbrli:unit>
${ls.map(l => fact(l, l.cur, 'C') + '\n' + fact(l, l.prev, 'P')).join('\n')}
</xbrli:xbrl>`;
  anSave(new Blob([xml], { type: 'application/xml' }), 'statements-' + x.to + '.xbrl');
}
/* ---------- IAS 34 condensed interim statements: the quarter and the year to date against the same periods last year; the balance
   sheet against the end of the last fiscal year (¶20); basic earnings per share when the number of shares is entered (¶11) ---------- */
async function fsInterim(b, q) {
  const fe = fyEndM(), at = q.get('at') || RPX.period('quarter', addDays(RPX.period('quarter', today(), fe)[0], -1), fe)[1], [qf, qt] = RPX.period('quarter', at, fe), ys = fyStart(qt), pye = addDays(ys, -1), back = fgYearAgo;
  const ends = [0, 1, 2, 3, 4, 5].reduce((a, i) => { a.push(i ? addDays(RPX.period('quarter', a[i - 1], fe)[0], -1) : RPX.period('quarter', today(), fe)[1]); return a; }, []);
  const st = (f0, t0, cf, ct) => db.rpc('fin_statements', { p_company: S.cid, p_from: f0, p_to: t0, p_cmp_from: cf, p_cmp_to: ct, p_branch: null });
  const lyq = RPX.period('quarter', back(qf), fe), lyT = lyq[1], lyS = fyStart(lyT);
  const xq = await st(qf, qt, lyq[0], lyT), xy = await st(ys, qt, lyS, lyT), xb = await st(ys, qt, fyStart(pye), pye);
  const [cf, cfp] = await Promise.all([db.rpc('cash_flow_indirect', { p_company: S.cid, p_from: ys, p_to: qt }), db.rpc('cash_flow_indirect', { p_company: S.cid, p_from: lyS, p_to: lyT })]);
  const notes = xq.settings.notes || {}, sh = n0(notes.shares), sec = (x, s) => x.lines.filter(l => l.section === s), sm = (ls, k) => ls.reduce((a, l) => a + n0(l[k]), 0), g = v => `<td class="r">${fgNum(v)}</td>`;
  const is = [['الإيرادات', ['rev']], ['تكلفة الإيرادات', ['cogs']], ['مجمل الربح', ['rev', 'cogs'], 1], ['المصروفات التشغيلية', ['opex']], ['إيرادات ومصروفات أخرى', ['oth']], ['التمويل', ['fin']], ['الربح قبل الزكاة والضريبة', ['rev', 'cogs', 'opex', 'oth', 'fin'], 1], ['الزكاة والضريبة', ['tax']]];
  const v = (x, ss, k) => ss.reduce((a, s) => a + sm(sec(x, s), k), 0), bold = (t, w) => w ? `<b>${esc(tr(t))}</b>` : esc(tr(t));
  const eq = (x, k) => { const o = x[k] || {}; return Object.keys(o).reduce((a, c) => { ['open', 'profit', 'oci', 'close'].forEach(z => a[z] += n0(o[c][z])); return a; }, { open: 0, profit: 0, oci: 0, close: 0 }); }, e1 = eq(xy, 'socie'), e0 = eq(xy, 'socie_prev');
  const fl = (o, k) => (o[k] || []).reduce((a, r) => a + n0(r.amount), 0), opn = o => n0(o.profit) + n0(o.noncash) + fl(o, 'provisions') + fl(o, 'wc');
  b.innerHTML = `<div class="row card" style="padding:12px;gap:6px;flex-wrap:wrap"><label style="margin:0">${esc(tr('الربع المنتهي في'))}</label><select id="inq" style="width:auto">${ends.map(d => opt(d, d, qt)).join('')}</select><button type="button" class="btn" id="inx">Excel</button><button type="button" class="btn" id="inp">${esc(tr('طباعة'))}</button></div>
    <div id="inb"><p class="small muted">${esc(tr('قوائم مالية أولية موجزة غير مراجعة (معيار المحاسبة الدولي 34): الربع والفترة منذ بداية السنة مقابل الفترتين نفسيهما من السنة السابقة، والمركز المالي مقابل نهاية آخر سنة مالية.'))}</p>
    <h2>${esc(tr('قائمة المركز المالي الأولية الموجزة'))}</h2><div class="tw"><table><tr><th></th><th class="r">${esc(fdate(qt))}</th><th class="r">${esc(fdate(pye))}</th></tr>
      ${[['ca', 'nca'], ['cl', 'ncl', 'eq']].map((ss, i) => ss.map(s => `<tr><td>${esc(tr(FS_SEC[s]))}</td>${g(sm(sec(xb, s), 'cur'))}${g(sm(sec(xb, s), 'prev'))}</tr>`).join('') + `<tr><td><b>${esc(tr(i ? 'مجموع الخصوم وحقوق الملكية' : 'مجموع الأصول'))}</b></td>${g(ss.reduce((a, s) => a + sm(sec(xb, s), 'cur'), 0))}${g(ss.reduce((a, s) => a + sm(sec(xb, s), 'prev'), 0))}</tr>`).join('')}</table></div>
    <h2>${esc(tr('قائمة الربح أو الخسارة والدخل الشامل الأولية الموجزة'))}</h2><div class="tw"><table><tr><th></th><th class="r">${esc(tr('الربع'))}<br><span class="num small">${qf} → ${qt}</span></th><th class="r">${esc(tr('الربع المقابل'))}<br><span class="num small">${lyq[0]} → ${lyT}</span></th><th class="r">${esc(tr('منذ بداية السنة'))}<br><span class="num small">${ys} → ${qt}</span></th><th class="r">${esc(tr('الفترة المقابلة'))}<br><span class="num small">${lyS} → ${lyT}</span></th></tr>
      ${is.map(([t, ss, w]) => `<tr><td>${bold(t, w)}</td>${g(v(xq, ss, 'cur'))}${g(v(xq, ss, 'prev'))}${g(v(xy, ss, 'cur'))}${g(v(xy, ss, 'prev'))}</tr>`).join('')}
      <tr><td>${bold('صافي ربح (خسارة) الفترة', 1)}</td>${g(xq.profit)}${g(xq.profit_prev)}${g(xy.profit)}${g(xy.profit_prev)}</tr><tr><td>${esc(tr('الدخل الشامل الآخر'))}</td>${g(xq.oci)}${g(xq.oci_prev)}${g(xy.oci)}${g(xy.oci_prev)}</tr>
      ${sh ? `<tr><td>${bold('ربحية السهم الأساسية (ريال)', 1)}</td>${[xq.profit, xq.profit_prev, xy.profit, xy.profit_prev].map(p => `<td class="r num">${(n0(p) / sh).toFixed(2)}</td>`).join('')}</tr>` : ''}</table></div>
    <h2>${esc(tr('قائمة التغيرات في حقوق الملكية الأولية الموجزة'))}</h2><div class="tw"><table><tr><th></th><th class="r">${esc(tr('منذ بداية السنة'))}</th><th class="r">${esc(tr('الفترة المقابلة'))}</th></tr>${[['open', 'الرصيد أول الفترة'], ['profit', 'ربح الفترة'], ['oci', 'الدخل الشامل الآخر']].map(([k, t]) => `<tr><td>${esc(tr(t))}</td>${g(e1[k])}${g(e0[k])}</tr>`).join('')}
      <tr><td>${esc(tr('معاملات أخرى مع الملاك وتحويلات'))}</td>${g(e1.close - e1.open - e1.profit - e1.oci)}${g(e0.close - e0.open - e0.profit - e0.oci)}</tr><tr><td>${bold('الرصيد آخر الفترة', 1)}</td>${g(e1.close)}${g(e0.close)}</tr></table></div>
    <h2>${esc(tr('قائمة التدفقات النقدية الأولية الموجزة'))}</h2><div class="tw"><table><tr><th></th><th class="r">${esc(tr('منذ بداية السنة'))}</th><th class="r">${esc(tr('الفترة المقابلة'))}</th></tr>${[['الأنشطة التشغيلية', opn], ['الأنشطة الاستثمارية', o => fl(o, 'investing')], ['الأنشطة التمويلية', o => fl(o, 'financing')], ['النقدية أول الفترة', o => o.cash_open], ['النقدية آخر الفترة', o => o.cash_close]].map(([t, h]) => `<tr><td>${esc(tr(t))}</td>${g(h(cf))}${g(h(cfp))}</tr>`).join('')}</table></div>
    <h2>${esc(tr('إيضاحات مختارة'))}</h2><p style="white-space:pre-wrap">${esc(notes.interim || tr('طُبقت السياسات المحاسبية وطرق الاحتساب نفسها المتبعة في آخر قوائم سنوية. لا أحداث أو معاملات جوهرية خلال الفترة غير ما ظهر في القوائم.'))}</p>${await depNote(qt)}</div>
    ${can('coa') && has('owner', 'admin', 'finance') ? `<button type="button" class="btn sm" id="ine">${esc(tr('نص الإيضاحات وعدد الأسهم'))}</button>` : ''}`;
  $('#inq', b).onchange = e => location.hash = '#/fs?' + qs({ t: 'int', at: e.target.value });
  $('#inx', b).onclick = () => tablesXlsx($('#inb', b), tr('القوائم الأولية') + ' ' + qt); $('#inp', b).onclick = () => printBlock($('#inb', b), tr('القوائم المالية الأولية الموجزة') + ' · ' + qt);
  if ($('#ine', b)) $('#ine', b).onclick = () => modal(tr('القوائم الأولية'), `${field('إيضاحات الفترة: الموسمية، البنود غير المعتادة، القطاعات، الأحداث اللاحقة', `<textarea name="i" rows="6">${esc(notes.interim || '')}</textarea>`, 'wide')}${field('المتوسط المرجح لعدد الأسهم (فارغ = بلا ربحية سهم)', inp('s', sh || '', 'type="number" min="0" step="1"'))}`,
    { wide: true, onOk: async f => { await db.rpc('fin_settings_save', { p_company: S.cid, p_doc: { fs_notes: Object.assign({}, notes, { interim: f.i, shares: +f.s || null }) } }); toast(tr('تم الحفظ')); route(); } });
}
/* ---------- IAS 24 note: transactions and balances with related parties (¶18) and key management pay in total (¶17) ---------- */
async function fsNote24(b, from, to, n) {
  const x = await db.rpc('ias24_note', { p_company: S.cid, p_from: from, p_to: to }), ed = has('owner', 'admin', 'finance');
  b.innerHTML = `<div class="card"><h2>${n}. ${esc(tr('الأطراف ذات العلاقة'))} <span class="small muted">(${esc(tr('معيار المحاسبة الدولي 24'))})</span></h2>
    ${tbl([{ t: 'الطرف', h: p => `<span data-nt>${esc((LANG === 'en' && p.name_en) || p.name)}</span>` }, { t: 'العلاقة', h: p => esc(p.relation || '—') }, { t: 'مبيعات', r: 1, h: p => money(p.sales) }, { t: 'مشتريات', r: 1, h: p => money(p.purchases) }, { t: 'معاملات أخرى', r: 1, h: p => money(p.other) }, { t: 'مستحق منه', r: 1, h: p => money(p.due_from) }, { t: 'مستحق له', r: 1, h: p => money(p.due_to) }], x.parties, { empty: 'لا توجد أطراف ذات علاقة مسجلة', page: false, search: false })}
    ${x.kmp_n == null ? '' : `<p>${esc(tr('مزايا كبار موظفي الإدارة'))} (<span class="num">${x.kmp_n}</span>): ${esc(tr('مزايا قصيرة الأجل'))} <b class="num">${money(x.kmp_short)}</b> · ${esc(tr('حصة المنشأة في التأمينات'))} <b class="num">${money(x.kmp_gosi)}</b></p>`}
    ${ed ? `<button type="button" class="btn sm" id="n24k">${esc(tr('تحديد كبار موظفي الإدارة'))}</button>` : ''}</div>`;
  if ($('#n24k', b)) $('#n24k', b).onclick = async () => { const em = Object.values(await employeesMap()).filter(e => !e.end_date), on = new Set(x.kmp || []);
    const d = modal(tr('كبار موظفي الإدارة'), `<p class="small muted">${esc(tr('من يخططون أنشطة المنشأة ويوجهونها، ومنهم أعضاء مجلس الإدارة. تظهر رواتبهم مجموعا واحدا بلا أسماء.'))}</p><div style="max-height:50vh;overflow:auto">${em.map(e => `<label class="row small" style="gap:6px"><input type="checkbox" data-km="${e.id}" style="width:auto"${on.has(e.id) ? ' checked' : ''}> <span data-nt>${esc(e.full_name)}</span> <span class="muted">${esc(e.job_title || '')}</span></label>`).join('')}</div>`,
      { onOk: async () => { await db.rpc('kmp_set', { p_company: S.cid, p_emps: $$('[data-km]:checked', d).map(i => i.dataset.km) }); toast(tr('تم الحفظ')); route(); } }); };
}
async function fsGroupMap(b) {
  const g = await db.rpc('my_group').catch(() => null);
  if (!g) { b.innerHTML = `<div class="note">${esc(tr('دليل المجموعة لمالك المجموعة فقط'))}</div>`; return; }
  const asOf = today(), cos = g.companies.filter(c => c.member);
  const [tb, maps] = await Promise.all([db.rpc('group_tb_mapped', { p_group: g.id, p_as_of: asOf }).catch(e => { b.insertAdjacentHTML('afterbegin', `<div class="err">${esc(e.message)}</div>`); return []; }),
    db.get('group_coa_map', { group_id: 'eq.' + g.id }).catch(() => [])]);
  const accs = {}; for (const c of cos) accs[c.id] = await db.get('accounts', { company_id: 'eq.' + c.id, is_header: 'eq.false', order: 'code', select: 'code,name' }).catch(() => []);
  const mp = {}; maps.forEach(m => mp[m.company_id + ':' + m.account_code] = m.group_code);
  b.innerHTML = `<div class="card"><h2>${esc(tr('ربط حسابات كل شركة بدليل المجموعة'))}</h2><p class="small muted">${esc(tr('الربط يعمل في قائمة الدخل والمركز المالي وميزان المراجعة الموحدة. الحساب الذي لا يُربط يدخل التوحيد برقمه نفسه. اربط حسابات الشركة التي تستخدم دليلا مختلفا برموز دليل المجموعة.'))}</p>
      ${cos.map(c => `<details><summary><b>${esc(c.name)}</b></summary>${tbl([{ t: 'الحساب', h: a => `<span class="num">${esc(a.code)}</span> ${esc(a.name)}` }, { t: 'رمز المجموعة', h: a => `<input data-gm="${c.id}:${a.code}" value="${esc(mp[c.id + ':' + a.code] || '')}" dir="ltr" maxlength="10" style="max-width:120px" aria-label="${esc(tr('رمز المجموعة'))}">` }], accs[c.id], { page: false, search: false })}</details>`).join('')}
      <button class="btn pri" id="gms" style="margin-top:8px">${esc(tr('حفظ الربط'))}</button></div>
    <div class="card"><h2>${esc(tr('ميزان المراجعة الموحد على دليل المجموعة'))} <span class="num small">${esc(asOf)}</span></h2>${tbl([{ t: 'الرمز', h: r => `<span class="num">${esc(r.code)}</span>` }, { t: 'الحساب', k: 'name' }, { t: 'مدين', r: 1, h: r => n0(r.debit) ? money(r.debit) : '' }, { t: 'دائن', r: 1, h: r => n0(r.credit) ? money(r.credit) : '' }], tb || [])}</div>`;
  $('#gms', b).onclick = () => busy($('#gms', b), async () => { const rows = $$('[data-gm]', b).filter(i => (i.value.trim() || '') !== (mp[i.dataset.gm] || '')).map(i => { const [company, code] = i.dataset.gm.split(':'); return { company, code, group_code: i.value.trim() || null }; });
    try { await db.rpc('group_map_set', { p_group: g.id, p_rows: rows }); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } });
}

/* ---------- end-of-service provision (IAS 19) ---------- */
VIEWS['#/eosprov'] = async (page, arg, q) => {
  if (!(can('je') || has('owner', 'admin', 'finance'))) return fgDeny(page);
  const d = q.get('d') || lastMonthEnd(), mgr = has('owner', 'admin', 'finance');
  const [runs, emps] = await Promise.all([db.get('eos_runs', { company_id: 'eq.' + S.cid, order: 'as_of.desc', limit: 24 }).catch(() => []), employeesMap().catch(() => ({}))]);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مخصص مكافأة نهاية الخدمة'))}</h1><div class="muted small">${esc(tr('المكافأة نفسها يحسبها نظام الموارد البشرية (المادتان 84 و85 من نظام العمل) على آخر أجر، والقيد يجعل الحساب 2500 مساويا للالتزام في كل فرع (معيار المحاسبة الدولي رقم 19).'))}</div></div></div>
    <div class="card"><div class="row" style="gap:8px;flex-wrap:wrap"><label style="margin:0">${esc(tr('حتى تاريخ'))}</label><input type="date" id="eod" value="${d}" max="${today()}" style="width:auto"><button class="btn" id="eop">${esc(tr('معاينة'))}</button>
      <button class="btn pri" id="eog" disabled>${esc(tr('ترحيل المخصص'))}</button>${mgr ? `<button class="btn" id="eos">${esc(tr('أساس القياس والافتراضات'))}</button>` : ''}</div><div id="eov" style="margin-top:10px"></div></div>
    ${runs.length ? `<div class="card"><h2>${esc(tr('عمليات سابقة'))}</h2>${tbl([{ t: 'التاريخ', h: r => fdate(r.as_of) }, { t: 'الأساس', h: r => esc(tr(EOS_B[r.basis] || r.basis)) }, { t: 'الالتزام', r: 1, h: r => money(r.required) }, { t: 'الربح أو الخسارة', r: 1, h: r => money(r.pnl) }, { t: 'الدخل الشامل الآخر', r: 1, h: r => money(r.oci) }], runs)}</div>` : ''}`;
  const show = async () => { try { const x = await db.rpc('eos_provision_preview', { p_company: S.cid, p_as_of: $('#eod', page).value });
    $('#eov', page).innerHTML = `<p>${esc(tr('الأساس'))}: <b>${esc(tr(EOS_B[x.basis]))}</b> · ${esc(tr('الالتزام'))} <b class="num">${money(x.required)}</b> · ${esc(tr('المسجل'))} <span class="num">${money(x.booked)}</span> · ${esc(tr('التسوية'))} <b class="num">${money(x.adjust)}</b>
        ${x.basis !== 'statutory' ? `<br>${esc(tr('تكلفة الخدمة'))} <span class="num">${money(x.service_cost)}</span> · ${esc(tr('تكلفة الفائدة'))} <span class="num">${money(x.interest_cost)}</span> · ${esc(tr('إعادة القياس في الدخل الشامل الآخر'))} <span class="num">${money(x.oci)}</span>` : ''}</p>
      ${x.basis === 'puc' ? `<p class="note small">${esc(tr('تقدير مبسط بطريقة وحدة الائتمان المتوقعة على افتراضات المنشأة. للشركات الكبيرة يُعتمد تقرير خبير اكتواري (أساس «تقرير الخبير الاكتواري»).'))}</p>` : ''}
      ${tbl([{ t: 'الموظف', h: r => esc(r.name) }, { t: 'تاريخ المباشرة', h: r => fdate(r.hire) }, { t: 'سنوات الخدمة', r: 1, h: r => `<span class="num">${n0(r.years).toFixed(2)}</span>` }, { t: 'الأجر', r: 1, h: r => money(r.wage) }, { t: 'المستحق نظاما', r: 1, h: r => money(r.vested) }, { t: 'الالتزام', r: 1, h: r => money(r.dbo) }], x.rows, { empty: 'لا يوجد موظفون' })}`;
    $('#eog', page).disabled = !n0(x.adjust); } catch (e) { showErr($('#eov', page), e); } };
  $('#eop', page).onclick = show;
  $('#eog', page).onclick = () => busy($('#eog', page), async () => { try { await db.rpc('eos_provision_post', { p_company: S.cid, p_as_of: $('#eod', page).value }); toast(tr('رُحّل المخصص')); route(); } catch (e) { toast(e.message); } });
  if ($('#eos', page)) $('#eos', page).onclick = async () => { const [s] = await db.get('fin_settings', { company_id: 'eq.' + S.cid }).catch(() => []); const v = s || {};
    modal(tr('أساس قياس مكافأة نهاية الخدمة'), `<div class="fg">${field('الأساس', `<select name="b">${Object.keys(EOS_B).map(k => opt(k, tr(EOS_B[k]), v.eos_basis || 'statutory')).join('')}</select>`, 'wide')}
        ${field('سبب الانتهاء المفترض', `<select name="r">${opt('employer', tr('إنهاء من صاحب العمل (المكافأة كاملة)'), v.eos_reason)}${opt('resign', tr('استقالة (حسب المادة 85)'), v.eos_reason)}</select>`, 'wide')}
        ${field('معدل الخصم %', inp('dr', v.eos_discount_pct, 'type="number" step="0.01" min="0" max="30"'))}${field('زيادة الرواتب السنوية %', inp('g', v.eos_growth_pct, 'type="number" step="0.01" min="0" max="30"'))}
        ${field('معدل دوران الموظفين %', inp('tu', v.eos_turnover_pct, 'type="number" step="0.01" min="0" max="100"'))}${field('سن التقاعد', inp('ra', v.eos_retire_age || 60, 'type="number" min="50" max="75"'))}
        ${field('التزام المنافع من تقرير الخبير', inp('ad', v.eos_actuary_dbo, 'type="number" step="0.01" min="0"'))}${field('تاريخ تقرير الخبير', `<input type="date" name="adt" value="${v.eos_actuary_date || ''}">`)}</div>
        <p class="small muted">${esc(tr('الافتراضات قرار المنشأة ومسؤوليتها؛ سن التقاعد للتحقق من نظام التأمينات الاجتماعية الساري على موظفيك.'))}</p>`, {
      onOk: async f => { await db.rpc('fin_settings_save', { p_company: S.cid, p_doc: { eos_basis: f.b, eos_reason: f.r, eos_discount_pct: f.dr, eos_growth_pct: f.g, eos_turnover_pct: f.tu, eos_retire_age: f.ra, eos_actuary_dbo: f.ad, eos_actuary_date: f.adt } }); toast(tr('تم الحفظ')); route(); } }); };
  show();
};
const EOS_B = { statutory: 'المستحق نظاما في تاريخ القوائم', puc: 'وحدة الائتمان المتوقعة (افتراضات المنشأة)', actuary: 'تقرير الخبير الاكتواري' };

/* ---------- sub-ledger reconciliation ---------- */
VIEWS['#/subledger'] = async (page, arg, q) => {
  if (!can('reports')) return fgDeny(page);
  const d = q.get('d') || today();
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('تسوية الأستاذ المساعد'))}</h1><div class="muted small">${esc(tr('رصيد الأستاذ العام لحسابات الرقابة مقابل مجموع أرصدة العملاء والموردين وقيمة المخزون. أي فرق سببه قيد يدوي أو حركة بنكية على حساب رقابة.'))}</div></div>
    <div class="row"><input type="date" id="sld" value="${d}" max="${today()}" style="width:auto"><button class="btn" id="slg">${esc(tr('عرض'))}</button></div></div><div id="slb"></div>`;
  $('#slg', page).onclick = () => location.hash = '#/subledger?d=' + $('#sld', page).value;
  try { const x = await db.rpc('subledger_recon', { p_company: S.cid, p_as_of: d }), nm = { ar: 'العملاء (ذمم مدينة)', ap: 'الموردون (ذمم دائنة)', inv: 'المخزون' };
    const off = Object.values(x.protected).some(v => !v);
    $('#slb', page).innerHTML = `${off ? `<div class="note">${esc(tr('حسابات الرقابة غير محمية: يمكن القيد عليها يدويا فتختلف عن مستنداتها.'))} ${can('coa') ? `<button class="btn sm pri" id="slp">${esc(tr('حماية حسابات الرقابة'))}</button>` : ''}</div>` : `<div class="note ok small">${esc(tr('حسابات الرقابة محمية من القيد اليدوي'))}</div>`}
      ${tbl([{ t: 'الحساب', h: r => `<span class="num">${esc(r.account)}</span> ${esc(tr(nm[r.k]))}` }, { t: 'الأستاذ العام', r: 1, h: r => money(r.gl) }, { t: 'الأستاذ المساعد', r: 1, h: r => money(r.sub) }, { t: 'الفرق', r: 1, h: r => `<b class="${Math.abs(n0(r.diff)) < 0.01 ? 'ok' : 'bad'}">${money(r.diff)}</b>` },
        { t: 'قيود يدوية وبنكية', r: 1, h: r => `<span class="num">${n0(x.manual[r.account])}</span>` }], x.rows)}
      <p class="small muted">${esc(tr('المخزون: قيمة حركات المخزون حتى التاريخ مقابل الحساب 1300.'))}</p>`;
    if ($('#slp', page)) $('#slp', page).onclick = async () => { await db.rpc('control_accounts_protect', { p_company: S.cid, p_on: true }); toast(tr('تم')); route(); };
  } catch (e) { showErr($('#slb', page), e); }
};

/* ---------- asset operations: categories, construction in progress, counts, labels, settings; actions on one asset ---------- */
VIEWS['#/assetops'] = async (page, arg, q) => {
  if (!(can('je') || can('reports'))) return fgDeny(page);
  const t = q.get('t') || 'cat', ed = can('je');
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('عمليات الأصول'))}</h1></div></div>${fgSeg([['cat', 'فئات الأصول'], ['cwip', 'المشروعات تحت التنفيذ'], ['count', 'جرد الأصول'], ['labels', 'ملصقات الأصول'], ['log', 'سجل العمليات'], ['set', 'سياسة الإهلاك']], t, '#/assetops')}<div id="aob"></div>`;
  const b = $('#aob', page), acc = await accounts();
  try {
    if (t === 'cat') { const cats = await db.get('asset_categories', { company_id: 'eq.' + S.cid, order: 'name' });
      b.innerHTML = `${ed ? `<button class="btn pri" id="acn">${esc(tr('+ فئة'))}</button>` : ''}${tbl([{ t: 'الفئة', h: c => esc(c.name) }, { t: 'العمر (أشهر)', r: 1, h: c => `<span class="num">${c.life_months}</span>` }, { t: 'طريقة الإهلاك', h: c => esc(tr(DEP_M[c.method])) }, { t: 'الحسابات', h: c => `<span class="num small">${esc(c.asset_account + ' / ' + c.accum_account + ' / ' + c.expense_account)}</span>` }, { t: 'مجموعة الإهلاك الضريبي', h: c => c.tax_group ? `<span class="num">${c.tax_group}</span>` : '—' }], cats, { onRow: ed, empty: 'لا توجد فئات' })}`;
      const form = c => modal(c ? tr('تعديل فئة') : tr('فئة جديدة'), `<div class="fg">${field('الاسم', inp('name', c && c.name, 'required'))}${enF('name_en', c && c.name_en)}${field('العمر الإنتاجي (أشهر)', inp('life', c ? c.life_months : 60, 'type="number" min="1" max="600"'))}
          ${field('طريقة الإهلاك', `<select name="m">${Object.keys(DEP_M).map(k => opt(k, tr(DEP_M[k]), c && c.method)).join('')}</select>`)}${field('معامل القسط المتناقص', inp('f', c ? c.db_factor : 2, 'type="number" step="0.1" min="1" max="3"'))}${field('القيمة المتبقية %', inp('sp', c ? c.salvage_pct : 0, 'type="number" step="0.1" min="0" max="90"'))}
          ${field('حساب الأصل', `<select name="aa">${accOpts(acc, a => a.code === '1700' || a.parent_code === '1700', c ? c.asset_account : '1700')}</select>`)}${field('مجمع الإهلاك', `<select name="ac">${accOpts(acc, a => a.type === 'asset', c ? c.accum_account : '1790')}</select>`)}
          ${field('مصروف الإهلاك', `<select name="ea">${accOpts(acc, a => a.type === 'exp', c ? c.expense_account : '5700')}</select>`)}${field('مجموعة الإهلاك الضريبي (1–9)', inp('tg', c && c.tax_group, 'type="number" min="1" max="9"'))}</div>`, {
        onOk: async f => { await db.rpc('asset_category_save', { p_company: S.cid, p_doc: { id: c ? c.id : null, name: f.name, name_en: blank(f.name_en), life_months: +f.life, method: f.m, db_factor: +f.f, salvage_pct: +f.sp || 0, asset_account: f.aa, accum_account: f.ac, expense_account: f.ea, tax_group: blank(f.tg) } }); toast(tr('تم الحفظ')); route(); } });
      if ($('#acn', b)) $('#acn', b).onclick = () => form(null); if (ed) bindRows(b, cats, form); }
    if (t === 'cwip') { const [ps, ccs, cats] = await Promise.all([db.rpc('cwip_list', { p_company: S.cid }), ccList(), db.get('asset_categories', { company_id: 'eq.' + S.cid, order: 'name' })]);
      b.innerHTML = `<p class="small muted">${esc(tr('تُجمع تكاليف المشروع على الحساب 1780 مقابل موازنته الرأسمالية، ثم يُرسمل أصلا واحدا عند جاهزيته للاستخدام.'))}</p>${ed ? `<button class="btn pri" id="cwn">${esc(tr('+ مشروع'))}</button>` : ''}
        ${tbl([{ t: 'الرقم', h: p => `<span class="num">${esc(p.no)}</span>` }, { t: 'المشروع', h: p => esc(p.name) }, { t: 'الموازنة', r: 1, h: p => p.budget == null ? '—' : money(p.budget) }, { t: 'المصروف', r: 1, h: p => money(p.spent) },
          { t: 'المتبقي', r: 1, h: p => p.budget == null ? '—' : `<span class="${n0(p.budget) - n0(p.spent) < 0 ? 'bad' : ''}">${money(n0(p.budget) - n0(p.spent))}</span>` }, { t: 'الحالة', h: p => esc(tr({ open: 'مفتوح', capitalised: 'مرسمل', cancelled: 'ملغى' }[p.status])) }], ps, { onRow: true, empty: 'لا توجد مشروعات' })}`;
      if ($('#cwn', b)) $('#cwn', b).onclick = () => modal(tr('مشروع رأسمالي'), `<div class="fg">${field('الاسم', inp('name', '', 'required'), 'wide')}${field('الموازنة الرأسمالية', inp('bud', '', 'type="number" step="0.01" min="0"'))}${field('مركز التكلفة', `<select name="cc"><option value="">—</option>${ccs.map(c => opt(c.id, ccName(c))).join('')}</select>`)}</div>`,
        { onOk: async f => { await db.rpc('cwip_save', { p_company: S.cid, p_doc: { name: f.name, budget: blank(f.bud), cc: blank(f.cc) } }); toast(tr('تم الحفظ')); route(); } });
      bindRows(b, ps, p => { const d = modal(p.no + ' · ' + p.name, `${tbl([{ t: 'التاريخ', h: c => fdate(c.date) }, { t: 'البيان', h: c => esc(c.memo || '') }, { t: 'المبلغ', r: 1, h: c => money(c.amount) }], p.costs, { empty: 'لا توجد تكاليف', page: false, search: false })}<div id="cwf"></div>
          ${ed && p.status === 'open' ? `<div class="row" style="margin-top:10px;gap:6px"><button type="button" class="btn sm" id="cwa">${esc(tr('+ تكلفة'))}</button><button type="button" class="btn sm" id="cwb">${esc(tr('+ من سطر فاتورة مورد'))}</button><button type="button" class="btn sm pri" id="cwc">${esc(tr('رسملة'))}</button></div>` : ''}`, { wide: true });
        finFiles($('#cwf', d), 'cwip', p.id, 'finance', ed);
        if ($('#cwa', d)) $('#cwa', d).onclick = () => { d.close(); modal(tr('تكلفة على المشروع'), `<div class="fg">${field('التاريخ', `<input type="date" name="d" value="${today()}" max="${today()}">`)}${field('المبلغ', inp('a', '', 'type="number" step="0.01" min="0.01" required'))}
            ${field('الحساب الدائن', `<select name="ac">${accOpts(acc, a => !a.control && a.code !== '1780', '1120')}</select>`)}${field('البيان', inp('m'))}</div>`, { onOk: async f => { await db.rpc('cwip_add_cost', { p_project: p.id, p_doc: { date: f.d, amount: +f.a, account: f.ac, memo: f.m } }); toast(tr('تم')); route(); } }); };
        if ($('#cwb', d)) $('#cwb', d).onclick = () => { d.close(); billLinePick(async l => { await db.rpc('cwip_add_cost', { p_project: p.id, p_doc: { bill_line: l.id } }); toast(tr('تم')); route(); }); };
        if ($('#cwc', d)) $('#cwc', d).onclick = () => { d.close(); modal(tr('رسملة المشروع أصلا ثابتا'), `<p>${esc(tr('التكلفة'))} <b class="num">${money(p.spent)}</b></p><div class="fg">${field('اسم الأصل', inp('n', p.name))}${field('الفئة', `<select name="c"><option value="">—</option>${cats.map(c => opt(c.id, c.name)).join('')}</select>`)}
            ${field('العمر الإنتاجي (أشهر)', inp('l', 60, 'type="number" min="1" max="600"'))}${field('تاريخ الجاهزية للاستخدام', `<input type="date" name="d" value="${today()}" max="${today()}">`)}</div>`, { ok: 'رسملة', onOk: async f => { await db.rpc('cwip_capitalise', { p_project: p.id, p_date: f.d, p_doc: { name: f.n, category: blank(f.c), life_months: +f.l } }); toast(tr('تمت الرسملة')); route(); } }); };
      }); }
    if (t === 'count') { const cs = await db.get('asset_counts', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 30 });
      b.innerHTML = `${ed ? `<button class="btn pri" id="ctn">${esc(tr('+ جرد جديد'))}</button>` : ''}${tbl([{ t: 'الرقم', h: c => `<span class="num">${esc(c.no)}</span>` }, { t: 'التاريخ', h: c => fdate(c.date) }, { t: 'العنوان', h: c => esc(c.title || '') }, { t: 'الحالة', h: c => c.status === 'open' ? `<span class="badge wait">${esc(tr('مفتوح'))}</span>` : `<span class="badge ok">${esc(tr('مغلق'))}</span>` }], cs, { onRow: true, empty: 'لا يوجد جرد' })}`;
      if ($('#ctn', b)) $('#ctn', b).onclick = async () => { const id = await db.rpc('asset_count_open', { p_company: S.cid, p_doc: { title: tr('جرد الأصول') + ' ' + today() } }); assetCountView(id); };
      bindRows(b, cs, c => assetCountView(c.id)); }
    if (t === 'labels') { const fa = await db.get('fixed_assets', { company_id: 'eq.' + S.cid, status: 'eq.active', order: 'code', select: 'id,code,name,location' });
      b.innerHTML = `<button class="btn pri" id="lbp">${esc(tr('طباعة الملصقات'))}</button><div id="lbs" class="lbgrid" style="display:grid;grid-template-columns:repeat(auto-fill,minmax(170px,1fr));gap:8px;margin-top:10px">${fa.map(a => `<div class="card" style="text-align:center;padding:8px;break-inside:avoid">${QR.svg(QR.encode(location.origin + location.pathname + '#/a/' + a.code))}<div class="num"><b>${esc(a.code)}</b></div><div class="small">${esc(a.name)}</div></div>`).join('') || esc(tr('لا توجد أصول'))}</div>`;
      $('#lbp', b).onclick = () => printBlock($('#lbs', b), tr('ملصقات الأصول')); }
    if (t === 'log') { const [ev, fa] = await Promise.all([db.get('asset_events', { company_id: 'eq.' + S.cid, order: 'id.desc', limit: 300 }), db.get('fixed_assets', { company_id: 'eq.' + S.cid, select: 'id,code,name' })]); const am = {}; fa.forEach(a => am[a.id] = a);
      b.innerHTML = tbl([{ t: 'التاريخ', h: e => fdate(e.date) }, { t: 'الأصل', h: e => am[e.asset_id] ? `<span class="num">${esc(am[e.asset_id].code)}</span> ${esc(am[e.asset_id].name)}` : '—' }, { t: 'العملية', h: e => esc(tr(AEV[e.kind] || e.kind)) }, { t: 'المبلغ', r: 1, h: e => e.amount == null ? '' : money(e.amount) }, { t: 'السبب', h: e => esc(e.reason || '') }], ev, { empty: 'لا توجد عمليات' }); }
    if (t === 'set') { const [s] = await db.get('fin_settings', { company_id: 'eq.' + S.cid }).catch(() => []), v = s || {}, mgr = has('owner', 'admin', 'finance');
      b.innerHTML = `<div class="card"><div class="fg">${field('إهلاك شهر الاقتناء', `<select id="sdf"${mgr ? '' : ' disabled'}>${[['full', 'شهر كامل'], ['half', 'نصف شهر'], ['days', 'بعدد الأيام'], ['next', 'يبدأ من الشهر التالي']].map(([k, x]) => opt(k, tr(x), v.dep_first || 'full')).join('')}</select>`)}
        ${field('نموذج القياس بعد الاعتراف', `<select id="sam"${mgr ? '' : ' disabled'}>${opt('cost', tr('نموذج التكلفة'), v.asset_model)}${opt('revaluation', tr('نموذج إعادة التقييم'), v.asset_model)}</select>`)}</div>
        <p class="small muted">${esc(tr('نموذج إعادة التقييم يحتاج قيمة عادلة من مقيّم معتمد ويُطبق على فئة الأصول كلها (معيار المحاسبة الدولي رقم 16، الفقرتان 29 و36). قرار المالك مع مدققه.'))}</p>${mgr ? `<button class="btn pri" id="sds">${esc(tr('حفظ'))}</button>` : ''}</div>`;
      if ($('#sds', b)) $('#sds', b).onclick = async () => { await db.rpc('fin_settings_save', { p_company: S.cid, p_doc: { dep_first: $('#sdf', b).value, asset_model: $('#sam', b).value } }); toast(tr('تم الحفظ')); }; }
  } catch (e) { showErr(b, e); }
};
const DEP_M = { sl: 'القسط الثابت', db: 'القسط المتناقص', units: 'وحدات الإنتاج' };
const AEV = { addition: 'إضافة وتحسين', partial: 'استبعاد جزئي', impair: 'هبوط القيمة', reversal: 'رد هبوط القيمة', revalue: 'إعادة تقييم', life: 'تغيير العمر الإنتاجي', method: 'تغيير طريقة الإهلاك', transfer: 'نقل', capitalise: 'رسملة مشروع', from_bill: 'من فاتورة مورد' };
// pick a posted purchase bill line (last 90 days) for capitalisation
async function billLinePick(onPick) {
  const bills = await db.get('purchase_bills', { company_id: 'eq.' + S.cid, status: 'eq.posted', date: 'gte.' + CPM.addD(today(), -365), select: 'id,no,supplier_ref,date', order: 'date.desc', limit: 100 });
  const lines = bills.length ? await db.get('purchase_bill_lines', { bill_id: 'in.(' + bills.map(x => x.id).join(',') + ')', select: 'id,bill_id,account_code,amount', order: 'id' }) : [], bm = {}; bills.forEach(x => bm[x.id] = x);
  const d = modal(tr('اختر سطر فاتورة المورد'), tbl([{ t: 'الفاتورة', h: l => `<span class="num">${esc(bm[l.bill_id].no)}</span> ${esc(bm[l.bill_id].supplier_ref || '')}` }, { t: 'التاريخ', h: l => fdate(bm[l.bill_id].date) }, { t: 'الحساب', h: l => `<span class="num">${esc(l.account_code || '')}</span>` }, { t: 'المبلغ', r: 1, h: l => money(l.amount) }], lines, { onRow: true, empty: 'لا توجد فواتير' }), { wide: true });
  bindRows(d, lines, async l => { try { await onPick(l); d.close(); } catch (e) { toast(e.message); } });
}
async function assetCountView(id) {
  const x = await db.rpc('asset_count_result', { p_count: id, p_close: false }), open = x.status === 'open' && can('je'), st = { found: 'موجود', moved: 'في موقع آخر', missing: 'غير موجود' };
  const d = modal(tr('جرد الأصول') + ' ' + x.no, `${open ? `<div class="row" style="gap:6px;flex-wrap:wrap"><input id="acs" placeholder="${esc(tr('امسح الملصق أو اكتب رمز الأصل'))}" dir="ltr" style="max-width:220px"><input id="acl" placeholder="${esc(tr('الموقع'))}" style="max-width:160px">
      <select id="acc" style="width:auto">${[['good', 'سليم'], ['damaged', 'تالف'], ['idle', 'غير مستخدم']].map(([k, v]) => opt(k, tr(v))).join('')}</select><button type="button" class="btn" id="acb">${esc(tr('تسجيل'))}</button>${'BarcodeDetector' in window || typeof QRREAD !== 'undefined' ? `<label class="btn" style="margin:0">📷 ${esc(tr('تصوير الملصق'))}<input type="file" accept="image/*" capture="environment" hidden id="acq"></label>` : ''}</div>` : ''}
    <p class="small">${Object.keys(st).map(k => `${esc(tr(st[k]))}: <b class="num">${x.rows.filter(r => r.state === k).length}</b>`).join(' · ')}${x.unknown.length ? ` · ${esc(tr('ملصقات غير معروفة'))}: <span class="num">${esc(x.unknown.join('، '))}</span>` : ''}</p>
    ${tbl([{ t: 'الأصل', h: r => `<span class="num">${esc(r.code)}</span> ${esc(r.name)}` }, { t: 'الموقع المسجل', h: r => esc(r.location || '') }, { t: 'وُجد في', h: r => esc(r.found_at || '') }, { t: 'الحالة', h: r => `<span class="badge ${r.state === 'found' ? 'ok' : r.state === 'missing' ? 'bad' : 'wait'}">${esc(tr(st[r.state]))}</span>` }], x.rows, { page: false })}
    ${open ? `<button type="button" class="btn pri" id="acx" style="margin-top:8px">${esc(tr('إغلاق الجرد'))}</button>` : ''}`, { wide: true });
  const scan = async code => { if (!code) return; try { const r = await db.rpc('asset_count_scan', { p_count: id, p_code: code, p_condition: $('#acc', d).value, p_location: blank($('#acl', d).value.trim()) }); toast(r.found ? r.code + ' · ' + r.name : tr('ملصق غير معروف') + ': ' + r.code); d.close(); assetCountView(id); } catch (e) { toast(e.message); } };
  if ($('#acb', d)) { $('#acb', d).onclick = () => scan($('#acs', d).value.trim()); $('#acs', d).onkeydown = e => { if (e.key === 'Enter') { e.preventDefault(); scan(e.target.value.trim()); } }; $('#acs', d).focus(); }
  if ($('#acq', d)) $('#acq', d).onchange = async e => { const f = e.target.files[0]; if (!f) return; try { const img = await createImageBitmap(f); let txt = null;
      if ('BarcodeDetector' in window) { const r = await new BarcodeDetector({ formats: ['qr_code'] }).detect(img).catch(() => []); txt = r[0] && r[0].rawValue; }
      if (!txt && typeof QRREAD !== 'undefined' && QRREAD.fromImage) txt = await QRREAD.fromImage(img);
      if (!txt) throw new Error(tr('لم نقرأ الملصق، اكتب رمز الأصل')); scan(txt); } catch (er) { toast(er.message); } };
  if ($('#acx', d)) $('#acx', d).onclick = async () => { await db.rpc('asset_count_result', { p_count: id, p_close: true }); toast(tr('أُغلق الجرد')); d.close(); route(); };
}
// the operations on one asset (from its window in «الأصول الثابتة»)
async function assetActions(a, box) {
  if (!box) return;
  const [reg, ev] = await Promise.all([db.rpc('asset_register', { p_company: S.cid }).catch(() => []), db.get('asset_events', { asset_id: 'eq.' + a.id, order: 'id' }).catch(() => [])]);
  const g = (reg || []).find(r => r.id === a.id) || {}, ed = can('je') && a.status === 'active';
  box.innerHTML = `<p class="small">${esc(tr('التكلفة'))} <b class="num">${money(g.cost)}</b> · ${esc(tr('مجمع الإهلاك'))} <span class="num">${money(g.acc)}</span>${n0(g.imp) ? ` · ${esc(tr('هبوط القيمة'))} <span class="num">${money(g.imp)}</span>` : ''} · ${esc(tr('القيمة الدفترية'))} <b class="num">${money(g.nbv)}</b> · ${esc(tr(DEP_M[a.method] || DEP_M.sl))}</p>
    ${ev.length ? tbl([{ t: 'التاريخ', h: e => fdate(e.date) }, { t: 'العملية', h: e => esc(tr(AEV[e.kind] || e.kind)) }, { t: 'المبلغ', r: 1, h: e => e.amount == null ? '' : money(e.amount) }, { t: 'السبب', h: e => esc(e.reason || '') }], ev, { page: false, search: false }) : ''}
    ${ed ? `<div class="row" style="gap:6px;flex-wrap:wrap;margin-top:8px">${[['add', 'إضافة وتحسين'], ['imp', 'هبوط القيمة أو رده'], ['rev', 'إعادة تقييم'], ['life', 'تغيير العمر الإنتاجي'], ['meth', 'طريقة الإهلاك والفئة'], ['part', 'استبعاد جزئي'], ['tr', 'نقل']].concat(a.method === 'units' ? [['units', 'وحدات الشهر']] : []).map(([k, x]) => `<button type="button" class="btn sm" data-aa="${k}">${esc(tr(x))}</button>`).join('')}</div>` : ''}<div id="aaf" style="margin-top:8px"></div>`;
  finFiles($('#aaf', box), 'asset', a.id, 'finance', can('je'));
  const acc = await accounts(), cash = acc.filter(x => x.parent_code === '1100' && !x.is_header), dt = `<input type="date" name="d" value="${today()}" max="${today()}">`;
  const go = (title, body, fn) => modal(title, `<div class="fg">${body}</div>`, { onOk: async f => { await fn(f); toast(tr('تم')); route(); } });
  $$('[data-aa]', box).forEach(btn => btn.onclick = async () => { const k = btn.dataset.aa;
    if (k === 'add') go(tr('إضافة على الأصل'), `${field('التاريخ', dt)}${field('المبلغ', inp('a', '', 'type="number" step="0.01" min="0.01" required'))}${field('الحساب الدائن', `<select name="ac">${accOpts(acc, x => !x.control && x.code !== a.asset_account, '1120')}</select>`)}${field('أشهر تُضاف للعمر', inp('m', 0, 'type="number" min="0"'))}${field('البيان', inp('r'), 'wide')}`,
      f => db.rpc('asset_addition', { p_asset: a.id, p_date: f.d, p_amount: +f.a, p_account: f.ac, p_extra_months: +f.m || 0, p_reason: f.r }));
    if (k === 'imp') go(tr('هبوط القيمة (معيار المحاسبة الدولي رقم 36)'), `${field('التاريخ', dt)}${field('المبلغ (موجب للهبوط، سالب للرد)', inp('a', '', 'type="number" step="0.01" required'))}${field('السبب والقيمة القابلة للاسترداد', '<textarea name="r" rows="2" required></textarea>', 'wide')}`,
      f => db.rpc('asset_impair', { p_asset: a.id, p_date: f.d, p_amount: +f.a, p_reason: f.r }));
    if (k === 'rev') go(tr('إعادة تقييم الأصل'), `${field('التاريخ', dt)}${field('القيمة العادلة', inp('v', '', 'type="number" step="0.01" min="0" required'))}${field('المقيّم المعتمد ومرجع التقرير', '<textarea name="r" rows="2" required></textarea>', 'wide')}`,
      f => db.rpc('asset_revalue', { p_asset: a.id, p_date: f.d, p_fair_value: +f.v, p_reason: f.r }));
    if (k === 'life') go(tr('العمر الإنتاجي المتبقي'), `${field('الأشهر المتبقية من الآن', inp('m', '', 'type="number" min="1" max="600" required'))}${field('السبب', inp('r', '', 'required'), 'wide')}<p class="small muted wide">${esc(tr('تغيير في التقدير يُطبق من الشهر القادم دون تعديل ما سبق.'))}</p>`,
      f => db.rpc('asset_change_life', { p_asset: a.id, p_months_left: +f.m, p_reason: f.r }));
    if (k === 'meth') { const cats = await db.get('asset_categories', { company_id: 'eq.' + S.cid, order: 'name' }).catch(() => []);
      go(tr('طريقة الإهلاك والفئة'), `${field('الفئة', `<select name="c"><option value="">—</option>${cats.map(c => opt(c.id, c.name, a.category_id)).join('')}</select>`)}${field('طريقة الإهلاك', `<select name="m">${Object.keys(DEP_M).map(x => opt(x, tr(DEP_M[x]), a.method)).join('')}</select>`)}
        ${field('معامل القسط المتناقص', inp('f', a.db_factor || 2, 'type="number" step="0.1" min="1" max="3"'))}${field('إجمالي الوحدات المتوقعة', inp('u', a.units_total, 'type="number" step="1" min="1"'))}${field('السبب', inp('r'), 'wide')}`,
        f => db.rpc('asset_set_method', { p_asset: a.id, p_doc: { category: blank(f.c), method: f.m, db_factor: +f.f, units_total: blank(f.u), reason: f.r } })); }
    if (k === 'part') go(tr('استبعاد جزئي'), `${field('التاريخ', dt)}${field('النسبة المستبعدة %', inp('p', '', 'type="number" step="0.01" min="0.01" max="99.99" required'))}${field('مبلغ البيع', inp('a', 0, 'type="number" step="0.01" min="0"'))}${field('استُلم في', `<select name="ac">${cash.map(x => opt(x.code, x.code + ' · ' + x.name, '1120')).join('')}</select>`)}`,
      f => db.rpc('asset_partial_dispose', { p_id: a.id, p_date: f.d, p_pct: +f.p, p_amount: +f.a || 0, p_account: f.ac }));
    if (k === 'tr') { const [ccs, em] = await Promise.all([ccList(), employeesMap().catch(() => ({}))]);
      go(tr('نقل الأصل'), `${field('التاريخ', dt)}${field('مركز التكلفة', `<select name="cc"><option value="">—</option>${ccs.map(c => opt(c.id, ccName(c), a.cost_center_id)).join('')}</select>`)}${field('العهدة', `<select name="cu"><option value="">—</option>${Object.values(em).filter(e => !e.end_date).map(e => opt(e.id, e.full_name, a.custodian_id)).join('')}</select>`)}
        ${field('الموقع', inp('l', a.location))}${field('السبب', inp('r'), 'wide')}`, f => db.rpc('asset_transfer', { p_asset: a.id, p_date: f.d, p_doc: { cc: blank(f.cc), custodian: blank(f.cu), location: f.l, reason: f.r } })); }
    if (k === 'units') go(tr('وحدات الإنتاج للشهر'), `${field('الشهر', `<input type="month" name="m" value="${today().slice(0, 7)}">`)}${field('الوحدات', inp('u', '', 'type="number" min="0" required'))}`, f => db.rpc('asset_units_set', { p_asset: a.id, p_month: f.m + '-01', p_units: +f.u }));
  });
}

/* ---------- budget control: fiscal year, commitments, revisions, branches, dimensions ---------- */
VIEWS['#/budgetctl'] = async (page, arg, q) => {
  if (!(can('reports') || can('coa'))) return fgDeny(page);
  const t = q.get('t') || 'ctl', y = +(q.get('y') || today().slice(0, 4)), acc = await accounts(), an = {}; acc.forEach(a => an[a.code] = a.name);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('رقابة الموازنة'))}</h1></div></div>${fgSeg([['ctl', 'المستهلك والالتزامات'], ['rev', 'المناقلات والتعديلات'], ['br', 'موازنة الفروع'], ['dim', 'موازنة الأبعاد التحليلية'], ['sub', 'موازنات الأقسام'], ['cap', 'الموازنة الرأسمالية']], t, '#/budgetctl')}<div id="bcb"></div>`;
  const b = $('#bcb', page), ccs = await ccList(), cn = id => id ? ccName(ccs.find(c => c.id === id)) : tr('المنشأة');
  try {
    if (t === 'ctl') { const x = await db.rpc('budget_control', { p_company: S.cid, p_date: today() }), mgr = has('owner', 'admin', 'finance');
      b.innerHTML = `<p class="small muted">${esc(tr('السنة المالية'))} <span class="num">${esc(x.fy_from)} → ${esc(x.fy_to)}</span> · ${esc(tr('الالتزامات = أوامر الشراء المعتمدة المفتوحة التي لم تُفوتر بعد.'))}</p>
        <label class="row"><input type="checkbox" id="bce"${x.encumbrance ? ' checked' : ''}${mgr ? '' : ' disabled'}> ${esc(tr('احتساب الالتزامات ضمن المستهلك عند فحص الموازنة'))}</label>
        ${tbl([{ t: 'الحساب', h: r => `<span class="num">${esc(r.account)}</span> ${esc(r.name)}` }, { t: 'مركز التكلفة', h: r => esc(cn(r.cc)) }, { t: 'الموازنة', r: 1, h: r => money(r.budget) }, { t: 'الفعلي', r: 1, h: r => money(r.actual) }, { t: 'الالتزامات', r: 1, h: r => money(r.committed) },
          { t: 'المتاح', r: 1, h: r => fgNum(n0(r.budget) - n0(r.actual) - n0(r.committed)) }], x.rows, { empty: 'لا توجد موازنة لهذه السنة المالية' })}`;
      $('#bce', b).onchange = async e => { try { await db.rpc('fin_settings_save', { p_company: S.cid, p_doc: { budget_encumbrance: e.target.checked } }); toast(tr('تم الحفظ')); } catch (er) { toast(er.message); } }; }
    if (t === 'rev') { const rs = await db.get('budget_revisions', { company_id: 'eq.' + S.cid, order: 'requested_at.desc', limit: 200 }), dec = has('owner', 'admin', 'finance');
      const ex = acc.filter(a => a.type === 'exp' && !a.is_header), ao = s => accOpts(acc, a => a.type === 'exp', s), co = `<option value="">${esc(tr('المنشأة'))}</option>` + ccs.map(c => opt(c.id, ccName(c))).join('');
      b.innerHTML = `${can('coa') ? `<button class="btn pri" id="brn">${esc(tr('+ مناقلة أو تعديل'))}</button>` : ''}${tbl([{ t: 'السنة/الشهر', h: r => `<span class="num">${r.year}-${String(r.month).padStart(2, '0')}</span>` }, { t: 'النوع', h: r => esc(tr({ transfer: 'مناقلة', increase: 'زيادة', decrease: 'تخفيض' }[r.kind])) },
          { t: 'من', h: r => r.from_account ? `<span class="num">${esc(r.from_account)}</span> ${esc(an[r.from_account] || '')} · ${esc(cn(r.from_cc))}` : '—' }, { t: 'إلى', h: r => r.to_account ? `<span class="num">${esc(r.to_account)}</span> ${esc(an[r.to_account] || '')} · ${esc(cn(r.to_cc))}` : '—' },
          { t: 'المبلغ', r: 1, h: r => money(r.amount) }, { t: 'السبب', h: r => esc(r.reason) }, { t: 'الحالة', h: r => r.status === 'pending' ? (dec ? `<button class="btn sm" data-bok="${r.id}">${esc(tr('اعتماد'))}</button> <button class="btn sm" data-bno="${r.id}">${esc(tr('رفض'))}</button>` : `<span class="badge wait">${esc(tr('بانتظار الاعتماد'))}</span>`) : `<span class="badge ${r.status === 'approved' ? 'ok' : 'bad'}">${esc(tr(r.status === 'approved' ? 'معتمد' : 'مرفوض'))}</span>` }], rs, { empty: 'لا توجد طلبات' })}`;
      if ($('#brn', b)) $('#brn', b).onclick = () => modal(tr('مناقلة أو تعديل موازنة'), `<div class="fg">${field('النوع', `<select name="k">${[['transfer', 'مناقلة بين بندين'], ['increase', 'زيادة'], ['decrease', 'تخفيض']].map(([k, x]) => opt(k, tr(x))).join('')}</select>`)}${field('السنة', inp('y', y, 'type="number"'))}${field('الشهر', inp('m', +today().slice(5, 7), 'type="number" min="1" max="12"'))}
          ${field('من حساب', `<select name="fa"><option value="">—</option>${ao()}</select>`)}${field('من مركز تكلفة', `<select name="fc">${co}</select>`)}${field('إلى حساب', `<select name="ta"><option value="">—</option>${ao()}</select>`)}${field('إلى مركز تكلفة', `<select name="tc">${co}</select>`)}
          ${field('المبلغ', inp('a', '', 'type="number" step="0.01" min="0.01" required'))}${field('السبب', inp('r', '', 'required'), 'wide')}</div>`, {
        onOk: async f => { await db.rpc('budget_revise', { p_company: S.cid, p_doc: { kind: f.k, year: +f.y, month: +f.m, from_account: blank(f.fa), from_cc: blank(f.fc), to_account: blank(f.ta), to_cc: blank(f.tc), amount: +f.a, reason: f.r } }); toast(tr('أُرسل للاعتماد')); route(); } });
      $$('[data-bok]', b).forEach(x => x.onclick = () => busy(x, async () => { try { await db.rpc('budget_revision_decide', { p_id: x.dataset.bok, p_ok: true }); toast(tr('اعتُمد')); route(); } catch (e) { toast(e.message); } }));
      $$('[data-bno]', b).forEach(x => x.onclick = () => modal(tr('رفض الطلب'), field('السبب', '<textarea name="r" rows="2" required></textarea>', 'wide'), { ok: 'رفض', onOk: async f => { await db.rpc('budget_revision_decide', { p_id: x.dataset.bno, p_ok: false, p_note: f.r }); route(); } })); }
    if (t === 'sub') await bcSubs(b, y);
    if (t === 'cap') await bcCapex(b, ccs, q.get('d') || today());
    if (t === 'br') { const rows = await db.rpc('budget_by_branch', { p_company: S.cid, p_year: y });
      b.innerHTML = `<p class="small muted">${esc(tr('موازنة الفرع = موازنات مراكز تكلفته، والفعلي = مصروفات سطور القيود المسجلة على الفرع.'))} <span class="num">${y}</span></p>${tbl([{ t: 'الفرع', h: r => `<span class="num">${esc(r.code)}</span> ${esc(r.name)}` }, { t: 'الموازنة', r: 1, h: r => money(r.budget) }, { t: 'الفعلي', r: 1, h: r => money(r.actual) }, { t: 'الفرق', r: 1, h: r => fgNum(n0(r.budget) - n0(r.actual)) }], rows, { empty: 'لا توجد فروع' })}`; }
    if (t === 'dim') { const [dims, vals] = await Promise.all([db.get('analytic_dims', { company_id: 'eq.' + S.cid, order: 'slot' }).catch(() => []), db.get('analytic_values', { company_id: 'eq.' + S.cid, active: 'eq.true', order: 'code' }).catch(() => [])]);
      const slot = +(q.get('s') || (dims[0] && dims[0].slot) || 0);
      if (!slot) { b.innerHTML = `<div class="note">${esc(tr('عرّف الأبعاد التحليلية أولا'))} <a href="#/dims">${esc(tr('الأبعاد التحليلية'))}</a></div>`; return; }
      const [rep, cur] = await Promise.all([db.rpc('dim_budget_report', { p_company: S.cid, p_year: y, p_slot: slot, p_to_month: 12 }), db.get('dim_budgets', { company_id: 'eq.' + S.cid, year: 'eq.' + y, slot: 'eq.' + slot })]);
      const vs = vals.filter(v => v.slot === slot), cm = {}; cur.forEach(c => cm[c.value_id] = c);
      b.innerHTML = `<div class="row" style="gap:6px"><select id="bds" style="width:auto">${dims.map(d => opt(d.slot, d.name, slot)).join('')}</select><input type="number" id="bdy" value="${y}" style="width:100px"></div>
        <div class="card"><h2>${esc(tr('الموازنة السنوية لكل قيمة (كل المصروفات)'))}</h2>${tbl([{ t: 'القيمة', h: v => `<span class="num">${esc(v.code)}</span> ${esc(v.name)}` }, { t: 'الموازنة السنوية', h: v => `<input type="number" step="0.01" min="0" data-dv="${v.id}" value="${cm[v.id] ? (cm[v.id].months || []).reduce((a, m) => a + n0(m), 0) : ''}" style="max-width:140px" aria-label="${esc(tr('الموازنة'))}">` }], vs, { page: false, search: false })}
          ${can('coa') ? `<button class="btn pri" id="bdsv">${esc(tr('حفظ'))}</button>` : ''}</div>
        <div class="card"><h2>${esc(tr('الموازنة مقابل الفعلي'))}</h2>${tbl([{ t: 'القيمة', h: r => `<span class="num">${esc(r.code)}</span> ${esc(r.name)}` }, { t: 'الموازنة', r: 1, h: r => money(r.budget) }, { t: 'الفعلي', r: 1, h: r => money(r.actual) }, { t: 'الفرق', r: 1, h: r => fgNum(n0(r.budget) - n0(r.actual)) }], rep, { empty: 'لا توجد موازنة' })}</div>`;
      $('#bds', b).onchange = $('#bdy', b).onchange = () => location.hash = '#/budgetctl?' + qs({ t: 'dim', s: $('#bds', b).value, y: $('#bdy', b).value });
      if ($('#bdsv', b)) $('#bdsv', b).onclick = () => busy($('#bdsv', b), async () => { const rows = $$('[data-dv]', b).filter(i => n0(i.value) > 0).map(i => ({ value: i.dataset.dv, a: null, m: Array(12).fill(r2(n0(i.value) / 12)).map((v, k) => k === 11 ? r2(n0(i.value) - r2(n0(i.value) / 12) * 11) : v) }));
        try { await db.rpc('dim_budget_save', { p_company: S.cid, p_year: y, p_slot: slot, p_rows: rows }); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } }); }
  } catch (e) { showErr(b, e); }
};

/* ---------- close tasks, account reconciliations, module close ---------- */
VIEWS['#/closetasks'] = async (page, arg, q) => {
  if (!(can('je') || can('reports'))) return fgDeny(page);
  const m = q.get('m') || lastMonthEnd().slice(0, 7), mgr = has('owner', 'admin', 'finance'), me = S.session && S.session.user.id;
  const [tasks, marks, recs, locks, mem, acc] = await Promise.all([db.get('close_tasks', { company_id: 'eq.' + S.cid, order: 'sort,created_at' }), db.get('close_task_marks', { company_id: 'eq.' + S.cid, month: 'eq.' + m + '-01' }),
    db.get('acct_recons', { company_id: 'eq.' + S.cid, month: 'eq.' + m + '-01', order: 'account_code' }), db.get('module_locks', { company_id: 'eq.' + S.cid }).catch(() => []), db.rpc('company_members', { p_company: S.cid }).catch(() => []), accounts()]);
  const mk = {}; marks.forEach(x => mk[x.task_id] = x); const lk = {}; locks.forEach(l => lk[l.module] = l.through); const un = id => { const x = (mem || []).find(u => u.user_id === id); return x ? (x.name || x.email || '') : ''; };
  const MODS = [['sales', 'المبيعات والتحصيل'], ['purch', 'المشتريات والسداد'], ['stock', 'المخزون'], ['payroll', 'الرواتب والمصروفات'], ['bank', 'البنك والشيكات']];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مهام الإقفال والتسويات'))}</h1><div class="muted small">${esc(tr('قائمة المنشأة الخاصة لكل شهر بمسؤول وموعد ومراجعة من شخص آخر، وتسويات أرصدة حسابات الميزانية بمرفقاتها، وإقفال كل وحدة قبل الأستاذ العام.'))}</div></div>
      <input type="month" id="ctm" value="${m}" style="width:auto"></div>
    <div class="card"><div class="row" style="justify-content:space-between"><h2 style="margin:0">${esc(tr('المهام'))}</h2>${mgr ? `<button class="btn sm" id="ctn">${esc(tr('+ مهمة'))}</button>` : ''}</div>
      ${tbl([{ t: 'المهمة', h: x => esc(x.title) + (x.active ? '' : ` <span class="badge">${esc(tr('موقوفة'))}</span>`) }, { t: 'المسؤول', h: x => esc(un(x.owner_id)) }, { t: 'الموعد', h: x => `<span class="num">${esc(tr('يوم'))} ${x.due_day}</span>` },
        { t: 'الحالة', h: x => { const k = mk[x.id]; return k ? (k.reviewed_by ? `<span class="badge ok">${esc(tr('رُوجعت'))}</span>` : `<span class="badge wait">${esc(tr('أُنجزت'))}</span>`) + (k.note ? `<div class="small muted">${esc(k.note)}</div>` : '') : `<span class="badge">${esc(tr('لم تُنجز'))}</span>`; } },
        { t: '', h: x => { const k = mk[x.id]; return (!k && (mgr || x.owner_id === me) ? `<button class="btn sm" data-cd="${x.id}">${esc(tr('أُنجزت'))}</button>` : '') + (k && !k.reviewed_by && mgr && x.needs_review ? `<button class="btn sm" data-cr="${x.id}">${esc(tr('مراجعة'))}</button>` : '') + (k && !k.reviewed_by && (mgr || k.done_by === me) ? `<button class="btn sm" data-cu="${x.id}">${esc(tr('تراجع'))}</button>` : '') + `<span data-cf="${x.id}"></span>`; } }], tasks.filter(x => x.active || mk[x.id]), { empty: 'أضف مهام الإقفال الخاصة بمنشأتك', page: false })}</div>
    <div class="card"><div class="row" style="justify-content:space-between"><h2 style="margin:0">${esc(tr('تسويات أرصدة الحسابات'))}</h2>${can('je') ? `<button class="btn sm" id="arn">${esc(tr('+ تسوية حساب'))}</button>` : ''}</div>
      ${tbl([{ t: 'الحساب', h: r => `<span class="num">${esc(r.account_code)}</span> ${esc((acc.find(a => a.code === r.account_code) || {}).name || '')}` }, { t: 'رصيد الدفاتر', r: 1, h: r => money(r.gl_balance) }, { t: 'الرصيد المؤيد', r: 1, h: r => money(r.sub_balance) }, { t: 'الفرق', r: 1, h: r => fgNum(n0(r.gl_balance) - n0(r.sub_balance)) },
        { t: 'الشرح', h: r => esc(r.note || '') }, { t: 'المراجعة', h: r => r.reviewed_by ? `<span class="badge ok">${esc(un(r.reviewed_by) || tr('رُوجعت'))}</span>` : mgr ? `<button class="btn sm" data-rr="${r.id}">${esc(tr('مراجعة'))}</button>` : '—' }, { t: '', h: r => `<span data-rf="${r.id}"></span>` }], recs, { empty: 'لا توجد تسويات لهذا الشهر', page: false })}</div>
    <div class="card"><h2>${esc(tr('إقفال الوحدات'))}</h2><p class="small muted">${esc(tr('تُقفل المبيعات والمشتريات والمخزون والرواتب والبنك أولا، ويبقى الأستاذ العام مفتوحا لقيود التسوية حتى إقفال الفترة.'))}</p>
      ${tbl([{ t: 'الوحدة', h: x => esc(tr(x[1])) }, { t: 'مقفلة حتى', h: x => lk[x[0]] ? fdate(lk[x[0]]) : '—' }, { t: '', h: x => mgr ? `<button class="btn sm" data-ml="${x[0]}">${esc(tr('إقفال حتى نهاية الشهر'))}</button>${has('owner') && lk[x[0]] ? ` <button class="btn sm danger" data-mo="${x[0]}">${esc(tr('إعادة فتح'))}</button>` : ''}` : '' }], MODS, { page: false, search: false })}</div>`;
  $('#ctm', page).onchange = e => location.hash = '#/closetasks?m=' + e.target.value;
  const me0 = new Date(+m.slice(0, 4), +m.slice(5, 7), 0), mEnd = `${me0.getFullYear()}-${String(me0.getMonth() + 1).padStart(2, '0')}-${String(me0.getDate()).padStart(2, '0')}`;
  if ($('#ctn', page)) $('#ctn', page).onclick = () => modal(tr('مهمة إقفال'), `<div class="fg">${field('المهمة', inp('t', '', 'required'), 'wide')}${field('المسؤول', `<select name="o"><option value="">—</option>${(mem || []).map(u => opt(u.user_id, u.name || u.email)).join('')}</select>`)}${field('الموعد (يوم من الشهر التالي)', inp('d', 5, 'type="number" min="1" max="28"'))}
      <label class="row"><input type="checkbox" name="r" checked> ${esc(tr('تحتاج مراجعة'))}</label></div>`, { onOk: async f => { await db.rpc('close_task_save', { p_company: S.cid, p_doc: { title: f.t, owner: blank(f.o), due_day: +f.d, needs_review: !!f.r } }); route(); } });
  const act = (sel, a) => $$(sel, page).forEach(x => x.onclick = () => busy(x, async () => { try { await db.rpc('close_task_mark', { p_task: x.dataset[Object.keys(x.dataset)[0]], p_month: m + '-01', p_action: a, p_note: null }); route(); } catch (e) { toast(e.message); } }));
  act('[data-cd]', 'done'); act('[data-cr]', 'review'); act('[data-cu]', 'undo');
  $$('[data-cf]', page).forEach(s => finFiles(s, 'close_task', s.dataset.cf, 'finance', can('je')));
  $$('[data-rf]', page).forEach(s => finFiles(s, 'recon', s.dataset.rf, 'finance', can('je')));
  $$('[data-rr]', page).forEach(x => x.onclick = () => busy(x, async () => { try { await db.rpc('acct_recon_review', { p_id: x.dataset.rr }); route(); } catch (e) { toast(e.message); } }));
  if ($('#arn', page)) $('#arn', page).onclick = () => modal(tr('تسوية رصيد حساب'), `<div class="fg">${field('الحساب', `<select name="a">${accOpts(acc, a => ['asset', 'liab', 'equity'].includes(a.type))}</select>`, 'wide')}${field('الرصيد حسب الكشف أو الجدول المؤيد', inp('s', '', 'type="number" step="0.01" required'))}
      ${field('شرح الفرق', '<textarea name="n" rows="2"></textarea>', 'wide')}</div>`, { onOk: async f => { await db.rpc('acct_recon_prepare', { p_company: S.cid, p_month: m + '-01', p_account: f.a, p_sub: +f.s, p_note: f.n }); route(); } });
  $$('[data-ml]', page).forEach(x => x.onclick = async () => { if (!await confirmBox(tr('إقفال الوحدة'), tr('لا يُسجّل مستند فيها بتاريخ حتى') + ' ' + mEnd, 'إقفال')) return; try { await db.rpc('module_lock_set', { p_company: S.cid, p_module: x.dataset.ml, p_through: mEnd, p_reason: null }); route(); } catch (e) { toast(e.message); } });
  $$('[data-mo]', page).forEach(x => x.onclick = () => modal(tr('إعادة فتح الوحدة'), field('السبب', '<textarea name="r" rows="2" required></textarea>', 'wide'), { ok: 'إعادة فتح', onOk: async f => { await db.rpc('module_lock_set', { p_company: S.cid, p_module: x.dataset.mo, p_through: null, p_reason: f.r }); route(); } }));
};

/* ---------- foreign-currency accounts (IAS 21) ---------- */
// 0306: valued together with the open invoices, in one run a date (#/fxreval), so no balance is valued twice
VIEWS['#/fxacct'] = async () => { location.hash = '#/fxreval'; };

/* ---------- 0306: departments' budgets: finance opens a round, each cost centre's manager submits, finance approves or returns ---------- */
const BS_ST = { todo: ['لم تُرفع', 'wait'], submitted: ['بانتظار الاعتماد', 'info'], returned: ['أُعيدت للتعديل', 'bad'], approved: ['معتمدة', 'ok'] };
const bsBadge = s => `<span class="badge ${BS_ST[s][1]}">${esc(tr(BS_ST[s][0]))}</span>`;
async function bcSubs(b, y) {
  const fin = has('owner', 'admin', 'finance'), [rows, rounds] = await Promise.all([db.rpc('budget_subs_list', { p_company: S.cid }), db.get('budget_rounds', { company_id: 'eq.' + S.cid, order: 'year.desc,created_at.desc' }).catch(() => [])]);
  b.innerHTML = `<p class="small muted">${esc(tr('تفتح المالية دورة للسنة، فيصل كل مسؤول مركز تكلفة طلب برفع موازنة مركزه. كل رفع يُحفظ نسخة، والاعتماد يكتب الموازنة في «الموازنات». حدد المسؤول من بطاقة مركز التكلفة.'))}</p>
    ${fin ? `<button type="button" class="btn pri" id="brd">${esc(tr('+ دورة موازنة'))}</button>` : ''}
    ${rounds.map(r => { const rs = rows.filter(x => x.round === r.id), tot = k => rs.reduce((a, x) => a + n0(x[k]), 0); return `<div class="card"><div class="row" style="justify-content:space-between;flex-wrap:wrap"><h2 style="margin:0">${esc(r.title)} <span class="num small">${r.year}</span>${r.status === 'closed' ? ` <span class="badge">${esc(tr('مغلقة'))}</span>` : ''}</h2>${fin && r.status === 'open' ? `<button type="button" class="btn sm" data-brc="${r.id}">${esc(tr('إغلاق الدورة'))}</button>` : ''}</div>
      ${tbl([{ t: 'مركز التكلفة', h: x => `<a href="#/mybudget?id=${x.id}">${esc(x.cc_name)}</a>` }, { t: 'المسؤول', h: x => `<span data-nt>${esc(x.owner || '—')}</span>` }, { t: 'الإيرادات', r: 1, h: x => x.rev == null ? '—' : money(x.rev) }, { t: 'المصروفات', r: 1, h: x => x.exp == null ? '—' : money(x.exp) }, { t: 'النسخة', r: 1, h: x => `<span class="num">${x.version}</span>` }, { t: 'الحالة', h: x => bsBadge(x.status) }], rs, { page: false, search: false, foot: `<td colspan="2">${esc(tr('الإجمالي'))}</td><td class="r num">${money(tot('rev'))}</td><td class="r num">${money(tot('exp'))}</td><td></td><td></td>` })}</div>`; }).join('') || `<div class="note">${esc(tr('لا توجد دورات موازنة'))}</div>`}`;
  if ($('#brd', b)) $('#brd', b).onclick = () => modal(tr('دورة موازنة'), `<div class="fg">${field('السنة', inp('y', y + (today().slice(5, 7) >= '07' ? 1 : 0), 'type="number" min="2000" max="2100" required'))}${field('العنوان', inp('t', '', 'maxlength="120"'))}${field('آخر موعد للرفع', '<input type="date" name="d">')}</div>`,
    { ok: 'فتح الدورة', onOk: async f => { await db.rpc('budget_round_open', { p_company: S.cid, p: { year: +f.y, title: f.t, due: f.d } }); toast(tr('فُتحت الدورة ووصل الطلب إلى المسؤولين')); route(); } });
  $$('[data-brc]', b).forEach(x => x.onclick = async () => { if (!await confirmBox(tr('إغلاق الدورة'), tr('لن يستطيع أحد رفع موازنة أو تعديلها في هذه الدورة.'), 'إغلاق')) return; try { await db.rpc('budget_round_close', { p_round: x.dataset.brc }); route(); } catch (e) { toast(e.message); } });
}
VIEWS['#/mybudget'] = async (page, arg, q) => {
  let id = q && q.get('id'); if (!id) { const l = (await db.rpc('budget_subs_list', { p_company: S.cid })).filter(x => x.mine); if (!l.length) { page.innerHTML = `<div class="note">${esc(tr('لا موازنة مطلوبة منك الآن'))}</div>`; return; } id = (l.find(x => x.open) || l[0]).id; }
  const x = await db.rpc('budget_sub_get', { p_sub: id }), ed = x.mine && x.open && ['todo', 'returned'].includes(x.status), rm = {}; x.rows.forEach(r => rm[r.a] = r);
  const accs = x.accounts.filter(a => ed || rm[a.code]), sum = m => (m || []).reduce((a, v) => a + n0(v), 0);
  page.innerHTML = `<div class="head"><div>${x.fin ? `<a href="#/budgetctl?t=sub" class="small back">${esc(tr('موازنات الأقسام'))}</a>` : ''}<h1>${esc(x.title)} · ${esc(x.cc_name)} ${bsBadge(x.status)}</h1><div class="muted small">${esc(tr('السنة'))} <span class="num">${x.year}</span>${x.due ? ' · ' + esc(tr('آخر موعد')) + ' ' + fdate(x.due) : ''} · ${esc(tr('النسخة'))} <span class="num">${x.version}</span></div></div><div class="row"><button class="btn" id="mbx">Excel</button></div></div>
    ${x.decide_note ? `<div class="note ${x.status === 'returned' ? 'bad' : ''}">${esc(tr('ملاحظة المالية'))}: ${esc(x.decide_note)}</div>` : ''}
    <div class="card" id="mbt"><div class="tw"><table class="lines"><thead><tr><th>${esc(tr('البند'))}</th><th class="r">${esc(tr('فعلي السنة السابقة'))}</th>${ed ? `<th>${esc(tr('سنوي ÷ 12'))}</th>` : ''}${Array.from({ length: 12 }, (_, i) => `<th class="num">${i + 1}</th>`).join('')}<th class="r">${esc(tr('السنة'))}</th></tr></thead><tbody>
      ${accs.map(a => `<tr data-a="${esc(a.code)}"><td style="min-width:200px">${esc(a.name)} <span class="small muted">${esc(tr(a.type === 'rev' ? 'إيراد' : 'مصروف'))}</span></td><td class="r num">${n0(a.last) ? money(a.last) : '—'}</td>${ed ? `<td><input data-y type="number" min="0" step="0.01" style="width:100px" aria-label="${esc(tr('المبلغ السنوي'))}"></td>` : ''}${Array.from({ length: 12 }, (_, i) => { const v = rm[a.code] ? n0(rm[a.code].m[i]) : 0; return ed ? `<td><input data-m type="number" min="0" step="0.01" value="${v || ''}" style="width:90px"></td>` : `<td class="r num">${v ? money(v) : ''}</td>`; }).join('')}<td class="r num" data-t>${money(sum(rm[a.code] && rm[a.code].m))}</td></tr>`).join('')}</tbody></table></div></div>
    ${ed ? `<div class="card">${field('توضيح للمالية', `<textarea id="mbn" rows="2" maxlength="1000">${esc(x.note || '')}</textarea>`)}<div class="row" style="gap:6px"><button class="btn" id="mbs">${esc(tr('حفظ مسودة'))}</button><button class="btn pri" id="mbg">${esc(tr('رفع للاعتماد'))}</button></div></div>` : x.note ? `<p class="small">${esc(x.note)}</p>` : ''}
    ${x.fin && x.status === 'submitted' ? `<div class="row" style="gap:6px"><button class="btn pri" id="mbo">${esc(tr('اعتماد وكتابة الموازنة'))}</button><button class="btn" id="mbr">${esc(tr('إعادة للتعديل'))}</button></div>` : ''}
    ${x.versions.length ? `<div class="card"><h2>${esc(tr('النسخ'))}</h2>${tbl([{ t: 'النسخة', h: v => `<span class="num">${v.version}</span>` }, { t: 'التاريخ', h: v => fdate(v.at) }, { t: 'الإيرادات', r: 1, h: v => money(v.rev) }, { t: 'المصروفات', r: 1, h: v => money(v.exp) }], x.versions, { page: false, search: false })}</div>` : ''}`;
  $('#mbx', page).onclick = () => tablesXlsx($('#mbt', page), x.title + ' ' + x.cc_name);
  page.oninput = e => { const r = e.target.closest('tr[data-a]'); if (!r || !ed) return; if (e.target.matches('[data-y]')) { const v = r2(n0(e.target.value) / 12), ms = $$('[data-m]', r); ms.forEach((i, k) => i.value = (k === 11 ? r2(n0(e.target.value) - v * 11) : v) || ''); } $('[data-t]', r).textContent = money(sum($$('[data-m]', r).map(i => i.value))); };
  const rows = () => $$('tr[data-a]', page).map(r => ({ a: r.dataset.a, m: $$('[data-m]', r).map(i => n0(i.value)) })).filter(r => r.m.some(Boolean));
  const save = go => async e => busy(e.target, async () => { try { await db.rpc('budget_sub_save', { p_sub: id, p_rows: rows(), p_submit: go, p_note: $('#mbn', page).value }); toast(tr(go ? 'رُفعت الموازنة للاعتماد' : 'تم الحفظ')); if (go) route(); } catch (er) { toast(er.message); } });
  if (ed) { $('#mbs', page).onclick = save(false); $('#mbg', page).onclick = save(true); }
  if ($('#mbo', page)) $('#mbo', page).onclick = async () => { if (!await confirmBox(tr('اعتماد الموازنة'), tr('تحل محل موازنة هذا المركز لهذه السنة إن وُجدت.'), 'اعتماد')) return; try { await db.rpc('budget_sub_decide', { p_sub: id, p_ok: true }); toast(tr('اعتُمد')); route(); } catch (e) { toast(e.message); } };
  if ($('#mbr', page)) $('#mbr', page).onclick = () => modal(tr('إعادة للتعديل'), field('السبب', '<textarea name="r" rows="2" required></textarea>', 'wide'), { ok: 'إعادة', onOk: async f => { await db.rpc('budget_sub_decide', { p_sub: id, p_ok: false, p_note: f.r }); route(); } });
};
async function bcCapex(b, ccs, day) {
  const x = await db.rpc('capex_overview', { p_company: S.cid, p_day: day }), nm = i => i ? ccName(ccs.find(c => c.id === i)) : tr('المنشأة');
  b.innerHTML = `<p class="small muted">${esc(tr('السنة المالية'))} <span class="num">${esc(x.fy_from)} → ${esc(x.fy_to)}</span> · ${esc(tr('المصروف = أصول اشتُريت وتكاليف مشروعات تحت التنفيذ. الملتزم به = أوامر شراء مفتوحة في فئة إنفاق رأسمالي، وطلبات شراء رأسمالية معتمدة لم يصدر أمرها. إذا كان منع تجاوز الموازنة مفعّلا في «الموازنات» يُرفض ما يتجاوزها.'))}</p>
    ${can('coa') ? `<button type="button" class="btn pri" id="cpn">${esc(tr('+ موازنة رأسمالية'))}</button>` : ''}
    ${tbl([{ t: 'مركز التكلفة', h: r => esc(nm(r.cc_id)) + (r.note ? `<div class="small muted">${esc(r.note)}</div>` : '') }, { t: 'الموازنة', r: 1, h: r => money(r.budget) }, { t: 'المصروف', r: 1, h: r => money(r.actual) }, { t: 'الملتزم به', r: 1, h: r => money(r.committed) }, { t: 'المتاح', r: 1, h: r => fgNum(r.remaining) }], x.rows, { empty: 'لا توجد موازنة رأسمالية لهذه السنة', page: false, search: false, onRow: can('coa') })}
    <div class="card"><h2>${esc(tr('طلبات الشراء الرأسمالية'))}</h2>${tbl([{ t: 'التاريخ', h: r => fdate(r.date) }, { t: 'الموظف', h: r => `<span data-nt>${esc(r.emp)}</span>` }, { t: 'البنود', h: r => esc((r.lines || []).map(l => l.desc).join('، ')) }, { t: 'التقدير', r: 1, h: r => money((r.lines || []).reduce((a, l) => a + n0(l.qty) * n0(l.price), 0)) }, { t: 'الحالة', h: r => badge(r.status) }], x.requests, { empty: 'لا توجد طلبات', page: false, search: false })}</div>`;
  const form = r => modal(tr('الموازنة الرأسمالية'), `<div class="fg">${field('مركز التكلفة', `<select name="c"${r ? ' disabled' : ''}><option value="">${esc(tr('المنشأة'))}</option>${ccs.map(c => opt(c.id, ccName(c), r && r.cc_id)).join('')}</select>`)}${field('المبلغ', inp('a', r ? r.budget : '', 'type="number" step="0.01" min="0" required'))}${field('ملاحظة', inp('n', r && r.note), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('capex_budget_set', { p_company: S.cid, p_day: day, p_cc: r ? r.cc_id : blank(f.c), p_amount: +f.a, p_note: blank(f.n) }); toast(tr('تم الحفظ')); route(); } });
  if ($('#cpn', b)) { $('#cpn', b).onclick = () => form(null); bindRows(b, x.rows, form); }
}

/* 0306: each bank in its own currency, and what falls due by currency and week with the balance carried forward */
function trLiq(x) {
  const B = ['متأخر', 'خلال 7 أيام', '8–14 يوما', '15–30 يوما', '31–60 يوما', '61–90 يوما'], curs = [...new Set(x.banks.map(b => b.currency).concat(x.due.map(d => d.cur)))], by = {};
  x.banks.forEach(b => { const t = by[b.currency] = by[b.currency] || { cash: 0, sar: 0 }; t.cash += n0(b.currency === x.book ? b.balance : b.fx); t.sar += n0(b.balance); });
  const cell = (c, i, k) => n0((x.due.find(d => d.cur === c && d.b === i) || {})[k]), amt = (v, c) => c === x.book ? fgNum(v) : `<span class="num ${v < 0 ? 'bad' : ''}">${moneyN(r2(v))} ${esc(c)}</span>`;
  return `<div class="card"><h2>${esc(tr('أرصدة البنوك اليوم'))}</h2>${tbl([{ t: 'الحساب', h: b => `<span class="num">${esc(b.code)}</span> ${esc(b.name)}` }, { t: 'العملة', h: b => `<span class="num">${esc(b.currency)}</span>` }, { t: 'الرصيد بعملته', r: 1, h: b => amt(b.currency === x.book ? b.balance : n0(b.fx), b.currency) + (b.currency !== x.book && !b.fx_exact ? ` <span class="badge" title="${esc(tr('محسوب من رصيد الدفاتر بسعر اليوم؛ يصبح فعليا بعد إعادة التقييم من كشف البنك'))}">${esc(tr('تقديري'))}</span>` : '') }, { t: 'الرصيد بالريال', r: 1, h: b => fgNum(b.balance) }, { t: 'صافي حركة 7 أيام', r: 1, h: b => fgNum(b.flow7) }], x.banks, { page: false, search: false, foot: `<td colspan="3">${esc(tr('الإجمالي'))}</td><td class="r num"><b>${money(x.banks.reduce((a, b) => a + n0(b.balance), 0))}</b></td><td></td>` })}</div>
    ${curs.map(c => { let run = (by[c] || { cash: 0 }).cash; return `<div class="card"><h2>${esc(tr('السيولة المتوقعة'))} · <span class="num">${esc(c)}</span></h2><div class="tw"><table><thead><tr><th>${esc(tr('الفترة'))}</th><th class="r">${esc(tr('متوقع قبضه'))}</th><th class="r">${esc(tr('متوقع دفعه'))}</th><th class="r">${esc(tr('الرصيد بعدها'))}</th></tr></thead><tbody><tr><td>${esc(tr('الرصيد الآن'))}</td><td></td><td></td><td class="r">${amt(run, c)}</td></tr>
      ${B.map((t, i) => { const a = cell(c, i, 'in'), o = cell(c, i, 'out'); run = r2(run + a - o); return a || o ? `<tr><td>${esc(tr(t))}</td><td class="r">${amt(a, c)}</td><td class="r">${amt(o, c)}</td><td class="r"><b>${amt(run, c)}</b></td></tr>` : ''; }).join('')}</tbody></table></div></div>`; }).join('')}
    <p class="small muted">${esc(tr('من الفواتير المفتوحة وأقساط القروض والودائع والاعتمادات بتواريخ استحقاقها، بعملة كل منها. الرواتب والضرائب المستحقة غير داخلة.'))}</p>`;
}

/* ---------- treasury: liquidity, letters of credit, deposits ---------- */
VIEWS['#/treasury'] = async page => {
  if (!(can('reports') || can('je'))) return fgDeny(page);
  const ed = can('jepost'), [ld, lq, lcs, dps, cash, sup, pos] = await Promise.all([db.rpc('liquidity_detail', { p_company: S.cid, p_as_of: today() }).catch(() => null), db.rpc('liquidity_position', { p_company: S.cid, p_as_of: today() }).catch(e => ({ err: e.message })),
    db.get('letters_of_credit', { company_id: 'eq.' + S.cid, order: 'opened_on.desc', limit: 100 }), db.get('treasury_deposits', { company_id: 'eq.' + S.cid, order: 'start_date.desc', limit: 100 }), fgCash(),
    db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.supplier', select: 'id,name', order: 'name' }), db.get('purchase_orders', { company_id: 'eq.' + S.cid, status: 'eq.open', select: 'id,no,party_id', order: 'date.desc', limit: 100 }).catch(() => [])]);
  const pm = {}, lcx = {}; sup.forEach(p => pm[p.id] = p.name); (await db.rpc('lc_list', { p_company: S.cid }).catch(() => [])).forEach(l => lcx[l.id] = l);   // 0308: with its order, shipment, bills and amendments
  const card = (t, v, cls = '') => `<div class="card"><div class="muted small">${esc(tr(t))}</div><b class="num ${cls}">${money(v)}</b></div>`;
  const banks = lq.banks || [], tot = banks.reduce((a, x) => a + n0(x.balance), 0);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الخزينة والسيولة'))}</h1></div>${ed ? `<div class="row"><button class="btn" id="tlc">${esc(tr('+ اعتماد مستندي'))}</button><button class="btn" id="tdp">${esc(tr('+ وديعة أو مرابحة'))}</button>${dps.some(d => d.status === 'active') ? `<button class="btn" id="tda">${esc(tr('استحقاق العوائد'))}</button>` : ''}</div>` : ''}</div>
    ${lq.err ? `<div class="err">${esc(lq.err)}</div>` : `<div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(170px,1fr))">${card('النقد في البنوك والصناديق', tot)}${card('الودائع', lq.deposits)}${card('هوامش الاعتمادات', lq.lc_margins)}${card('هوامش خطابات الضمان', lq.lg_margins)}
      ${card('تحصيلات مستحقة خلال 30 يوما', lq.ar_due, 'ok')}${card('مدفوعات مستحقة خلال 30 يوما', lq.ap_due, 'bad')}${card('أقساط قروض خلال 30 يوما', lq.loans_due, 'bad')}${card('صافي السيولة المتوقعة بعد 30 يوما', tot + n0(lq.ar_due) - n0(lq.ap_due) - n0(lq.loans_due) + n0(lq.deposits_due))}</div>
      ${ld ? trLiq(ld) : ''}`}
    <div class="card"><h2>${esc(tr('الاعتمادات المستندية'))}</h2>${tbl([{ t: 'الرقم', h: l => `<span class="num">${esc(l.no)}</span>` }, { t: 'المورد', h: l => esc(pm[l.party_id] || '') }, { t: 'المبلغ', r: 1, h: l => `<span class="num">${moneyN(l.amount)} ${esc(l.currency)}</span>` }, { t: 'الهامش', r: 1, h: l => money(l.margin) }, { t: 'أمر الشراء والشحنة', h: l => { const x = lcx[l.id] || {}; return (x.order_no ? `<a class="num" href="#/porders/${l.order_id}">${esc(x.order_no)}</a>` : `<span class="muted small">${esc(tr('بلا أمر'))}</span>`) + (l.shipped_on ? `<div class="small muted">${esc(tr('شُحنت'))} ${fdate(l.shipped_on)}</div>` : l.latest_ship ? `<div class="small ${l.latest_ship < today() ? 'bad' : 'muted'}">${esc(tr('آخر شحن'))} ${fdate(l.latest_ship)}</div>` : '') + (n0(x.billed) ? `<div class="small muted">${esc(tr('فُوتر'))} ${curAmt(x.billed, x.order_currency)}</div>` : ''); } }, { t: 'ينتهي', h: l => fdate(l.expiry) + ((lcx[l.id] || {}).amendments || []).map(a => `<div class="small muted">${esc(tr('تعديل'))} ${a.seq}: ${esc(a.reason)}</div>`).join('') },
      { t: 'الحالة', h: l => l.status === 'open' ? (ed ? `<button class="btn sm" data-lct="${l.id}">${esc(tr('متابعة'))}</button> <button class="btn sm" data-lca="${l.id}">${esc(tr('تعديل'))}</button> <button class="btn sm" data-lcs="${l.id}">${esc(tr('تسوية'))}</button> <button class="btn sm" data-lcc="${l.id}">${esc(tr('إلغاء'))}</button>` : `<span class="badge wait">${esc(tr('مفتوح'))}</span>`) : `<span class="badge">${esc(tr(l.status === 'settled' ? 'مسوّى' : 'ملغى'))}</span>` }], lcs, { empty: 'لا توجد اعتمادات' })}</div>
    <div class="card"><h2>${esc(tr('الودائع والمرابحات'))}</h2>${tbl([{ t: 'الرقم', h: d => `<span class="num">${esc(d.no)}</span> ${esc(tr(d.kind === 'murabaha' ? 'مرابحة' : 'وديعة'))}` }, { t: 'المبلغ', r: 1, h: d => money(d.principal) }, { t: 'العائد %', r: 1, h: d => `<span class="num">${d.rate_pct}</span>` }, { t: 'الاستحقاق', h: d => fdate(d.maturity) }, { t: 'عوائد مستحقة', r: 1, h: d => money(d.accrued) },
      { t: 'الحالة', h: d => d.status === 'active' ? (ed ? `<button class="btn sm" data-dm="${d.id}">${esc(tr('تسييل'))}</button>` : `<span class="badge ok">${esc(tr('قائمة'))}</span>`) : `<span class="badge">${esc(tr('مسيّلة'))}</span> <span class="num small">${money(d.received)}</span>` }], dps, { empty: 'لا توجد ودائع' })}</div>`;
  $$('[data-lct]', page).forEach(x => x.onclick = () => lcTrack(lcx[x.dataset.lct] || lcs.find(l => l.id === x.dataset.lct), pos.map(p => [p.id, p.no + ' · ' + (pm[p.party_id] || '')])));
  $$('[data-lca]', page).forEach(x => x.onclick = () => { const l = lcs.find(y => y.id === x.dataset.lca); modal(tr('تعديل الاعتماد') + ' ' + l.no, `<div class="fg">${field('المبلغ', inp('amount', +l.amount, 'type="number" step="0.01" min="0.01"'))}${field('تاريخ الانتهاء', `<input type="date" name="expiry" value="${l.expiry}">`)}${field('آخر موعد للشحن', `<input type="date" name="latest_ship" value="${l.latest_ship || ''}">`)}${field('عمولة البنك على التعديل (ريال)', inp('fee', 0, 'type="number" step="0.01" min="0"'))}${field('هامش إضافي (ريال)', inp('margin_add', 0, 'type="number" step="0.01" min="0"'))}${field('السبب', inp('reason', '', 'required maxlength="500"'), 'wide')}</div><p class="small muted">${esc(tr('يُحفظ ما قبل التعديل، وتُقيد العمولة والهامش من البنك.'))}</p>`, { onOk: async f => { await db.rpc('lc_amend', { p_lc: l.id, p_doc: f }); toast(tr('تم الحفظ')); route(); } }); });
  const bo = cash.map(a => opt(a.code, a.code + ' · ' + a.name, '1120')).join('');
  if ($('#tlc', page)) $('#tlc', page).onclick = () => modal(tr('فتح اعتماد مستندي'), `<div class="fg">${field('البنك', `<select name="b">${bo}</select>`)}${field('أمر الشراء (اختياري)', `<select name="po"><option value="">—</option>${pos.map(p => opt(p.id, p.no + ' · ' + (pm[p.party_id] || ''))).join('')}</select>`)}
      ${field('المورد', `<select name="p"><option value="">—</option>${sup.map(p => opt(p.id, p.name)).join('')}</select>`)}${field('العملة', inp('c', 'USD', 'dir="ltr" maxlength="3"'))}${field('مبلغ الاعتماد', inp('a', '', 'type="number" step="0.01" min="0.01" required'))}
      ${field('الهامش المحجوز (ريال)', inp('m', 0, 'type="number" step="0.01" min="0"'))}${field('عمولة البنك (ريال)', inp('f', 0, 'type="number" step="0.01" min="0"'))}${field('تاريخ الانتهاء', '<input type="date" name="e" required>')}${field('مرجع البنك', inp('r'))}</div>`,
    { onOk: async f => { await db.rpc('lc_open', { p_company: S.cid, p_doc: { bank_account: f.b, order: blank(f.po), party: blank(f.p), currency: (f.c || 'SAR').toUpperCase(), amount: +f.a, margin: +f.m || 0, fees: +f.f || 0, expiry: f.e, ref: f.r } }); toast(tr('تم')); route(); } });
  if ($('#tdp', page)) $('#tdp', page).onclick = () => modal(tr('وديعة أو مرابحة'), `<div class="fg">${field('النوع', `<select name="k">${opt('deposit', tr('وديعة'))}${opt('murabaha', tr('مرابحة'))}</select>`)}${field('من البنك', `<select name="b">${bo}</select>`)}${field('المبلغ', inp('a', '', 'type="number" step="0.01" min="0.01" required'))}
      ${field('العائد السنوي %', inp('r', '', 'type="number" step="0.0001" min="0" required'))}${field('أساس الأيام', `<select name="db">${opt(365, '365')}${opt(360, '360')}</select>`)}${field('تاريخ الربط', `<input type="date" name="s" value="${today()}" max="${today()}">`)}${field('تاريخ الاستحقاق', '<input type="date" name="m" required>')}${field('مرجع البنك', inp('ref'))}</div>`,
    { onOk: async f => { await db.rpc('dep_place', { p_company: S.cid, p_doc: { kind: f.k, bank_account: f.b, principal: +f.a, rate_pct: +f.r, day_basis: +f.db, start_date: f.s, maturity: f.m, bank_ref: f.ref } }); toast(tr('تم')); route(); } });
  if ($('#tda', page)) $('#tda', page).onclick = () => busy($('#tda', page), async () => { try { const n = await db.rpc('dep_accrue', { p_company: S.cid, p_through: today() }); toast(tr('عوائد مستحقة') + ' ' + money(n)); route(); } catch (e) { toast(e.message); } });
  $$('[data-dm]', page).forEach(x => x.onclick = () => { const d = dps.find(y => y.id === x.dataset.dm); modal(tr('تسييل الوديعة') + ' ' + d.no, `<div class="fg">${field('التاريخ', `<input type="date" name="d" value="${today()}" max="${today()}">`)}${field('المبلغ المستلم من البنك', inp('a', r2(n0(d.principal) + n0(d.accrued)), 'type="number" step="0.01" min="0.01"'))}</div>`,
    { onOk: async f => { await db.rpc('dep_mature', { p_id: d.id, p_date: f.d, p_received: +f.a }); toast(tr('تم')); route(); } }); });
  $$('[data-lcc]', page).forEach(x => x.onclick = async () => { if (!await confirmBox(tr('إلغاء الاعتماد'), tr('يعود الهامش إلى البنك.'), 'إلغاء')) return; try { await db.rpc('lc_close', { p_lc: x.dataset.lcc, p_date: today(), p_cancel: true }); route(); } catch (e) { toast(e.message); } });
  $$('[data-lcs]', page).forEach(x => x.onclick = async () => { const l = lcs.find(y => y.id === x.dataset.lcs), bills = l.party_id ? await db.get('purchase_bills', { company_id: 'eq.' + S.cid, party_id: 'eq.' + l.party_id, status: 'eq.posted', select: 'id,no,total', order: 'date.desc', limit: 50 }) : [];
    modal(tr('تسوية الاعتماد') + ' ' + l.no, `<p class="small muted">${esc(tr('يعود الهامش إلى البنك، ثم تُسدّد فاتورة المورد من البنك بسند صرف عادي.'))}</p><div class="fg">${field('التاريخ', `<input type="date" name="d" value="${today()}" max="${today()}">`)}${field('فاتورة المورد', `<select name="b"><option value="">—</option>${bills.map(b => opt(b.id, b.no + ' · ' + moneyN(b.total))).join('')}</select>`)}${field('المبلغ المسدد', inp('a', '', 'type="number" step="0.01" min="0"'))}</div>`,
      { onOk: async f => { await db.rpc('lc_close', { p_lc: l.id, p_date: f.d, p_cancel: false, p_bill: blank(f.b), p_amount: f.b ? +f.a : null }); toast(tr('تم')); route(); } }); });
};

/* ---------- bank matching rules ---------- */
VIEWS['#/bankrules'] = async (page, arg, q) => {
  if (!can('jepost')) return fgDeny(page);
  const [rules, acc] = await Promise.all([db.get('bank_rules', { company_id: 'eq.' + S.cid, order: 'sort,created_at' }), accounts()]), cash = acc.filter(a => a.parent_code === '1100' && !a.is_header), ba = q.get('a') || '1120';
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('قواعد المطابقة البنكية'))}</h1><div class="muted small">${esc(tr('حركة في كشف البنك يحتوي وصفها أو مرجعها على نص القاعدة تُرحّل إلى حسابها المقابل آليا (العمولات والرسوم والتحويلات المتكررة). أول قاعدة مطابقة حسب الترتيب هي التي تُطبق.'))}</div></div><button class="btn pri" id="brn">${esc(tr('+ قاعدة'))}</button></div>
    ${tbl([{ t: 'النص', h: r => `«${esc(r.contains)}»` }, { t: 'البنك', h: r => esc(r.account_code || tr('كل البنوك')) }, { t: 'الاتجاه', h: r => esc(tr({ in: 'إيداع', out: 'سحب', any: 'الكل' }[r.direction])) }, { t: 'الحساب المقابل', h: r => `<span class="num">${esc(r.target_account)}</span> ${esc((acc.find(a => a.code === r.target_account) || {}).name || '')}` },
      { t: 'طُبقت', r: 1, h: r => `<span class="num">${r.hits}</span>` }, { t: '', h: r => (r.active ? '' : `<span class="badge">${esc(tr('موقوفة'))}</span> `) + `<button class="btn sm" data-rd="${r.id}">${esc(tr('حذف'))}</button>` }], rules, { onRow: true, empty: 'لا توجد قواعد' })}
    <div class="card"><div class="row" style="gap:6px"><select id="bra" style="width:auto">${cash.map(a => opt(a.code, a.code + ' · ' + a.name, ba)).join('')}</select><button class="btn" id="brp">${esc(tr('معاينة على الحركات المفتوحة'))}</button><button class="btn pri" id="brg">${esc(tr('تطبيق وترحيل'))}</button></div><div id="brv" style="margin-top:8px"></div></div>`;
  const form = r => modal(r ? tr('تعديل قاعدة') : tr('قاعدة جديدة'), `<div class="fg">${field('الوصف أو المرجع يحتوي على', inp('c', r && r.contains, 'required'))}${field('حساب البنك', `<select name="a"><option value="">${esc(tr('كل البنوك'))}</option>${cash.map(a => opt(a.code, a.code + ' · ' + a.name, r && r.account_code)).join('')}</select>`)}
      ${field('الاتجاه', `<select name="d">${[['any', 'الكل'], ['out', 'سحب'], ['in', 'إيداع']].map(([k, x]) => opt(k, tr(x), r && r.direction)).join('')}</select>`)}${field('الحساب المقابل', `<select name="t">${accOpts(acc, a => !a.control && !a.no_manual && a.parent_code !== '1100', r && r.target_account)}</select>`)}
      ${field('من مبلغ', inp('mn', r && r.min_amount, 'type="number" step="0.01" min="0"'))}${field('إلى مبلغ', inp('mx', r && r.max_amount, 'type="number" step="0.01" min="0"'))}${field('بيان القيد', inp('m', r && r.memo))}${field('الترتيب', inp('s', r ? r.sort : 0, 'type="number"'))}
      ${r ? `<label class="row"><input type="checkbox" name="ac"${r.active ? ' checked' : ''}> ${esc(tr('فعّالة'))}</label>` : ''}</div>`, {
    onOk: async f => { await db.rpc('bank_rule_save', { p_company: S.cid, p_doc: { id: r ? r.id : null, contains: f.c, account: blank(f.a), direction: f.d, target: f.t, min: blank(f.mn), max: blank(f.mx), memo: blank(f.m), sort: +f.s || 0, active: r ? !!f.ac : true } }); toast(tr('تم الحفظ')); route(); } });
  $('#brn', page).onclick = () => form(null); bindRows(page, rules, form);
  $$('[data-rd]', page).forEach(x => x.onclick = async e => { e.stopPropagation(); await db.rpc('bank_rule_delete', { p_id: x.dataset.rd }); route(); });
  const run = post => busy($(post ? '#brg' : '#brp', page), async () => { try { const x = await db.rpc('bank_rules_apply', { p_company: S.cid, p_account: $('#bra', page).value, p_post: post });
    $('#brv', page).innerHTML = `<p>${esc(tr(post ? 'رُحّلت' : 'تنطبق القواعد على'))} <b class="num">${x.n}</b> ${esc(tr('حركة'))}</p>` + tbl([{ t: 'التاريخ', h: r => fdate(r.day) }, { t: 'الوصف', h: r => esc(r.description || '') }, { t: 'المبلغ', r: 1, h: r => fgNum(r.amount) }, { t: 'القاعدة', h: r => `«${esc(r.contains)}» → <span class="num">${esc(r.target)}</span>` }], x.rows, { page: false, search: false }); } catch (e) { toast(e.message); } });
  $('#brp', page).onclick = () => run(false); $('#brg', page).onclick = () => run(true);
};

/* ---------- netting and early-payment discount ---------- */
VIEWS['#/netting'] = async page => {
  if (!(can('sales') || can('purch'))) return fgDeny(page);
  const [pairs, parties, cash] = await Promise.all([db.rpc('netting_pairs', { p_company: S.cid }).catch(() => []), db.get('parties', { company_id: 'eq.' + S.cid, select: 'id,kind,name,disc_pct,disc_days', order: 'name' }), fgCash()]);
  const pm = {}; parties.forEach(p => pm[p.id] = p);
  const withTerms = parties.filter(p => n0(p.disc_pct) > 0).map(p => p.id), since = CPM.addD(today(), -365);
  const [bills, invs] = withTerms.length ? await Promise.all([db.get('purchase_bills', { company_id: 'eq.' + S.cid, status: 'eq.posted', party_id: 'in.(' + withTerms.join(',') + ')', date: 'gte.' + since, select: 'id,no,date,total,party_id', order: 'date.desc' }),
    db.get('sales_invoices', { company_id: 'eq.' + S.cid, status: 'eq.posted', party_id: 'in.(' + withTerms.join(',') + ')', date: 'gte.' + since, select: 'id,no,date,total,party_id', order: 'date.desc' })]) : [[], []];
  const paid = Object.assign({}, await paidMap(DOCS.purchases, bills.map(b => b.id)), await paidMap(DOCS.sales, invs.map(i => i.id)));
  const open = bills.map(b => Object.assign({ k: 'bill' }, b)).concat(invs.map(i => Object.assign({ k: 'inv' }, i))).filter(d => !n0(paid[d.id]) && CPM.addD(d.date, n0(pm[d.party_id].disc_days)) >= today() && (d.k === 'bill' ? can('purch') : can('sales')));
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('المقاصة وخصم السداد المبكر'))}</h1></div><button class="btn" id="ntt">${esc(tr('شروط خصم السداد المبكر'))}</button></div>
    <div class="card"><h2>${esc(tr('مقاصة العميل والمورد نفسه'))}</h2><p class="small muted">${esc(tr('عميل ومورد يجمعهما رقم ضريبي أو سجل تجاري واحد ولهما أرصدة مفتوحة: تُقفل فواتيره وفواتيرنا الأقدم أولا بالمبلغ المتفق عليه، بقيد على الذمم المدينة والدائنة.'))}</p>
      ${tbl([{ t: 'الطرف', h: r => esc(r.name) }, { t: 'له علينا (مورد)', r: 1, h: r => money(r.ap) }, { t: 'لنا عليه (عميل)', r: 1, h: r => money(r.ar) }, { t: '', h: r => `<button class="btn sm" data-nt="${r.customer}:${r.supplier}">${esc(tr('مقاصة'))}</button>` }], pairs, { empty: 'لا يوجد طرف له رصيد مدين ودائن معا', page: false })}</div>
    <div class="card"><h2>${esc(tr('مستندات داخل مدة خصم السداد المبكر'))}</h2><p class="small muted">${esc(tr('الخصم بعد التوريد يغيّر مقابل التوريد: إذا اقتضى تعديل ضريبة القيمة المضافة يصدر به إشعار دائن أو مدين وفق اللائحة التنفيذية لنظام ضريبة القيمة المضافة، يقيده محاسبك.'))}</p>
      ${tbl([{ t: 'المستند', h: d => `<span class="num">${esc(d.no)}</span> ${esc(tr(d.k === 'bill' ? 'فاتورة مورد' : 'فاتورة مبيعات'))}` }, { t: 'الطرف', h: d => esc(pm[d.party_id].name) }, { t: 'الإجمالي', r: 1, h: d => money(d.total) }, { t: 'الخصم', h: d => `<span class="num">${pm[d.party_id].disc_pct}% ${esc(tr('حتى'))} ${CPM.addD(d.date, n0(pm[d.party_id].disc_days))}</span>` },
        { t: '', h: d => `<button class="btn sm" data-pd="${d.id}">${esc(tr(d.k === 'bill' ? 'سداد بالخصم' : 'تحصيل بالخصم'))}</button>` }], open, { empty: 'لا توجد مستندات داخل مدة الخصم', page: false })}</div>`;
  const bo = cash.map(a => opt(a.code, a.code + ' · ' + a.name, '1120')).join('');
  $$('[data-nt]', page).forEach(x => x.onclick = () => { const [c, s] = x.dataset.nt.split(':'), r = pairs.find(p => p.customer === c);
    modal(tr('مقاصة') + ' · ' + r.name, `<div class="fg">${field('المبلغ', inp('a', r2(Math.min(n0(r.ar), n0(r.ap))), 'type="number" step="0.01" min="0.01"'))}${field('التاريخ', `<input type="date" name="d" value="${today()}" max="${today()}">`)}${field('مرجع اتفاق المقاصة', inp('n', '', 'required'), 'wide')}</div>`,
      { ok: 'مقاصة', onOk: async f => { await db.rpc('party_netting', { p_company: S.cid, p_customer: c, p_supplier: s, p_amount: +f.a, p_date: f.d, p_note: f.n }); toast(tr('تمت المقاصة')); route(); } }); });
  $$('[data-pd]', page).forEach(x => x.onclick = async () => { const i = await db.rpc('early_disc_info', { p_company: S.cid, p_doc: x.dataset.pd, p_date: today() });
    modal(tr('سداد مبكر بخصم'), `<p>${esc(tr('المتبقي'))} <b class="num">${money(i.remaining)}</b> · ${esc(tr('الخصم'))} <b class="num">${money(i.discount)}</b> · ${esc(tr('الصافي'))} <b class="num">${money(i.net)}</b></p>${field('من / إلى', `<select name="a">${bo}</select>`)}`,
      { ok: 'تسجيل', onOk: async f => { await db.rpc('pay_with_discount', { p_company: S.cid, p_doc: x.dataset.pd, p_date: today(), p_account: f.a }); toast(tr('تم')); route(); } }); });
  $('#ntt', page).onclick = () => { const ps = parties.filter(p => p.kind === 'supplier' ? can('purch') : can('sales'));
    modal(tr('شروط خصم السداد المبكر'), `${field('الطرف', `<select name="p">${ps.map(p => opt(p.id, p.name + (n0(p.disc_pct) ? ` (${p.disc_pct}% / ${p.disc_days})` : ''))).join('')}</select>`, 'wide')}<div class="fg">${field('نسبة الخصم %', inp('pc', '', 'type="number" step="0.01" min="0" max="50"'))}${field('خلال (أيام من تاريخ الفاتورة)', inp('d', '', 'type="number" min="0" max="365"'))}</div>
      <p class="small muted">${esc(tr('صفر لإلغاء الشرط. مثال: 2% خلال 10 أيام.'))}</p>`, { onOk: async f => { await db.rpc('party_terms_set', { p_party: f.p, p_pct: +f.pc || 0, p_days: +f.d || 0 }); toast(tr('تم الحفظ')); route(); } }); };
};

/* ---------- supplier statement reconciliation ---------- */
VIEWS['#/vendorrec'] = async (page, arg, q) => {
  if (!can('purch')) return fgDeny(page);
  const [sts, sup] = await Promise.all([db.get('vendor_stmts', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 50 }), db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.supplier', select: 'id,name', order: 'name' })]), pm = {}; sup.forEach(p => pm[p.id] = p.name);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مطابقة كشف حساب المورد'))}</h1><div class="muted small">${esc(tr('استورد كشف المورد (إكسل أو CSV بأعمدة: التاريخ، المرجع، مدين، دائن) فيُطابق بندا بندا مع فواتيره ومدفوعاتنا: ما لم يصلنا، وما لم يسجله، وفروق المبالغ.'))}</div></div><button class="btn pri" id="vrn">${esc(tr('+ كشف مورد'))}</button></div>
    ${tbl([{ t: 'المورد', h: s => esc(pm[s.party_id] || '') }, { t: 'حتى تاريخ', h: s => fdate(s.as_of) }, { t: 'رصيده عندنا', r: 1, h: s => money(s.our_balance) }, { t: 'رصيدنا عنده', r: 1, h: s => money(s.their_balance) }, { t: 'الفرق', r: 1, h: s => fgNum(n0(s.our_balance) - n0(s.their_balance)) }], sts, { onRow: true, empty: 'لا توجد كشوف' })}`;
  bindRows(page, sts, s => vendorRecView(s.id, pm[s.party_id]));
  $('#vrn', page).onclick = () => { const d = modal(tr('كشف حساب مورد'), `<div class="fg">${field('المورد', `<select name="p">${sup.map(p => opt(p.id, p.name)).join('')}</select>`)}${field('حتى تاريخ', `<input type="date" name="d" value="${today()}" max="${today()}">`)}${field('الرصيد الختامي في كشفه', inp('b', '', 'type="number" step="0.01" required'))}
      <div class="wide"><label for="vrf">${esc(tr('ملف الكشف'))}</label><input type="file" id="vrf" accept=".xlsx,.csv" required></div></div>`, {
    ok: 'مطابقة', onOk: async f => { const file = $('#vrf', d).files[0]; if (!file) throw new Error(tr('اختر الملف'));
      const { hdr, body } = await readSheetFile(file), h = hdr.map(x => String(x || '').toLowerCase().trim()), fi = re => h.findIndex(x => re.test(x));
      const cD = fi(/date|تاريخ/), cR = fi(/ref|doc|invoice|مرجع|رقم|مستند|فاتورة/), cDr = fi(/debit|مدين/), cCr = fi(/credit|دائن/);
      if (cD < 0 || (cDr < 0 && cCr < 0)) throw new Error(tr('لم نجد عمود التاريخ والمدين والدائن في الكشف'));
      const num = v => +String(v == null ? '' : v).replace(/[^\d.\-]/g, '') || 0, dt = v => { const s = String(v || '').trim(); let m;
        if ((m = /(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})/.exec(s))) return `${m[1]}-${m[2].padStart(2, '0')}-${m[3].padStart(2, '0')}`;
        if ((m = /(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})/.exec(s))) return `${m[3]}-${m[2].padStart(2, '0')}-${m[1].padStart(2, '0')}`; return null; };
      const lines = body.map(({ r }) => ({ date: dt(r[cD]), ref: cR >= 0 ? String(r[cR] || '') : '', debit: cDr >= 0 ? num(r[cDr]) : 0, credit: cCr >= 0 ? num(r[cCr]) : 0 })).filter(l => l.date && (l.debit || l.credit));
      const id = await db.rpc('vendor_stmt_create', { p_company: S.cid, p_party: f.p, p_as_of: f.d, p_their: +f.b, p_lines: lines, p_note: null }); route(); setTimeout(() => vendorRecView(id, pm[f.p]), 300); } }); };
};
async function vendorRecView(id, name) {
  const x = await db.rpc('vendor_stmt_result', { p_stmt: id }), st = { matched: ['مطابق', 'ok'], amount: ['فرق مبلغ', 'wait'], missing_ours: ['غير مسجل عندنا', 'bad'] };
  const d = modal(tr('مطابقة كشف') + ' · ' + (name || ''), `<p>${esc(tr('رصيده عندنا'))} <b class="num">${money(x.ours)}</b> · ${esc(tr('حسب كشفه'))} <b class="num">${money(x.their)}</b> · ${esc(tr('الفرق'))} ${fgNum(x.diff)}</p>
    <h3>${esc(tr('بنود كشفه'))}</h3>${tbl([{ t: 'التاريخ', h: l => fdate(l.date) }, { t: 'المرجع', h: l => esc(l.ref || '') }, { t: 'مدين', r: 1, h: l => n0(l.debit) ? money(l.debit) : '' }, { t: 'دائن', r: 1, h: l => n0(l.credit) ? money(l.credit) : '' },
      { t: 'عندنا', h: l => l.match_no ? `<span class="num">${esc(l.match_no)}</span>` : '—' }, { t: 'النتيجة', h: l => `<span class="badge ${(st[l.status] || [])[1] || ''}">${esc(tr((st[l.status] || [l.status])[0]))}</span>${n0(l.diff) ? ' ' + fgNum(l.diff) : ''}` }], x.lines, { page: false })}
    <h3>${esc(tr('مستنداتنا التي لم ترد في كشفه'))}</h3>${tbl([{ t: 'المستند', h: r => `<span class="num">${esc(r.no)}</span> ${esc(r.ref || '')}` }, { t: 'التاريخ', h: r => fdate(r.date) }, { t: 'النوع', h: r => esc(tr(r.kind === 'bill' ? 'فاتورة' : 'سداد')) }, { t: 'المبلغ', r: 1, h: r => money(r.amount) }], x.missing_theirs, { empty: 'لا يوجد', page: false })}<div id="vrff"></div>`, { wide: true });
  finFiles($('#vrff', d), 'vendor_stmt', id, 'purch', can('purch'));
}

/* ---------- segregation of duties ---------- */
VIEWS['#/sod'] = async page => {
  if (!has('owner', 'admin')) return fgDeny(page);
  const x = await db.rpc('sod_conflicts', { p_company: S.cid });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('تعارض الصلاحيات (فصل المهام)'))}</h1><div class="muted small">${esc(tr('من يجمع صلاحيتين يجب فصلهما، كإعداد القيد وترحيله، أو البيع والإلغاء. أزل إحدى الصلاحيتين من صفحة الصلاحيات، أو سجّل الضابط البديل إذا قبلت المخاطرة.'))}</div></div><a class="btn" href="#/permissions">${esc(tr('الصلاحيات'))}</a></div>
    ${tbl([{ t: 'المستخدم', h: r => esc(r.name || r.email || '') + `<div class="small muted" dir="ltr">${esc(r.email || '')}</div>` }, { t: 'الدور', h: r => esc(tr(ROLE_AR && ROLE_AR[r.role] || r.role)) }, { t: 'التعارض', h: r => esc(tr(r.label)) },
      { t: 'الضابط البديل', h: r => r.accepted ? `<span class="badge ok">${esc(tr('مقبول'))}</span> <span class="small">${esc(r.accepted)}</span>` : `<button class="btn sm" data-sa="${r.user}:${r.rule}">${esc(tr('قبول المخاطرة'))}</button>` }], x.rows, { empty: 'لا توجد تعارضات' })}
    <p class="small muted">${esc(tr('المالك والمدير العام يملكان كل الصلاحيات بطبيعة دورهما'))}: ${x.full.map(u => esc(u.email || '')).join('، ')}</p>`;
  $$('[data-sa]', page).forEach(b => b.onclick = () => { const [u, r] = b.dataset.sa.split(':');
    modal(tr('قبول المخاطرة'), field('الضابط البديل (مثلا: يراجع المالك القيود شهريا)', '<textarea name="n" rows="2" required></textarea>', 'wide'), { onOk: async f => { await db.rpc('sod_accept', { p_company: S.cid, p_user: u, p_rule: r, p_note: f.n }); route(); } }); });
};

/* ---------- zakat and tax books ---------- */
/* 0306: Income Tax Law Art. 17: each group's remaining value and depreciation, the assets inside it, and the difference from the books */
async function bkTaxDep(b, ye) {
  const x = await db.rpc('tax_dep_calc', { p_company: S.cid, p_year_end: ye }), ed = can('je');
  b.innerHTML = `<div class="card"><h2>${esc(tr('الإهلاك الضريبي (نظام ضريبة الدخل، م17)'))}</h2><p class="small muted">${esc(tr('المتبقي = متبقي السنة السابقة بعد إهلاكها + 50% من تكلفة ما وُضع في الخدمة هذه السنة والسابقة − 50% من تعويضات ما استُبعد فيهما. القسط = المتبقي × نسبة المجموعة. ما يزيد من التعويضات على المتبقي يُضاف إلى الدخل. الأرض لا تُهلك فلا تُربط بمجموعة.'))}</p>
      ${x.ungrouped ? `<div class="note warn small">${esc(tr('أصول فئتها بلا مجموعة ضريبية ولا تدخل الحساب'))}: <b class="num">${x.ungrouped}</b> · <a href="#/assetops">${esc(tr('فئات الأصول'))}</a></div>` : ''}
      ${tbl([{ t: 'المجموعة', h: g => `<span class="num">${g.grp}</span> ${esc(g.name)}` }, { t: 'النسبة %', r: 1, h: g => g.rate == null ? '—' : `<span class="num">${+g.rate}</span>` }, { t: 'متبقي أول السنة', r: 1, h: g => money(g.open) }, { t: 'إضافات السنة', r: 1, h: g => money(g.add) }, { t: 'إضافات السابقة', r: 1, h: g => money(g.add_prev) }, { t: 'تعويضات', r: 1, h: g => money(n0(g.disp) + n0(g.disp_prev)) }, { t: 'المتبقي للحساب', r: 1, h: g => money(g.base) }, { t: 'الإهلاك الضريبي', r: 1, h: g => `<b>${money(g.dep)}</b>` }, { t: 'متبقي آخر السنة', r: 1, h: g => money(g.close) },
        ...(ed ? [{ t: '', h: g => `<button type="button" class="btn sm" data-tgo="${g.grp}">${esc(tr('رصيد افتتاحي'))}</button>` }] : [])], x.groups, { empty: 'لا توجد مجموعات', page: false, search: false })}
      <p>${esc(tr('الإهلاك المحاسبي للسنة'))} <b class="num">${money(x.book_dep)}</b> · ${esc(tr('الإهلاك الضريبي'))} <b class="num">${money(x.tax_dep)}</b>${n0(x.excess) ? ` · ${esc(tr('زيادة التعويضات تضاف للدخل'))} <b class="num">${money(x.excess)}</b>` : ''} · ${esc(tr('الفرق'))} <b class="num">${money(x.diff)}</b></p>
      ${ed ? `<div class="row" style="gap:6px;flex-wrap:wrap"><button type="button" class="btn sm" id="tds">${esc(tr('إضافة مجموعات المادة 17'))}</button><button type="button" class="btn sm" id="bkg">${esc(tr('+ مجموعة'))}</button>${x.groups.length ? `<button type="button" class="btn sm pri" id="tdb">${esc(tr('تسجيل الفرق في دفتر الضريبة'))}</button>` : ''}</div>` : ''}</div>
    <div class="card"><h2>${esc(tr('سجل الأصول الضريبي'))}</h2>${tbl([{ t: 'الأصل', h: a => `<span class="num">${esc(a.code)}</span> ${esc(a.name)}` }, { t: 'المجموعة', h: a => a.grp ? `<span class="num">${a.grp}</span>` : '—' }, { t: 'تاريخ الاقتناء', h: a => fdate(a.acquired) }, { t: 'التكلفة', r: 1, h: a => money(a.cost) }, { t: 'يدخل المجموعة هذه السنة', r: 1, h: a => money(a.in_year) }, { t: 'تعويض الاستبعاد', r: 1, h: a => a.disposed ? money(a.proceeds) : '—' }, { t: 'الإهلاك المحاسبي', r: 1, h: a => money(a.book_dep) }, { t: 'القيمة الدفترية', r: 1, h: a => money(a.nbv) }], x.assets, { empty: 'لا توجد أصول' })}</div>`;
  if (!ed) return;
  $('#tds', b).onclick = () => busy($('#tds', b), async () => { try { await db.rpc('tax_groups_seed', { p_company: S.cid }); route(); } catch (e) { toast(e.message); } });
  if ($('#tdb', b)) $('#tdb', b).onclick = () => busy($('#tdb', b), async () => { try { await db.rpc('tax_dep_to_book', { p_company: S.cid, p_year_end: ye }); toast(tr('سُجل الفرق المؤقت في دفتر الضريبة')); route(); } catch (e) { toast(e.message); } });
  $$('[data-tgo]', b).forEach(i => i.onclick = () => { const g = x.groups.find(z => z.grp === +i.dataset.tgo); modal(tr('متبقي المجموعة من آخر إقرار خارج وعد') + ' · ' + g.grp, `<div class="fg">${field('نهاية السنة المالية', `<input type="date" name="d" value="${g.opening_on || fgYearAgo(ye)}">`)}${field('المتبقي في نهايتها بعد الإهلاك', inp('v', g.opening == null ? '' : g.opening, 'type="number" step="0.01" min="0"'))}</div>`,
    { onOk: async f => { await db.rpc('tax_dep_open_set', { p_company: S.cid, p_grp: g.grp, p_year_end: f.d, p_value: f.v === '' ? null : +f.v }); route(); } }); });
}
VIEWS['#/books'] = async (page, arg, q) => {
  if (!can('reports')) return fgDeny(page);
  const fy = (S.company || {}).fy_end_month || 12, y = +today().slice(0, 4), d0 = new Date(y, fy, 0), ye0 = `${d0.getFullYear()}-${String(d0.getMonth() + 1).padStart(2, '0')}-${String(d0.getDate()).padStart(2, '0')}`;
  const book = q.get('b') === 'tax' ? 'tax' : 'zakat', ye = q.get('y') || (ye0 > today() ? fgYearAgo(ye0) : ye0), x = await db.rpc('book_view', { p_company: S.cid, p_book: book, p_year_end: ye });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الدفاتر الزكوية والضريبية'))}</h1><div class="muted small">${esc(tr('الدفتر المحاسبي هو الأساس، ولكل من الزكاة والضريبة سجل فروق لكل سنة مالية (دائمة أو مؤقتة) يعطي الربح المعدل. النسب والأحكام يقرها محاسبك من النظام واللائحة.'))}</div></div>
      <div class="row"><select id="bkb" style="width:auto">${opt('zakat', tr('دفتر الزكاة'), book)}${opt('tax', tr('دفتر ضريبة الدخل'), book)}</select><input type="date" id="bky" value="${ye}" style="width:auto"></div></div>
    <div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(170px,1fr))"><div class="card"><div class="muted small">${esc(tr('الربح المحاسبي'))}</div><b class="num">${money(x.book_profit)}</b></div><div class="card"><div class="muted small">${esc(tr('الفروق'))}</div><b class="num">${money(x.adjustments)}</b></div>
      <div class="card"><div class="muted small">${esc(tr('الربح المعدل'))}</div><b class="num">${money(x.adjusted_profit)}</b></div><div class="card"><div class="muted small">${esc(tr('الإهلاك المحاسبي المحمل'))}</div><b class="num">${money(x.book_depreciation)}</b></div><div class="card"><div class="muted small">${esc(tr('المخصصات المحملة'))}</div><b class="num">${money(x.provisions)}</b></div></div>
    <div class="card"><div class="row" style="justify-content:space-between"><h2 style="margin:0">${esc(tr('سجل الفروق'))}</h2>${can('je') ? `<button class="btn sm" id="bkn">${esc(tr('+ فرق'))}</button>` : ''}</div>
      ${tbl([{ t: 'البيان', h: r => esc(r.label) }, { t: 'النوع', h: r => esc(tr(r.kind === 'permanent' ? 'دائم' : 'مؤقت')) }, { t: 'المبلغ (+ يضاف، − يخصم)', r: 1, h: r => fgNum(r.amount) }, { t: '', h: r => can('je') ? `<button class="btn sm" data-bd="${r.id}">${esc(tr('حذف'))}</button>` : '' }], x.rows, { empty: 'لا توجد فروق', page: false })}</div>
    ${book === 'tax' ? '<div id="bkt"></div>' : ''}`;
  if (book === 'tax') await bkTaxDep($('#bkt', page), ye).catch(e => showErr($('#bkt', page), e));
  const go = () => location.hash = '#/books?' + qs({ b: $('#bkb', page).value, y: $('#bky', page).value }); $('#bkb', page).onchange = go; $('#bky', page).onchange = go;
  if ($('#bkn', page)) $('#bkn', page).onclick = () => modal(tr('فرق في الدفتر'), `<div class="fg">${field('البيان', inp('l', '', 'required'), 'wide')}${field('المبلغ (+ يضاف للربح، − يخصم)', inp('a', '', 'type="number" step="0.01" required'))}${field('النوع', `<select name="k">${opt('temporary', tr('مؤقت'))}${opt('permanent', tr('دائم'))}</select>`)}${field('ملاحظة', inp('n'), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('book_adj_save', { p_company: S.cid, p_doc: { book, year_end: ye, label: f.l, amount: +f.a, kind: f.k, note: blank(f.n) } }); route(); } });
  $$('[data-bd]', page).forEach(b => b.onclick = async () => { await db.rpc('book_adj_delete', { p_id: b.dataset.bd }); route(); });
  if ($('#bkg', page)) $('#bkg', page).onclick = () => modal(tr('مجموعة إهلاك ضريبي'), `<div class="fg">${field('الرقم (1–9)', inp('g', '', 'type="number" min="1" max="9" required'))}${field('الاسم', inp('n', '', 'required'))}${field('النسبة السنوية %', inp('r', '', 'type="number" step="0.01" min="0" max="100"'))}</div>`,
    { onOk: async f => { await db.rpc('tax_group_set', { p_company: S.cid, p_grp: +f.g, p_name: f.n, p_rate: blank(f.r) }); route(); } });
};

/* ---------- the auditor pack (company side) ---------- */
VIEWS['#/auditpack'] = async (page, arg, q) => {
  if (!(can('reports') || has('owner', 'admin', 'finance'))) return fgDeny(page);
  const t = q.get('t') || 'req';
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('حزمة المدقق الخارجي'))}</h1><div class="muted small">${esc(tr('طلبات المدقق ومستنداتها، والقيود التي يقترحها، والجداول التفصيلية لكل بند، وخطابات المصادقة. صلاحية اطلاع المدقق تُمنح من صفحة المدقق الخارجي.'))}</div></div><a class="btn" href="#/audit">${esc(tr('المدقق الخارجي'))}</a></div>
    ${fgSeg([['req', 'طلبات المدقق'], ['adj', 'القيود المقترحة'], ['lead', 'الجداول التفصيلية'], ['conf', 'خطابات المصادقة']], t, '#/auditpack')}<div id="apb"></div>`;
  const b = $('#apb', page);
  try {
    if (t === 'req') { const [rs, mem] = await Promise.all([db.get('audit_requests', { company_id: 'eq.' + S.cid, order: 'created_at' }), db.rpc('company_members', { p_company: S.cid }).catch(() => [])]); const un = id => { const x = (mem || []).find(u => u.user_id === id); return x ? (x.name || x.email) : ''; };
      const ST = { open: ['مطلوب', 'bad'], ready: ['جاهز للمدقق', 'wait'], accepted: ['قبله المدقق', 'ok'] };
      b.innerHTML = `<button class="btn pri" id="arq">${esc(tr('+ طلب'))}</button>${tbl([{ t: 'الطلب', h: r => esc(r.title) + (r.by_auditor ? ` <span class="badge">${esc(tr('من المدقق'))}</span>` : '') + (r.detail ? `<div class="small muted">${esc(r.detail)}</div>` : '') }, { t: 'الموعد', h: r => fdate(r.due) }, { t: 'المسؤول', h: r => esc(un(r.assignee)) },
        { t: 'الحالة', h: r => `<span class="badge ${ST[r.status][1]}">${esc(tr(ST[r.status][0]))}</span>${r.auditor_note ? `<div class="small">${esc(r.auditor_note)}</div>` : ''}` }, { t: 'المستندات', h: r => `<span data-af="${r.id}"></span>` },
        { t: '', h: r => r.status === 'open' ? `<button class="btn sm" data-ar="${r.id}">${esc(tr('جاهز'))}</button>` : '' }], rs, { empty: 'لا توجد طلبات', page: false })}`;
      $$('[data-af]', b).forEach(s => finFiles(s, 'audit_req', s.dataset.af, 'finance', true));
      $$('[data-ar]', b).forEach(x => x.onclick = () => busy(x, async () => { await db.rpc('audit_req_save', { p_company: S.cid, p_doc: { id: x.dataset.ar, status: 'ready' } }); route(); }));
      $('#arq', b).onclick = () => modal(tr('طلب مستندات للمدقق'), `<div class="fg">${field('الطلب', inp('t', '', 'required'), 'wide')}${field('التفاصيل', '<textarea name="d" rows="2"></textarea>', 'wide')}${field('الموعد', '<input type="date" name="due">')}${field('المسؤول', `<select name="a"><option value="">—</option>${(mem || []).map(u => opt(u.user_id, u.name || u.email)).join('')}</select>`)}</div>`,
        { onOk: async f => { await db.rpc('audit_req_save', { p_company: S.cid, p_doc: { title: f.t, detail: f.d, due: blank(f.due), assignee: blank(f.a) } }); route(); } }); }
    if (t === 'adj') { const xs = await db.get('audit_adjustments', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), ok = has('owner', 'admin', 'finance') && can('jepost');
      b.innerHTML = tbl([{ t: 'التاريخ', h: x => fdate(x.date) }, { t: 'البيان', h: x => esc(x.memo) + `<div class="small">${x.lines.map(l => `<span class="num">${esc(l.a)}</span> ${n0(l.d) ? tr('مدين') + ' ' + moneyN(l.d) : tr('دائن') + ' ' + moneyN(l.c)}`).join(' · ')}</div>` },
        { t: 'الحالة', h: x => x.status === 'proposed' ? (ok ? `<button class="btn sm pri" data-aok="${x.id}">${esc(tr('قبول وترحيل'))}</button> <button class="btn sm" data-ano="${x.id}">${esc(tr('رفض'))}</button>` : `<span class="badge wait">${esc(tr('مقترح'))}</span>`) : `<span class="badge ${x.status === 'accepted' ? 'ok' : 'bad'}">${esc(tr(x.status === 'accepted' ? 'رُحّل' : 'مرفوض'))}</span> ${esc(x.reason || '')}` }], xs, { empty: 'لم يقترح المدقق قيودا' });
      $$('[data-aok]', b).forEach(x => x.onclick = () => busy(x, async () => { try { await db.rpc('audit_adj_decide', { p_id: x.dataset.aok, p_accept: true }); toast(tr('رُحّل القيد')); route(); } catch (e) { toast(e.message); } }));
      $$('[data-ano]', b).forEach(x => x.onclick = () => modal(tr('رفض القيد المقترح'), field('السبب', '<textarea name="r" rows="2" required></textarea>', 'wide'), { ok: 'رفض', onOk: async f => { await db.rpc('audit_adj_decide', { p_id: x.dataset.ano, p_accept: false, p_reason: f.r }); route(); } })); }
    if (t === 'lead') { const to = q.get('to') || today(), from = q.get('from') || fyStart(to), rows = await db.rpc('lead_schedule', { p_company: S.cid, p_from: from, p_to: to });
      b.innerHTML = `<form id="lsf" class="row" style="gap:6px"><input type="date" name="from" value="${from}" style="width:auto"><input type="date" name="to" value="${to}" style="width:auto"><button class="btn">${esc(tr('عرض'))}</button><button type="button" class="btn" id="lsx">Excel</button></form><div id="lst">${leadTable(rows)}</div>`;
      $('#lsf', b).onsubmit = e => { e.preventDefault(); const f = formData(e.target); location.hash = '#/auditpack?' + qs({ t: 'lead', from: f.from, to: f.to }); };
      $('#lsx', b).onclick = () => tablesXlsx($('#lst', b), tr('الجداول التفصيلية') + ' ' + to); }
    if (t === 'conf') { const d = q.get('d') || lastMonthEnd(), k = q.get('k') || 'customer', rows = await db.rpc('confirm_balances', { p_company: S.cid, p_as_of: d, p_kind: k });
      b.innerHTML = `<div class="row" style="gap:6px"><select id="cfk" style="width:auto">${[['customer', 'العملاء'], ['supplier', 'الموردون'], ['bank', 'البنوك']].map(([x, l]) => opt(x, tr(l), k)).join('')}</select><input type="date" id="cfd" value="${d}" style="width:auto"><button class="btn pri" id="cfp">${esc(tr('طباعة الخطابات'))}</button></div>
        ${tbl([{ t: 'الطرف', h: r => esc(r.name) + (r.code ? ` <span class="num">${esc(r.code)}</span>` : '') }, { t: 'الرصيد', r: 1, h: r => fgNum(r.balance) }], rows, { empty: 'لا توجد أرصدة', page: false })}`;
      const go = () => location.hash = '#/auditpack?' + qs({ t: 'conf', k: $('#cfk', b).value, d: $('#cfd', b).value }); $('#cfk', b).onchange = go; $('#cfd', b).onchange = go;
      $('#cfp', b).onclick = () => { const co = S.company || {}, doc = document.createElement('div'); doc.className = 'pdoc';
        doc.innerHTML = rows.map(r => `<section style="page-break-after:always;padding:10mm">${printHead(tr('طلب مصادقة رصيد'))}<p>${esc(tr('إلى'))}: <b>${esc(r.name)}</b>${r.address ? '<br>' + esc(r.address) : ''}</p>
          <p>${esc(tr('لأغراض تدقيق القوائم المالية لمنشأتنا، نرجو التكرم بتأكيد رصيد حسابنا لديكم كما في'))} <b class="num">${esc(d)}</b> ${esc(tr('مباشرة إلى مدققنا الخارجي.'))}</p>
          <p>${esc(tr('الرصيد حسب سجلاتنا'))}: <b class="num">${money(Math.abs(n0(r.balance)))}</b> ${esc(tr(k === 'supplier' ? '(دائن لكم)' : k === 'customer' ? '(مدين علينا لكم)' : ''))}</p>
          <p>${esc(tr('☐ الرصيد صحيح'))}<br>${esc(tr('☐ الرصيد غير صحيح، والرصيد حسب سجلاتنا:'))} ................</p><p>${esc(tr('الاسم والتوقيع والختم'))}: ......................................</p><p class="small">${esc(co.name || '')}</p></section>`).join('');
        printWith(doc, '@page{size:A4;margin:12mm}'); }; }
  } catch (e) { showErr(b, e); }
};
const leadTable = rows => { const g = {}; rows.forEach(r => (g[r.line] = g[r.line] || { name: r.line_name, rows: [] }).rows.push(r));
  return Object.values(g).map(x => `<h3>${esc(x.name)}</h3>${tbl([{ t: 'الحساب', h: r => `<span class="num">${esc(r.code)}</span> ${esc(r.name)}` }, { t: 'أول الفترة', r: 1, h: r => money(r.open) }, { t: 'مدين', r: 1, h: r => money(r.debit) }, { t: 'دائن', r: 1, h: r => money(r.credit) }, { t: 'آخر الفترة', r: 1, h: r => money(r.close) }], x.rows, { page: false, search: false })}`).join('') || esc(tr('لا توجد حركات')); };

// the auditor's portal: his requests (with the company's files), proposed entries and lead schedules
function auditorExtra(box, accessOf) {
  if (!box) return;
  box.insertAdjacentHTML('beforeend', `<div class="row" style="gap:6px;flex-wrap:wrap;margin-top:8px"><button class="btn" id="axr">${esc(tr('طلبات المستندات'))}</button><button class="btn" id="axl">${esc(tr('الجداول التفصيلية'))}</button><button class="btn" id="axp">${esc(tr('القيود المقترحة'))}</button></div>`);
  const out = $('#auv');
  $('#axr', box).onclick = async () => { try { const rs = await db.rpc('auditor_requests', { p_access: accessOf() });
    out.innerHTML = `<button class="btn sm pri" id="axn">${esc(tr('+ طلب'))}</button>${tbl([{ t: 'الطلب', h: r => esc(r.title) + (r.detail ? `<div class="small muted">${esc(r.detail)}</div>` : '') }, { t: 'الموعد', h: r => fdate(r.due) }, { t: 'الحالة', h: r => esc(tr({ open: 'مطلوب', ready: 'جاهز', accepted: 'مقبول' }[r.status])) + (r.company_note ? `<div class="small">${esc(r.company_note)}</div>` : '') },
      { t: 'المستندات', h: r => r.files.map(f => `<button class="btn sm" data-axf="${f.id}">📎 ${esc(f.name)}</button>`).join(' ') }, { t: '', h: r => r.status === 'ready' ? `<button class="btn sm" data-axa="${r.id}">${esc(tr('قبول'))}</button>` : '' }], rs, { empty: 'لا توجد طلبات', page: false })}`;
    $$('[data-axf]', out).forEach(b => b.onclick = () => archOpen(b.dataset.axf));
    $$('[data-axa]', out).forEach(b => b.onclick = async () => { await db.rpc('auditor_req_note', { p_access: accessOf(), p_req: b.dataset.axa, p_accept: true, p_note: null }); $('#axr', box).click(); });
    $('#axn', out).onclick = () => modal(tr('طلب مستندات'), `<div class="fg">${field('الطلب', inp('t', '', 'required'), 'wide')}${field('التفاصيل', '<textarea name="d" rows="2"></textarea>', 'wide')}${field('الموعد', '<input type="date" name="due">')}</div>`,
      { onOk: async f => { await db.rpc('auditor_req_add', { p_access: accessOf(), p_title: f.t, p_detail: f.d, p_due: blank(f.due) }); $('#axr', box).click(); } });
  } catch (e) { toast(e.message); } };
  $('#axl', box).onclick = async () => { try { const x = await db.rpc('auditor_lead', { p_access: accessOf() }); out.innerHTML = `<b>${esc(x.company)} · <span class="num">${esc(x.from)} → ${esc(x.to)}</span></b> <button class="btn sm" id="axlx">Excel</button><div id="axlt">${leadTable(x.rows)}</div>`;
    $('#axlx', out).onclick = () => tablesXlsx($('#axlt', out), tr('الجداول التفصيلية')); } catch (e) { toast(e.message); } };
  $('#axp', box).onclick = async () => { try { const xs = await db.rpc('auditor_proposals', { p_access: accessOf() });
    out.innerHTML = `<button class="btn sm pri" id="axq">${esc(tr('+ قيد مقترح'))}</button>${tbl([{ t: 'التاريخ', h: x => fdate(x.date) }, { t: 'البيان', h: x => esc(x.memo) }, { t: 'الحالة', h: x => esc(tr({ proposed: 'مقترح', accepted: 'رُحّل', rejected: 'مرفوض' }[x.status])) + (x.reason ? ' · ' + esc(x.reason) : '') + (x.entry ? ` <span class="num">${esc(x.entry)}</span>` : '') }], xs, { empty: 'لا توجد قيود مقترحة', page: false })}`;
    $('#axq', out).onclick = () => { const row = () => `<tr><td><input data-a dir="ltr" maxlength="10" style="width:100px" aria-label="${esc(tr('الحساب'))}"></td><td><input data-d type="number" step="0.01" min="0" style="width:110px" aria-label="${esc(tr('مدين'))}"></td><td><input data-c type="number" step="0.01" min="0" style="width:110px" aria-label="${esc(tr('دائن'))}"></td></tr>`;
      const d = modal(tr('قيد تسوية مقترح'), `<div class="fg">${field('التاريخ', '<input type="date" name="d" required>')}${field('البيان', inp('m', '', 'required'), 'wide')}</div><table class="lines"><thead><tr><th>${esc(tr('رمز الحساب'))}</th><th>${esc(tr('مدين'))}</th><th>${esc(tr('دائن'))}</th></tr></thead><tbody id="axj">${row()}${row()}${row()}</tbody></table>`,
        { wide: true, onOk: async f => { const ls = $$('#axj tr', d).map(r => ({ a: $('[data-a]', r).value.trim(), d: +$('[data-d]', r).value || 0, c: +$('[data-c]', r).value || 0 })).filter(l => l.a && (l.d || l.c));
          await db.rpc('auditor_propose', { p_access: accessOf(), p_date: f.d, p_memo: f.m, p_lines: ls }); $('#axp', box).click(); } }); };
  } catch (e) { toast(e.message); } };
}
