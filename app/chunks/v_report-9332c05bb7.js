void 'v';   // not strict, as inside the page
/* ===== interactive management report (0171, #/report): any period, compared with the one before or last year, by branch and
   department, each user seeing only his sections (my_report / report_sections); charts show their values on hover and open
   the bucket they stand for; every figure and row leads to its screen or record ===== */
const RP_SEC = [['exec', 'لوحة الإدارة التنفيذية'], ['hr', 'الموارد البشرية'], ['fin', 'المالية'], ['sales', 'المبيعات'], ['purch', 'المشتريات'], ['stock', 'المخزون'], ['proj', 'المشاريع'], ['forecast', 'التنبيهات التنبؤية']];
const RP_KIND = [['week', 'أسبوعي'], ['month', 'شهري'], ['quarter', 'ربعي'], ['half', 'نصف سنوي'], ['year', 'سنوي'], ['custom', 'فترة محددة']];
const RP_REQ = { leave: 'إجازة', permit: 'استئذان', cert: 'تعريف', advance: 'سلفة', expense: 'مصروف', purchase: 'شراء', trip: 'رحلة عمل', ticket: 'تذكرة', loan: 'قرض', overtime: 'عمل إضافي', remote: 'عمل عن بعد', move: 'نقل أو ترقية', resign: 'استقالة', custody: 'عهدة', other: 'أخرى' };
const RP_DOC = { iqama: 'إقامة', work_permit: 'رخصة عمل', passport: 'جواز', national_id: 'هوية', health: 'شهادة صحية', driving: 'رخصة قيادة' };
const RP_C = ['#217FE1', '#81988C', '#C9B27B', '#ef4444', '#8b5cf6'];
const rpEom = (y, m) => new Date(Date.UTC(y, m, 0)).toISOString().slice(0, 10);
// the period of a kind that holds the date d: quarters, halves and years follow the company's fiscal year (0304, rptpure.js)
function rpPeriod(kind, d) { return RPX.period(kind, d, n0((S.company || {}).fy_end_month) || 12); }
const rpLabel = (w, step) => { const y = w.slice(0, 4), m = +w.slice(5, 7), M = LANG === 'en' ? ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'] : ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
  return step === 'week' ? w.slice(5).replace('-', '/') : step === 'month' ? M[m - 1] + ' ' + y.slice(2) : step === 'quarter' ? 'Q' + (Math.floor((m - 1) / 3) + 1) + ' ' + y : step === 'half' ? (m <= 6 ? 'H1 ' : 'H2 ') + y : y; };
const rpChg = (c, p) => { c = n0(c); p = n0(p); return p === 0 ? null : Math.round((c - p) / Math.abs(p) * 100); };

// one floating tooltip for every [data-tip] in the report (mouse, pen, touch and keyboard focus)
function rpTips(root) {
  let tip = $('#rptip'); if (!tip) { tip = document.createElement('div'); tip.id = 'rptip'; tip.className = 'rptip'; tip.hidden = true; tip.setAttribute('role', 'tooltip'); document.body.appendChild(tip); }
  const show = (t, x, y) => { tip.textContent = t.dataset.tip; tip.hidden = false; const w = tip.offsetWidth, h = tip.offsetHeight;
    tip.style.left = Math.max(8, Math.min(innerWidth - w - 8, x + 12)) + 'px'; tip.style.top = Math.max(8, Math.min(innerHeight - h - 8, y + 14)) + 'px'; };
  root.addEventListener('pointermove', e => { const t = e.target.closest && e.target.closest('[data-tip]'); if (t) show(t, e.clientX, e.clientY); else tip.hidden = true; });
  root.addEventListener('pointerleave', () => { tip.hidden = true; });
  root.addEventListener('focusin', e => { const t = e.target.closest && e.target.closest('[data-tip]'); if (t) { const r = t.getBoundingClientRect(); show(t, r.left + r.width / 2, r.top); } });
  root.addEventListener('focusout', () => { tip.hidden = true; });
}

