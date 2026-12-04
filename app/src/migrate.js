/* ===== «الانتقال إلى وعد»: bring the data from the old system as it is exported (Excel / CSV) =====
   colMapStep: the column matching shared by the importers. It finds the header row (the one of the first 15 that names the most
   Waad columns), guesses each column from its Arabic / English names (exact, then «contains»), lets the user change any match, and
   remembers the choice for files with the same headers (localStorage waad.colmap.<kind>.<signature>), so the next export from the
   same system maps itself. onMapped(hrow, idx) is called with the header row and {key: column index} after every change. */
function colGuess(cols, hdr) {
  const idx = mapHeadersBy(cols, hdr), used = new Set(Object.values(idx));
  cols.forEach(([k, ar, alt]) => {
    if (k in idx) return;
    const names = [ar, trTo(ar), ...String(alt || '').split('|')].map(normHead).filter(a => a.length >= 4);
    const c = hdr.findIndex((h, i) => !used.has(i) && normHead(h) && names.some(a => normHead(h).includes(a)));
    if (c >= 0) { idx[k] = c; used.add(c); }
  });
  return idx;
}
const colSig = hdr => hdr.map(h => normHead(h)).filter(Boolean).join('|').slice(0, 400);
function colMapStep(box, cols, raw, kind, onMapped) {
  let hrow = 0, best = -1;
  raw.slice(0, 15).forEach((r, i) => { const n = Object.keys(colGuess(cols, r || [])).length; if (n > best) { best = n; hrow = i; } });
  const hdr = (raw[hrow] || []).map(h => String(h == null ? '' : h).trim()), key = 'waad.colmap.' + kind + '.' + colSig(hdr);
  let idx = colGuess(cols, hdr);
  try { const saved = JSON.parse(LS.get(key) || 'null'); if (saved && typeof saved === 'object') idx = Object.fromEntries(Object.entries(saved).filter(([k, c]) => cols.some(x => x[0] === k) && c < hdr.length)); } catch (e) { /* a damaged saved match is ignored */ }
  box.innerHTML = `<div class="card" style="padding:10px"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap"><b>${esc(tr('مطابقة الأعمدة'))}</b>
      <span class="small muted">${esc(tr('صف العناوين'))}: <span class="num">${hrow + 1}</span> · ${esc(tr('غيّر أي مطابقة غير صحيحة، ويتذكرها وعد للملفات المشابهة'))}</span></div>
    <div class="grid" id="cmg" style="grid-template-columns:repeat(auto-fill,minmax(min(220px,100%),1fr));gap:8px;margin-top:8px"></div><div id="cmr"></div></div><div id="cmp"></div>`;
  const draw = () => {
    const opts = c => `<option value="">${esc(tr('تجاهل هذا العمود'))}</option>` + cols.map(([k, lab, , req]) => `<option value="${k}"${idx[k] === c ? ' selected' : ''}>${esc(tr(lab))}${req ? ' *' : ''}</option>`).join('');
    $('#cmg', box).innerHTML = hdr.map((h, c) => h ? `<label class="small">${esc(h)}<select data-col="${c}">${opts(c)}</select></label>` : '').join('');
    const miss = cols.filter(c => c[3] && !(c[0] in idx)).map(c => tr(c[1]));
    $('#cmr', box).innerHTML = miss.length ? `<div class="err" style="margin-top:8px">${esc(tr('اختر من القوائم أعلاه العمود الذي فيه'))}: ${esc(miss.join('، '))}</div>` : '';
    $$('select[data-col]', box).forEach(sel => sel.onchange = () => { const c = +sel.dataset.col; Object.keys(idx).forEach(k => { if (idx[k] === c) delete idx[k]; }); if (sel.value) idx[sel.value] = c; LS.set(key, JSON.stringify(idx)); draw(); });
    if (!miss.length) onMapped(hrow, Object.assign({}, idx), $('#cmp', box)); else $('#cmp', box).innerHTML = '';
  };
  draw();
}
async function readRawFile(file) {
  const buf = await file.arrayBuffer();
  const raw = (/\.csv$/i.test(file.name) ? readCsv(new TextDecoder().decode(buf)) : await readXlsx(buf)).map(r => r || []);
  if (!raw.some(r => r.some(v => String(v == null ? '' : v).trim()))) throw new Error(tr('الملف فارغ'));
  if (raw.length > 3016) throw new Error(tr('الحد الأقصى 3000 سطر في الملف الواحد'));
  return raw;
}