// a trend chart (bars or lines) over the report's buckets; each column shows all its values on hover and opens that bucket
function rpChart(ser, keys, step, { type = 'bar', fmt = money, h = 200 } = {}) {
  if (!ser || !ser.length) return `<p class="muted small">${esc(tr('لا توجد بيانات'))}</p>`;
  const W = 640, pad = 46, base = h - 20, plot = h - 36, gw = (W - pad) / ser.length;
  const vals = ser.flatMap(s => keys.map(k => n0(s[k[0]]))), max = Math.max(1, ...vals), min = Math.min(0, ...vals), rng = max - min || 1, Y = v => base - (n0(v) - min) / rng * plot;
  const grid = [0, .5, 1].map(f => { const v = min + rng * f, y = Y(v);
    return `<line x1="${pad}" y1="${y.toFixed(1)}" x2="${W}" y2="${y.toFixed(1)}" stroke="var(--line)" stroke-width="${f ? .5 : 1}" ${f ? 'stroke-dasharray="3 3"' : ''}/><text x="${pad - 4}" y="${(y + 3).toFixed(1)}" text-anchor="end" font-size="9" fill="var(--muted)">${esc(kfmt(v))}</text>`; }).join('');
  let marks = '';
  if (type === 'bar') { const bw = Math.max(3, (gw - 10) / keys.length);
    marks = ser.map((s, i) => keys.map(([k, , c], j) => { const v = n0(s[k]), y0 = Y(Math.max(0, v)), y1 = Y(Math.min(0, v));
      return `<rect x="${(pad + i * gw + 5 + j * bw).toFixed(1)}" y="${y0.toFixed(1)}" width="${(bw - 2).toFixed(1)}" height="${Math.max(1, y1 - y0).toFixed(1)}" rx="2" fill="${c}"/>`; }).join('')).join(''); }
  else marks = keys.map(([k, , c]) => `<polyline fill="none" stroke="${c}" stroke-width="2" stroke-linejoin="round" points="${ser.map((s, i) => `${(pad + i * gw + gw / 2).toFixed(1)},${Y(s[k]).toFixed(1)}`).join(' ')}"/>`
    + ser.map((s, i) => `<circle cx="${(pad + i * gw + gw / 2).toFixed(1)}" cy="${Y(s[k]).toFixed(1)}" r="2.6" fill="${c}"/>`).join('')).join('');
  const lab = ser.length > 9 ? 2 : 1;
  const hit = ser.map((s, i) => `<rect class="rphit" x="${(pad + i * gw).toFixed(1)}" y="0" width="${gw.toFixed(1)}" height="${h - 14}" fill="transparent" tabindex="0" role="button" data-w="${s.w}"
      data-tip="${esc(rpLabel(s.w, step) + '\n' + keys.map(([k, l]) => tr(l) + ': ' + fmt(s[k]).replace(/[⁦⁩]/g, '')).join('\n') + '\n' + tr('اضغط لفتح هذه الفترة'))}"/>`
    + (i % lab ? '' : `<text x="${(pad + i * gw + gw / 2).toFixed(1)}" y="${h - 4}" text-anchor="middle" font-size="9.5" fill="var(--muted)">${esc(rpLabel(s.w, step))}</text>`)).join('');
  return `<svg viewBox="0 0 ${W} ${h}" class="chart rpch" data-step="${step}" role="img" aria-label="${esc(keys.map(k => tr(k[1])).join(' / '))}" style="width:100%;height:auto;direction:ltr">${grid}${marks}${hit}</svg>
    <div class="row small" style="gap:12px;flex-wrap:wrap">${keys.map(([, l, c]) => `<span><span style="display:inline-block;width:10px;height:10px;border-radius:2px;background:${c}"></span> ${esc(tr(l))}</span>`).join('')}</div>`;
}
const rpBars = (rows, fmt = money, href) => rows && rows.length ? hbars(rows.map(r => ({ label: r.label, v: r.v })), v => fmt(v).replace(/[⁦⁩]/g, '')) : `<p class="muted small">${esc(tr('لا توجد بيانات'))}</p>`;
// 0333: its columns sort by a click on their title (rptnw.js, table[data-srt])
function rpTable(title, cols, rows, href) {
  return `<div class="card"><h2>${esc(tr(title))}</h2>${rows && rows.length ? `<div class="tw"><table data-srt><thead><tr>${cols.map(c => `<th tabindex="0" aria-sort="none"${c[2] ? ' class="r"' : ''}>${esc(tr(c[0]))}</th>`).join('')}</tr></thead><tbody>
    ${rows.map(r => `<tr>${cols.map((c, i) => { const v = c[1](r); return `<td${c[2] ? ' class="r num"' : ''}>${i === 0 && href && href(r) ? `<a href="${href(r)}">${v}</a>` : v}</td>`; }).join('')}</tr>`).join('')}</tbody></table></div>`
    : `<p class="muted small">${esc(tr('لا توجد بيانات'))}</p>`}</div>`;
}

VIEWS['#/report'] = async page => {
  const q = new URLSearchParams(location.hash.split('?')[1] || ''), td = today();
  if (q.get('v') === 'an' && (isHR() || isFin() || has('manager'))) return anView(page);   // «زائدة» 2026-12-22: the analytics live here (analytics.js)
  let kind = RP_KIND.some(k => k[0] === q.get('k')) ? q.get('k') : 'month', [from, to] = rpPeriod(kind === 'custom' ? 'month' : kind, td);
  if (/^\d{4}-\d{2}-\d{2}$/.test(q.get('f') || '') && /^\d{4}-\d{2}-\d{2}$/.test(q.get('t') || '')) { from = q.get('f'); to = q.get('t'); }
  const st = { kind, from, to, br: q.get('b') || '', dep: q.get('d') || '', cmp: q.get('c') === 'ly' ? 'ly' : 'prev', tab: q.get('s') || '' };
  let [brs, deps] = await Promise.all([db.get('branches', { company_id: 'eq.' + S.cid, order: 'code', select: 'id,code,name,name_en' }).catch(() => []), db.get('departments', { company_id: 'eq.' + S.cid, order: 'name', select: 'id,name,name_en' }).catch(() => [])]);
  const nm = x => (LANG === 'en' && x.name_en) || x.name;
  // 0304: a member limited to branches picks among his own (the report is of one of them, never the whole company)
  const bsc = typeof brScope === 'function' ? await brScope().catch(() => ({})) : {};
  if (bsc && bsc.limited && Array.isArray(bsc.branches)) { brs = brs.filter(b => bsc.branches.includes(b.id)); if (!st.br && brs[0]) st.br = brs[0].id; }
  page.innerHTML = `${anRepSeg(0)}<div class="ph2"><h1>${esc(tr('التقرير التفاعلي'))}</h1><div class="row" style="gap:8px;flex-wrap:wrap"><button type="button" class="btn" id="rppdf">${esc(tr('طباعة / حفظ PDF'))}</button>
      <button type="button" class="btn" id="rpxl">${esc(tr('Excel وصيغ أخرى'))}</button>
      <button type="button" class="btn" id="rpmail">${esc(tr('إرسال PDF لبريدي'))}</button></div></div>
    <div class="card rpctl"><div class="rpf">
      ${field('نوع التقرير', `<select id="rpk">${RP_KIND.map(([k, t]) => opt(k, tr(t), st.kind)).join('')}</select>`)}
      ${field('من', `<input type="date" id="rpa" value="${st.from}" max="${td}">`)}${field('إلى', `<input type="date" id="rpb" value="${st.to}">`)}
      ${field('المقارنة مع', `<select id="rpc">${opt('prev', tr('الفترة السابقة'), st.cmp)}${opt('ly', tr('نفس الفترة من العام الماضي'), st.cmp)}</select>`)}
      ${brs.length ? field('الفرع', `<select id="rpbr">${bsc && bsc.limited ? '' : `<option value="">${esc(tr('كل الفروع'))}</option>`}${brs.map(b => opt(b.id, nm(b), st.br)).join('')}</select>`) : ''}
      ${deps.length ? field('القسم', `<select id="rpdp"><option value="">${esc(tr('كل الأقسام'))}</option>${deps.map(d => opt(d.id, nm(d), st.dep)).join('')}</select>`) : ''}</div>
      <div class="row small muted" style="gap:6px;margin-top:6px;flex-wrap:wrap"><button type="button" class="btn sm ghost" data-step="-1">‹ ${esc(tr('الفترة السابقة'))}</button><button type="button" class="btn sm ghost" data-step="1">${esc(tr('الفترة التالية'))} ›</button>
        <span>${esc(tr('فلتر الفرع يطبق على المبيعات والتحصيل والمدفوعات والمشتريات، وفلتر القسم على أرقام الموظفين والحضور.'))}</span></div></div>
    <div id="rpbody" aria-live="polite"><div class="muted">${esc(tr('جار التحميل...'))}</div></div>`;
  const go = () => { const p = new URLSearchParams({ k: st.kind, f: st.from, t: st.to }); if (st.br) p.set('b', st.br); if (st.dep) p.set('d', st.dep); if (st.cmp === 'ly') p.set('c', 'ly'); if (st.tab) p.set('s', st.tab); location.hash = '#/report?' + p; };
  $('#rpk', page).onchange = e => { st.kind = e.target.value; if (st.kind !== 'custom') [st.from, st.to] = rpPeriod(st.kind, st.from); go(); };
  $('#rpa', page).onchange = e => { if (!e.target.value) return; st.from = e.target.value; if (st.kind !== 'custom') [st.from, st.to] = rpPeriod(st.kind, st.from); else if (st.to < st.from) st.to = st.from; go(); };
  $('#rpb', page).onchange = e => { if (!e.target.value) return; st.to = e.target.value; if (st.kind !== 'custom') { st.kind = 'custom'; } if (st.to < st.from) st.from = st.to; go(); };
  $('#rpc', page).onchange = e => { st.cmp = e.target.value; go(); };
  if ($('#rpbr', page)) $('#rpbr', page).onchange = e => { st.br = e.target.value; go(); };
  if ($('#rpdp', page)) $('#rpdp', page).onchange = e => { st.dep = e.target.value; go(); };
  $$('[data-step]', page).forEach(b => b.onclick = () => { const k = st.kind === 'custom' ? null : st.kind, dir = +b.dataset.step;
    if (k) { [st.from, st.to] = rpPeriod(k, dir < 0 ? addDays(st.from, -1) : addDays(st.to, 1)); }
    else { const len = Math.round((new Date(st.to) - new Date(st.from)) / 864e5) + 1; st.from = addDays(st.from, dir * len); st.to = addDays(st.to, dir * len); }
    if (st.from > td) return toast(tr('الفترة لم تبدأ بعد')); go(); });
  let r;
  try { r = await db.rpc('my_report', { p_company: S.cid, p_kind: st.kind, p_from: st.from, p_to: st.to, p_branch: st.br || null, p_dept: st.dep || null }); }
  catch (e) { $('#rpbody', page).innerHTML = `<div class="err">${esc(e.message)}</div>`; return; }
  const secs = RP_SEC.filter(([k]) => (r.sections || []).includes(k) || (k !== 'exec' && k !== 'forecast' && (r.sections || []).includes('exec')) || (k === 'forecast' && (r.sections || []).includes('exec')));
  const mods = r.modules || [], has_ = k => k === 'exec' || k === 'forecast' ? true : k === 'purch' || k === 'stock' ? !!r.stock && (mods.includes(k) || k === 'purch' && mods.includes('stock')) : !!r[k];
  const shown = secs.filter(([k]) => has_(k));
  if (!shown.length) { $('#rpbody', page).innerHTML = `<div class="card muted">${esc(tr('لا توجد أقسام متاحة لك في هذا التقرير.'))}</div>`; return; }
  if (!shown.some(s => s[0] === st.tab)) st.tab = shown[0][0];
  const html = k => rpSection(k, r, st);
  $('#rpbody', page).innerHTML = `<div class="tabs" role="tablist" style="flex-wrap:wrap">${shown.map(([k, t]) => `<button type="button" role="tab" class="tab ${k === st.tab ? 'on' : ''}" aria-selected="${k === st.tab}" data-rt="${k}">${esc(tr(t))}</button>`).join('')}</div>
    <div class="small muted" style="margin:-8px 0 10px">${esc(tr('الفترة'))} <span class="num">${esc(fdate(r.cur.from))} → ${esc(fdate(r.cur.to))}</span> · ${esc(tr(st.cmp === 'ly' ? 'مقارنة بنفس الفترة من العام الماضي' : 'مقارنة بالفترة السابقة'))} <span class="num">${esc(((st.cmp === 'ly' ? r.ly : r.prev) || {}).from || '—')} → ${esc(((st.cmp === 'ly' ? r.ly : r.prev) || {}).to || '—')}</span></div>
    <div id="rpsec">${html(st.tab)}</div>`;
  const bind = () => {
    $$('.rpch .rphit', page).forEach(h => { const open = () => { const stp = h.closest('.rpch').dataset.step; st.kind = stp; [st.from, st.to] = rpPeriod(stp, h.dataset.w); go(); };
      h.onclick = open; h.onkeydown = e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); open(); } }; });
  };
  $$('[data-rt]', page).forEach(b => b.onclick = () => { st.tab = b.dataset.rt; $$('[data-rt]', page).forEach(x => { x.classList.toggle('on', x === b); x.setAttribute('aria-selected', x === b); }); $('#rpsec', page).innerHTML = html(st.tab); bind();
    history.replaceState(null, '', location.pathname + location.search + location.hash.replace(/([?&])s=[^&]*/, '$1').replace(/[?&]$/, '') + (location.hash.includes('?') ? '&' : '?') + 's=' + st.tab); });
  bind(); rpTips($('#rpbody', page));
  if (typeof depNote === 'function' && ((r.sections || []).includes('fin') || (r.sections || []).includes('exec'))) { const dn = await depNote(st.to); if (dn && $('#rpsec', page)) $('#rpsec', page).insertAdjacentHTML('beforebegin', dn); }   // 0275
  $('#rppdf', page).onclick = () => { const box = document.createElement('div'); box.innerHTML = shown.map(([k, t]) => `<h2 style="margin:14px 0 6px">${esc(tr(t))}</h2>${rpSection(k, r, st)}`).join('<div style="break-after:page"></div>');
    printBlock(box, tr('التقرير التفاعلي') + ' ' + fdate(r.cur.from) + ' → ' + fdate(r.cur.to)); };
  // 0304: every format (Excel with one sheet per table, CSV, Word, PDF) from the whole report, every section
  $('#rpxl', page).onclick = () => { const box = document.createElement('div'); box.innerHTML = shown.map(([k, t]) => `<h2>${esc(tr(t))}</h2>${rpSection(k, r, st)}`).join('');
    box.querySelectorAll('svg').forEach(x => x.remove()); exportMenu(box, 'waad-report-' + r.cur.from + '_' + r.cur.to, tr('التقرير التفاعلي') + ' ' + r.cur.from + ' → ' + r.cur.to); };
  // 0304: the report asked for now reaches the one who asked (his sections, his branch), not the owner only
  $('#rpmail', page).onclick = async () => { try { await db.rpc('report_request', { p_company: S.cid, p_kind: st.kind, p_from: st.from, p_to: st.to }); toast(tr('يصل التقرير لبريدك خلال 10 دقائق تقريبا')); } catch (e) { toast(e.message); } };
};