// the page: what to bring, in which order, each opening its importer
const MIG_STEPS = [
  { k: 'emp', t: 'الموظفون', d: 'الرقم الوظيفي والاسم وتاريخ المباشرة والراتب، والقسم والمدير والهوية والآيبان ورصيد الإجازة الافتتاحي.', who: () => has('owner', 'admin', 'hr'), go: () => importDialog() },
  { k: 'cust', t: 'العملاء', d: 'الاسم والرقم الضريبي والسجل التجاري والجوال والعنوان وحد الائتمان.', who: () => can('sales') || FIN_ALL.includes(S.role) || S.role === 'finance', go: () => partyImport('customer', ['العملاء', 'عميل']) },
  { k: 'sup', t: 'الموردون', d: 'الاسم والرقم الضريبي والسجل التجاري والجوال ومدة السداد.', who: () => can('purch') || FIN_ALL.includes(S.role) || S.role === 'finance', go: () => partyImport('supplier', ['الموردون', 'مورد']) },
  { k: 'items', t: 'الأصناف', d: 'الرمز والاسم والوحدة والتصنيف والباركود وسعر البيع والشراء ونسبة الضريبة.', who: () => can('items') || can('stock') || FIN_ALL.includes(S.role), go: () => itemImport() },
  { k: 'ob', t: 'الأرصدة الافتتاحية', d: 'أرصدة الحسابات والعملاء والموردين والمخزون في تاريخ البدء، من ميزان المراجعة في نظامك السابق.', who: () => has('owner', 'admin', 'finance'), go: () => { location.hash = '#/opening'; } },
  { k: 'docs', t: 'مستندات الموظفين وعقودهم', d: 'الإقامات والجوازات والشهادات بتواريخ انتهائها، والعقود بأنواعها ومددها.', who: () => has('owner', 'admin', 'hr'), go: () => { location.hash = '#/docs'; } }];
VIEWS['#/migrate'] = async page => {
  const steps = MIG_STEPS.filter(s => { try { return s.who(); } catch (e) { return false; } });
  const counts = await Promise.all([db.get('employees', { company_id: 'eq.' + S.cid, select: 'id', limit: 1 }).catch(() => []), db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', select: 'id', limit: 1 }).catch(() => []),
    db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.supplier', select: 'id', limit: 1 }).catch(() => []), db.get('items', { company_id: 'eq.' + S.cid, select: 'id', limit: 1 }).catch(() => []),
    db.get('opening_batches', { company_id: 'eq.' + S.cid, select: 'id', limit: 1 }).catch(() => []), db.get('employee_documents', { company_id: 'eq.' + S.cid, select: 'id', limit: 1 }).catch(() => [])]);
  const done = { emp: counts[0].length, cust: counts[1].length, sup: counts[2].length, items: counts[3].length, ob: counts[4].length, docs: counts[5].length };
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الانتقال إلى وعد'))}</h1><div class="muted">${esc(tr('صدّر بياناتك من نظامك الحالي أو من Excel كما هي، وارفعها هنا: يتعرف وعد على الأعمدة بأسمائها العربية والإنجليزية، وتعدّل أي مطابقة قبل الاستيراد، ويتذكرها للمرة القادمة. لا يُستورد شيء قبل أن تراجع المعاينة.'))}</div></div></div>
    <div class="card"><h2>${esc(tr('الترتيب المقترح'))}</h2><ol class="small" style="padding-inline-start:18px;margin:0">
      <li>${esc(tr('من نظامك الحالي: اختر «تصدير» أو «Export» لكل قائمة (الموظفين، العملاء، الموردين، الأصناف) بصيغة Excel أو CSV.'))}</li>
      <li>${esc(tr('ارفع الموظفين أولا ثم العملاء والموردين والأصناف، ثم الأرصدة الافتتاحية في تاريخ البدء، وأخيرا المستندات والعقود.'))}</li>
      <li>${esc(tr('الأسماء الموجودة تُحدَّث ولا تتكرر، ويُرفض الملف كله إذا كان في سطر خطأ، فتصحّحه وترفعه مجددا.'))}</li></ol></div>
    <div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(min(280px,100%),1fr))">${steps.map((s, i) => `<div class="card"><div class="row" style="justify-content:space-between;gap:8px;align-items:center">
        <h2 style="margin:0"><span class="num">${i + 1}</span>. ${esc(tr(s.t))}</h2>${done[s.k] ? `<span class="badge ok">${esc(tr('فيه بيانات'))}</span>` : `<span class="badge">${esc(tr('لم يبدأ'))}</span>`}</div>
        <p class="small muted">${esc(tr(s.d))}</p><button type="button" class="btn pri" data-mg="${s.k}">${esc(tr(s.k === 'ob' || s.k === 'docs' ? 'فتح' : 'رفع الملف'))}</button></div>`).join('')}</div>`;
  $$('[data-mg]', page).forEach(b => b.onclick = () => { const s = MIG_STEPS.find(x => x.k === b.dataset.mg); if (s) s.go(); });
};