function rpSection(k, r, st) {
  const c = r.cur || {}, p = (st.cmp === 'ly' ? r.ly : r.prev) || {}, ser = r.series || [], step = r.step, X = r.x || {}, D = r.d || {}, g = (o, x) => n0((o || {})[x]);
  const pv = x => (st.cmp === 'ly' && !r.ly) ? null : g(p, x);
  const kpi = (l, v, cur, prev, { good = true, href = '', f = money, tip = '' } = {}) => { const ch = prev == null ? null : rpChg(cur, prev), ok = ch == null || ch === 0 ? null : (ch > 0) === good;
    return `<a class="card kpi" ${href ? `href="${href}"` : ''} ${prev != null ? `data-tip="${esc(tr(l) + ': ' + String(f(cur)).replace(/[⁦⁩]/g, '') + '\n' + tr('المقارنة') + ': ' + String(f(prev)).replace(/[⁦⁩]/g, '') + (tip ? '\n' + tip : ''))}"` : ''}>
      <div class="muted small">${esc(tr(l))}</div><div class="v num">${v}</div>${prev != null ? `<div class="small ${ok === false ? 'bad' : ok ? 'ok' : 'muted'}">${ch == null ? '—' : (ch > 0 ? '▲ ' : ch < 0 ? '▼ ' : '■ ') + Math.abs(ch) + '%'}</div>` : ''}</a>`; };
  const att = items => { const it = items.filter(Boolean); return it.length ? `<div class="card rpatt"><h2>${esc(tr('يحتاج انتباهك'))}</h2>${it.map(([t, v, href, bad]) => `<a class="row small rpai" href="${href}"><span class="${bad ? 'bad' : 'warn'}">●</span><span style="flex:1">${esc(tr(t))}</span><b class="num">${v}</b><span class="muted">↗</span></a>`).join('')}</div>`
    : `<div class="card small ok">✓ ${esc(tr('لا يوجد ما يحتاج انتباهك في هذا القسم'))}</div>`; };
  const grid = (...x) => `<div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(min(320px,100%),1fr))">${x.filter(Boolean).join('')}</div>`;
  const card = (t, b) => `<div class="card"><h2>${esc(tr(t))}</h2>${b}</div>`;
  const nums = v => String(Math.round(n0(v) * 10) / 10);
  const emp = x => x.id ? '#/emp/' + x.id : '', cust = x => x.pid ? '#/customer/' + x.pid : '';
  if (k === 'exec') {
    const f = r.fin || {}, pr = g(f, 'rev') - g(f, 'exp'), pp = st.cmp === 'ly' ? (f.rev_ly == null ? null : g(f, 'rev_ly') - g(f, 'exp_ly')) : g(f, 'rev_prev') - g(f, 'exp_prev');
    return `<div class="grid">${kpi('المبيعات', money(c.sales), c.sales, pv('sales'), { href: '#/sales' })}${kpi('المحصّل', money(c.collected), c.collected, pv('collected'), { href: '#/payments' })}
      ${kpi('المدفوع', money(c.paid_out), c.paid_out, pv('paid_out'), { good: false, href: '#/payments' })}${r.fin ? kpi('صافي الربح', money(pr), pr, pp, { href: '#/reports?r=is&from=' + c.from + '&to=' + c.to }) : ''}
      ${kpi('رصيد الصندوق والبنك', money(c.cash), c.cash, null, { href: '#/bankmatch' })}${kpi('متأخر على العملاء', money(c.overdue), c.overdue, null, { href: '#/dunning' })}${r.hr ? kpi('الموظفون', nums(r.hr.staff), 0, null, { href: '#/employees' }) : ''}</div>
      ${grid(card('المبيعات والتحصيل والمدفوعات', rpChart(ser, [['sales', 'المبيعات', RP_C[0]], ['collected', 'المحصّل', RP_C[1]], ['paid_out', 'المدفوع', RP_C[2]]], step, { type: 'line' })),
        r.fin ? card('الإيرادات والمصروفات', rpChart(ser, [['rev', 'الإيرادات', RP_C[0]], ['exp', 'المصروفات', RP_C[3]]], step)) : '')}
      ${att([X.hr && (X.hr.absent || []).length && ['منقطعون عن الحضور', X.hr.absent.length, '#/att', 1], g(c, 'overdue_n') && ['فواتير عملاء متأخرة', nums(c.overdue_n), '#/dunning', 1],
        g(c, 'pending') && ['طلبات بانتظار الاعتماد', nums(c.pending), '#/approvals'], g(c, 'expiring') && ['مستندات موظفين تنتهي خلال 30 يوما', nums(c.expiring), '#/docs'],
        g(c, 'contracts_due') && ['عقود عملاء تنتهي', nums(c.contracts_due), '#/agreements'], r.stock && g(r.stock, 'running_out_n') && ['أصناف تنفد خلال أسبوعين', nums(r.stock.running_out_n), '#/demand', 1],
        r.proj && g(r.proj, 'late') && ['مشاريع متوقع تأخرها', nums(r.proj.late), '#/predict/projects']])}`;
  }
  if (k === 'hr') {
    const h = r.hr || {}, xx = X.hr || {}, dd = D.hr || {}, sa = g(h, 'saudi'), tot = g(h, 'staff'), pk = xx.pending_by_kind || {};
    return `<div class="grid">${kpi('الموظفون', nums(tot), tot, null, { href: '#/employees' })}${kpi('نسبة نطاقات (الموزونة)', h.nit_pct == null ? '—' : nums(h.nit_pct) + '%', 0, null, { href: '#/nitaqat', tip: tr('السعوديون (عدد)') + ': ' + nums(sa) + ' / ' + nums(tot) })}
      ${kpi('أيام الحضور', nums(c.present_days), c.present_days, pv('present_days'), { href: '#/att', f: nums })}${kpi('الحضور المتأخر', nums(c.late), c.late, pv('late'), { good: false, href: '#/att', f: nums })}
      ${kpi('في إجازة', nums(c.on_leave), c.on_leave, pv('on_leave'), { good: false, href: '#/approvals', f: nums })}${kpi('انضم / غادر', nums(c.joined) + ' / ' + nums(c.left), 0, null, { href: '#/employees' })}
      ${kpi('وظائف شاغرة', nums(h.openings), 0, null, { href: '#/recruit' })}</div>
      ${grid(card('الحضور', rpChart(ser, [['present', 'أيام الحضور', RP_C[1]], ['late', 'الحضور المتأخر', RP_C[3]]], step, { fmt: nums })),
        card('الموظفون حسب القسم', rpBars((r.depts || []).map(x => ({ label: x.name, v: x.n })), nums)))}
      ${att([(xx.absent || []).length && ['منقطعون عن الحضور', xx.absent.length, '#/att', 1], xx.iqama_60 && ['إقامات ورخص عمل تنتهي (60 يوما)', xx.iqama_60, '#/expats', 1], xx.passport_60 && ['جوازات تنتهي (60 يوما)', xx.passport_60, '#/docs'],
        xx.id_60 && ['هويات ورخص وشهادات صحية تنتهي', xx.id_60, '#/docs'], xx.contracts_60 && ['عقود عمل تنتهي (60 يوما)', xx.contracts_60, '#/employees'], h.probation_ending && ['فترات تجربة تنتهي (30 يوما)', h.probation_ending, '#/probation'],
        xx.late_return && ['تأخروا عن العودة من السفر', xx.late_return, '#/travel', 1], Object.keys(pk).length && ['طلبات بانتظار الاعتماد', Object.values(pk).reduce((a, b) => a + n0(b), 0), '#/approvals'],
        xx.penalties_open && ['مخالفات لم يُبت فيها', xx.penalties_open, '#/penalties'], xx.courses_late && ['دورات إلزامية متأخرة', xx.courses_late, '#/courses'], h.attrition_high && ['مؤشر ترك العمل مرتفع', h.attrition_high, '#/predict/hr']])}
      ${grid(rpTable('في إجازة الآن أو خلال أسبوعين', [['الموظف', x => esc(x.name)], ['النوع', x => esc(LANG === 'en' ? x.type_en || x.type : x.type)], ['من', x => esc(x.from)], ['إلى', x => esc(x.to)]], dd.leave, emp),
        rpTable('مستندات تنتهي خلال 60 يوما', [['الموظف', x => esc(x.name)], ['المستند', x => esc(tr(RP_DOC[x.type] || x.type))], ['الانتهاء', x => esc(x.expiry)], ['متبقي', x => `<span class="${x.days <= 30 ? 'bad' : ''}">${x.days} ${esc(tr('يوما'))}</span>`, 1]], dd.docs, emp),
        rpTable('طلبات بانتظار الاعتماد', [['الموظف', x => esc(x.name)], ['الطلب', x => esc(tr(RP_REQ[x.kind] || x.kind))], ['منذ', x => x.days + ' ' + esc(tr('يوما')), 1]], dd.pending, emp),
        rpTable('انضموا وغادروا في الفترة', [['الموظف', x => esc(x.name)], ['المسمى', x => esc(x.job || '—')], ['الحركة', x => x.reason !== undefined ? `<span class="bad">${esc(tr('غادر'))}</span>` : `<span class="ok">${esc(tr('انضم'))}</span>`], ['التاريخ', x => esc(x.date)]], (dd.joined || []).concat(dd.left || []), emp))}`;
  }
  if (k === 'fin') {
    const f = r.fin || {}, xx = X.fin || {}, dd = D.fin || {}, pr = g(f, 'rev') - g(f, 'exp'), ag = r.aging || {}, ly = st.cmp === 'ly', isq = '#/reports?r=is&from=' + c.from + '&to=' + c.to;
    // 0304: «same period last year» for revenue, expenses and profit (it was dropped), and the period's budget
    const fp = k => ly ? (f[k + '_ly'] == null ? null : n0(f[k + '_ly'])) : n0(f[k + '_prev']), pp = fp('rev') == null ? null : fp('rev') - fp('exp'), bu = f.budget;
    return `<div class="grid">${kpi('الإيرادات', money(f.rev), f.rev, fp('rev'), { href: isq })}${kpi('المصروفات', money(f.exp), f.exp, fp('exp'), { good: false, href: isq })}
      ${kpi('صافي الربح', money(pr), pr, pp, { href: isq })}${bu ? kpi('الإيرادات مقابل الموازنة', money(f.rev), f.rev, bu.rev, { href: '#/budgets', tip: tr('الموازنة') + ': ' + money(bu.rev).replace(/[⁦⁩]/g, '') })
        + kpi('المصروفات مقابل الموازنة', money(f.exp), f.exp, bu.exp, { good: false, href: '#/budgets', tip: tr('الموازنة') + ': ' + money(bu.exp).replace(/[⁦⁩]/g, '') }) : ''}${kpi('المحصّل', money(c.collected), c.collected, pv('collected'), { href: '#/payments' })}
      ${kpi('رصيد الصندوق والبنك', money(c.cash), c.cash, null, { href: '#/bankmatch' })}${kpi('مستحق على العملاء', money(f.receivable), f.receivable, null, { href: '#/dunning' })}${kpi('للموردين خلال 7 أيام', money(f.payable_7), f.payable_7, null, { href: '#/payrun' })}</div>
      ${grid(card('الإيرادات والمصروفات', rpChart(ser, [['rev', 'الإيرادات', RP_C[0]], ['exp', 'المصروفات', RP_C[3]]], step)),
        card('أعمار الذمم', rpBars([['لم تستحق', 'current'], ['1–30 يوما', 'd30'], ['31–60 يوما', 'd60'], ['61–90 يوما', 'd90'], ['أكثر من 90 يوما', 'over90']].map(([l, x]) => ({ label: tr(l), v: g(ag, x) })))),
        card('المصروفات حسب البند', rpBars((r.expenses || []).map(x => ({ label: x.name, v: x.amount })))))}
      ${att([g(c, 'overdue') && ['فواتير عملاء متأخرة', money(c.overdue), '#/dunning', 1], xx.bills_overdue && xx.bills_overdue.n && ['فواتير موردين متأخرة', money(xx.bills_overdue.amount), '#/purchases', 1],
        xx.cheques_7 && ['شيكات تستحق خلال 7 أيام', xx.cheques_7, '#/cheques'], xx.loans_15 && ['أقساط قروض خلال 15 يوما', xx.loans_15, '#/facilities'],
        xx.bank_open && ['حركات بنكية لم تُطابق', xx.bank_open, '#/bankmatch'], xx.drafts && ['قيود بانتظار الاعتماد', xx.drafts, '#/journal'], f.low_week && ['السيولة تقل عن الرواتب', tr('بعد') + ' ' + f.low_week + ' ' + tr('أسبوع'), '#/predict/finance', 1]])}
      ${grid(rpTable('أكبر الفواتير المتأخرة', [['العميل', x => esc(x.party)], ['الفاتورة', x => esc(x.no || '')], ['متأخرة', x => x.days + ' ' + esc(tr('يوما')), 1], ['المتبقي', x => money(x.rem), 1]], dd.overdue, cust),
        rpTable('فواتير موردين تستحق خلال 14 يوما', [['المورد', x => esc(x.party)], ['الفاتورة', x => esc(x.no || '')], ['الاستحقاق', x => esc(x.due)], ['المتبقي', x => money(x.rem), 1]], dd.bills_due),
        rpTable('المصروفات مقارنة بالفترة السابقة', [['البند', x => esc(x.name)], ['الفترة', x => money(x.cur), 1], ['السابقة', x => money(x.prev), 1]], dd.expenses))}`;
  }
  if (k === 'sales') {
    const s = r.sales || {}, xx = X.sales || {}, dd = D.sales || {}, avg = g(c, 'sales_n') ? g(c, 'sales') / g(c, 'sales_n') : 0, avp = g(p, 'sales_n') ? g(p, 'sales') / g(p, 'sales_n') : 0;
    return `<div class="grid">${kpi('المبيعات', money(c.sales), c.sales, pv('sales'), { href: '#/sales' })}${kpi('عدد الفواتير', nums(c.sales_n), c.sales_n, pv('sales_n'), { href: '#/sales', f: nums })}
      ${kpi('متوسط الفاتورة', money(avg), avg, pv('sales_n') == null ? null : avp)}${kpi('عملاء جدد', nums(s.new_customers), 0, null, { href: '#/parties/customer' })}
      ${kpi('عروض الأسعار (المقبول)', nums(s.quotes) + ' (' + nums(s.quotes_won) + ')', 0, null, { href: '#/quotes' })}${kpi('قيمة الفرص المفتوحة', money(s.pipeline), 0, null, { href: '#/crm' })}</div>
      ${grid(card('المبيعات', rpChart(ser, [['sales', 'المبيعات', RP_C[0]]], step)), card('أكبر العملاء', rpBars((r.top_customers || []).map(x => ({ label: x.name, v: x.amount })))),
        card('الأصناف الأكثر مبيعا', rpBars((r.top_items || []).map(x => ({ label: x.name, v: x.amount })))))}
      ${att([g(c, 'overdue_n') && ['فواتير عملاء متأخرة', nums(c.overdue_n), '#/dunning', 1], (xx.quotes_7 || {}).n && ['عروض أسعار تنتهي خلال 7 أيام', xx.quotes_7.n, '#/quotes'], s.stopped && ['عملاء توقفوا عن الشراء', s.stopped, '#/predict/sales', 1],
        xx.tickets && ['تذاكر دعم مفتوحة', xx.tickets, '#/tickets'], g(c, 'contracts_due') && ['عقود عملاء تنتهي', nums(c.contracts_due), '#/agreements']])}
      ${grid(rpTable('العملاء مقارنة بالفترة السابقة', [['العميل', x => esc(x.name)], ['الفترة', x => money(x.cur), 1], ['السابقة', x => money(x.prev), 1]], dd.customers, cust),
        rpTable('مندوبو المبيعات', [['المندوب', x => esc(x.name)], ['الفواتير', x => nums(x.n), 1], ['صافي المبيعات', x => money(x.amount), 1]], dd.reps),
        rpTable('عروض أسعار تنتهي خلال 14 يوما', [['العميل', x => esc(x.party)], ['العرض', x => esc(x.no || '')], ['حتى', x => esc(x.until)], ['القيمة', x => money(x.total), 1]], dd.quotes, cust))}`;
  }
  if (k === 'purch') {
    const s = r.stock || {}, xx = X.purch || {}, dd = D.purch || {};
    return `<div class="grid">${kpi('المشتريات', money(s.purchases), s.purchases, st.cmp === 'ly' ? s.purchases_ly : s.purchases_prev, { good: false, href: '#/purchases?from=' + c.from + '&to=' + c.to })}${kpi('أوامر شراء متأخرة', nums(s.late_po), 0, null, { href: '#/porders' })}
      ${xx.po_open ? kpi('أوامر شراء مفتوحة', nums(xx.po_open.n), 0, null, { href: '#/porders' }) : ''}</div>
      ${grid(card('المشتريات', rpChart(ser, [['purchases', 'المشتريات', RP_C[2]]], step)), card('أكبر الموردين في الفترة', rpBars((xx.top_suppliers || []).map(x => ({ label: x.name, v: x.amount })))))}
      ${att([s.late_po && ['أوامر شراء تأخر وصولها', s.late_po, '#/porders', 1], xx.requests && ['طلبات شراء بانتظار الاعتماد', xx.requests, '#/approvals']])}
      ${grid(rpTable('أوامر الشراء المفتوحة', [['الأمر', x => esc(x.no || '')], ['المورد', x => esc(x.party)], ['الوصول المتوقع', x => `<span class="${x.late ? 'bad' : ''}">${esc(x.expected || '—')}</span>`], ['القيمة', x => money(x.total), 1]], dd.po),
        rpTable('الموردون مقارنة بالفترة السابقة', [['المورد', x => esc(x.name)], ['الفترة', x => money(x.cur), 1], ['السابقة', x => money(x.prev), 1]], dd.suppliers))}`;
  }
  if (k === 'stock') {
    const s = r.stock || {}, xx = X.stock || {}, dd = D.stock || {};
    return `<div class="grid">${kpi('قيمة المخزون', money(s.stock_value), 0, null, { href: '#/items' })}${kpi('منه راكد', money(s.slow_value), 0, null, { href: '#/predict/stock' })}${kpi('أصناف تنفد خلال أسبوعين', nums(s.running_out_n), 0, null, { href: '#/demand' })}</div>
      ${grid(card('المخزون حسب المستودع', rpBars((xx.by_wh || []).map(x => ({ label: x.name, v: x.value })))))}
      ${att([s.running_out_n && ['أصناف تنفد خلال أسبوعين', s.running_out_n, '#/demand', 1], xx.expiring && ['دفعات قد تنتهي صلاحيتها', xx.expiring, '#/expiry'], xx.counts_open && ['جرد مفتوح لم يُرحّل', xx.counts_open, '#/counts']])}
      ${grid(rpTable('أصناف قد تنفد', [['الصنف', x => esc(x.name)], ['الكمية', x => nums(x.qty), 1], ['البيع اليومي', x => nums(x.per_day), 1], ['تكفي', x => `<span class="${x.days <= 7 ? 'bad' : ''}">${nums(x.days)} ${esc(tr('يوما'))}</span>`, 1]], dd.running),
        rpTable('المخزون الراكد', [['الصنف', x => esc(x.name)], ['الكمية', x => nums(x.qty), 1], ['القيمة', x => money(x.value), 1], ['آخر بيع', x => esc(x.last || '—')]], dd.slow),
        rpTable('دفعات قريبة الانتهاء', [['الصنف', x => esc(x.name)], ['الدفعة', x => esc(x.batch || '')], ['الانتهاء', x => esc(x.expiry)], ['لن يُباع', x => nums(x.unsold), 1]], dd.expiring))}`;
  }
  if (k === 'proj') {
    const s = r.proj || {}, xx = X.proj || {}, dd = D.proj || {};
    return `<div class="grid">${kpi('مشاريع نشطة', nums(s.active), 0, null, { href: '#/projects' })}${kpi('ساعات العمل المسجلة', nums(s.hours), s.hours, st.cmp === 'ly' ? s.hours_ly : s.hours_prev, { href: '#/projects', f: nums })}
      ${kpi('متوقع تأخرها', nums(s.late), 0, null, { href: '#/predict/projects' })}${kpi('متوقع تجاوز ميزانيتها', nums(s.over), 0, null, { href: '#/predict/projects' })}</div>
      ${grid(card('ساعات العمل', rpChart(ser, [['hours', 'الساعات', RP_C[4]]], step, { fmt: nums })), card('الإنجاز الفعلي والمخطط', rpBars((r.projects || []).map(x => ({ label: x.name, v: x.actual })), v => nums(v) + '%')))}
      ${att([s.late && ['تأخر متوقع', s.late, '#/predict/projects', 1], s.over && ['تجاوز متوقع للميزانية', s.over, '#/predict/projects', 1], xx.timesheets && ['ساعات بانتظار الاعتماد', xx.timesheets, '#/projects'], xx.milestones_7 && ['مراحل تنتهي هذا الأسبوع', xx.milestones_7, '#/projects']])}
      ${rpTable('المشاريع النشطة', [['المشروع', x => esc(x.name)], ['الإنجاز', x => x.actual == null ? '—' : nums(x.actual) + '%', 1], ['الموعد', x => esc(x.due || '—')], ['الانتهاء المتوقع', x => `<span class="${x.late > 0 ? 'bad' : ''}">${esc(x.finish || '—')}</span>`],
        ['الميزانية', x => x.budget == null ? '—' : money(x.budget), 1], ['التكلفة المتوقعة', x => x.eac == null ? '—' : money(x.eac), 1]], dd.list, x => x.id ? '#/projects/' + x.id : '')}`;
  }
  // forecasts
  const al = r.alerts || [];
  return al.length ? `<div class="card">${al.map(a => `<a class="row rpai" href="${esc(a.url || '#/predict')}"><span>🔮</span><span style="flex:1">${esc(xT(a.ar, a.en))}</span><span class="muted">↗</span></a>`).join('')}
    <p class="small muted" style="margin-top:8px">${esc(tr('التوقعات تقديرات للتخطيط من بيانات منشأتك، وليست أرقاما مضمونة.'))}</p></div>` : `<div class="card small ok">✓ ${esc(tr('لا توجد تنبيهات تنبؤية الآن'))}</div>`;
}
