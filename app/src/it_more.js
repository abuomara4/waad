'use strict';
/* ===== «تقنية المعلومات» — the registers added by 0289 (the IT page's tabs in IT_MORE, and the screens it.js calls):
   devices' life, licences, access, changes, settings, major incidents, knowledge base, groups and on-call, the IT mailbox, dashboard,
   device count, CMDB, endpoints, certificates, access reviews, systems and segregation of duties, security incidents, vulnerabilities,
   controls register (the company enters or imports the control text — Waad carries no official text), backups, vendors, budget.
   Imports read the customer's own CSV exports in the browser; nothing is sent outside Waad. ===== */
const IT_SECK = { phishing: 'تصيد احتيالي', malware: 'برمجية خبيثة', ransomware: 'فدية', data_breach: 'تسرب بيانات', unauthorized: 'دخول غير مصرح', dos: 'تعطيل الخدمة', lost_device: 'جهاز مفقود أو مسروق', insider: 'إساءة استخدام داخلية', other: 'أخرى' };
const IT_SECS = { reported: 'مُبلّغ عنه', triage: 'قيد التقييم', contained: 'تم الاحتواء', eradicated: 'أُزيل السبب', recovered: 'تم التعافي', closed: 'مغلق', false_positive: 'إنذار كاذب' };
const IT_SEV = { low: 'منخفضة', medium: 'متوسطة', high: 'عالية', critical: 'حرجة' };
const IT_VSEV = { critical: 'حرجة', high: 'عالية', medium: 'متوسطة', low: 'منخفضة', info: 'معلومة' };
const IT_VST = { open: 'مفتوحة', in_progress: 'قيد المعالجة', fixed: 'عولجت', accepted: 'خطر مقبول', false_positive: 'إنذار كاذب' };
const IT_CIK = { service: 'خدمة', application: 'تطبيق', server: 'خادم', vm: 'خادم افتراضي', database: 'قاعدة بيانات', network: 'شبكة', storage: 'تخزين', cloud: 'خدمة سحابية', endpoint: 'جهاز مستخدم', other: 'أخرى' };
const IT_CRIT = { low: 'منخفضة', medium: 'متوسطة', high: 'عالية', critical: 'حرجة' };
const IT_ENV = { prod: 'تشغيلية', test: 'اختبار', dev: 'تطوير' };
const IT_REL = { depends_on: 'يعتمد على', runs_on: 'يعمل على', installed_on: 'مثبت على', uses: 'يستخدم', backed_up_by: 'يُنسخ احتياطيا بواسطة' };
const IT_SVC = { operational: 'يعمل', degraded: 'يعمل ببطء', outage: 'متوقف', maintenance: 'صيانة' };
const IT_MJS = { investigating: 'نتحقق من العطل', identified: 'عرفنا السبب', monitoring: 'نراقب بعد الإصلاح', resolved: 'عاد للعمل', closed: 'مغلق' };
const IT_MSEV = { sev1: 'توقف تام', sev2: 'تعطل كبير', sev3: 'تعطل جزئي' };
const IT_CST = { not_assessed: 'لم يُقيّم', implemented: 'مطبق', partial: 'مطبق جزئيا', not_implemented: 'غير مطبق', not_applicable: 'لا ينطبق' };
const IT_BKM = { full: 'كامل', incremental: 'تزايدي', differential: 'تفاضلي', snapshot: 'لقطة', replication: 'نسخ متزامن', export: 'تصدير', other: 'أخرى' };
const IT_BKF = { continuous: 'مستمر', hourly: 'كل ساعة', daily: 'يومي', weekly: 'أسبوعي', monthly: 'شهري' };
const IT_BKL = { onsite: 'داخل المنشأة', offsite: 'خارج المنشأة', cloud: 'سحابي', offline: 'غير متصل' };
const IT_BKR = { pass: 'نجح', partial: 'نجح جزئيا', fail: 'فشل' };
const IT_VCAT = { hardware: 'أجهزة', software: 'برامج', cloud: 'خدمات سحابية', telecom: 'اتصالات', services: 'خدمات', security: 'أمن', other: 'أخرى' };
const IT_BCAT = { software: 'البرامج والاشتراكات', hardware: 'الأجهزة', services: 'الخدمات والعقود', cloud: 'الخدمات السحابية', telecom: 'الاتصالات', maintenance: 'الصيانة', staff: 'فريق التقنية', other: 'أخرى' };
const IT_CERTK = { ssl: 'شهادة SSL/TLS', code_signing: 'شهادة توقيع برمجيات', zatca: 'شهادة الفوترة (زاتكا)', domain: 'نطاق', dns: 'سجلات DNS', email: 'شهادة بريد', other: 'أخرى' };
const IT_GM = { manual: 'يدوي', round_robin: 'بالتناوب', load: 'الأقل انشغالا' };

/* ---------- small builders shared by the registers ---------- */
// a field from a spec { k, l, t, o, req, w, max, ph } and a row
function itFld(s, r, ctx) {
  const v = r ? r[s.k] : s.d, rq = s.req ? 'required' : '', nm = s.k;
  let x;
  if (s.t === 'sel') x = `<select name="${nm}" ${rq}>${s.blank ? '<option value="">—</option>' : ''}${(Array.isArray(s.o) ? s.o : Object.entries(s.o)).map(([k, t]) => opt(k, tr(t), v == null ? s.d : v)).join('')}</select>`;
  else if (s.t === 'emp') x = ctx.empSel(nm, v, s.req);
  else if (s.t === 'area') x = `<textarea name="${nm}" rows="${s.rows || 3}" maxlength="${s.max || 2000}" ${rq}>${esc(v == null ? '' : v)}</textarea>`;
  else if (s.t === 'bool') return `<label class="row" style="gap:8px;align-items:center"><input type="checkbox" name="${nm}" style="width:auto" ${v ? 'checked' : ''}> ${esc(tr(s.l))}</label>`;
  else if (s.t === 'date') x = `<input type="date" name="${nm}" value="${esc(v ? String(v).slice(0, 10) : '')}" ${rq}>`;
  else if (s.t === 'dt') x = `<input type="datetime-local" name="${nm}" value="${esc(v ? itLocal(v) : '')}" ${rq}>`;
  else if (s.t === 'num') x = inp(nm, v == null ? '' : v, `type="number" step="any" ${s.min != null ? `min="${s.min}"` : ''} ${s.maxv != null ? `max="${s.maxv}"` : ''} ${rq}`);
  else x = inp(nm, v == null ? '' : v, `maxlength="${s.max || 200}" ${s.ltr ? 'dir="ltr"' : ''} ${s.ph ? `placeholder="${esc(tr(s.ph))}"` : ''} ${rq}`);
  return field(s.l, x, s.w ? 'wide' : '');
}
const itLocal = v => { const d = new Date(v); return isNaN(d) ? '' : new Date(d.getTime() - d.getTimezoneOffset() * 6e4).toISOString().slice(0, 16); };
function itVals(spec, f) {
  const o = {};
  spec.forEach(s => { const v = f[s.k];
    o[s.k] = s.t === 'bool' ? !!v : s.t === 'num' ? (v === '' || v == null ? null : +v) : s.t === 'dt' ? (v ? new Date(v).toISOString() : null) : blank(typeof v === 'string' ? v.trim() : v); });
  return o;
}
// a register card: title, count, an add button, the table; rows open the form
function itCard(box, { title, note, rows, cols, add, onRow, empty, head = '', id = '' }) {
  const h = `<div class="card" ${id ? `id="${id}"` : ''} style="margin-bottom:14px"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><h2>${esc(tr(title))} <span class="badge num">${rows.length}</span></h2>
    <div class="row" style="gap:6px;flex-wrap:wrap">${head}${add ? `<button class="btn pri" data-add>${esc(tr(add))}</button>` : ''}</div></div>${note ? `<p class="muted small" style="margin-top:0">${esc(tr(note))}</p>` : ''}
    ${tbl(cols, rows, { onRow: !!onRow, empty: empty || 'لا توجد بيانات', cards: true })}</div>`;
  const w = document.createElement('div'); w.innerHTML = h; const card = w.firstElementChild; box.appendChild(card);
  if (add && onRow) $('[data-add]', card).onclick = () => onRow(null);
  if (onRow) bindRows(card, rows, onRow);
  return card;
}
// one record of a simple register: insert or update the table row
function itEdit(table, title, spec, r, ctx, o = {}) {
  const d = dlg(r ? (o.name ? o.name(r) : title) : tr(title), `<div class="fg">${spec.map(s => itFld(s, r, ctx)).join('')}${o.extra ? o.extra(r) : ''}</div>`,
    async (f, dd) => { const v = Object.assign(itVals(spec, f), o.fix ? o.fix(f, r) : {});
      if (r) await db.upd(table, { id: 'eq.' + r.id }, v); else await db.ins(table, Object.assign(v, { company_id: S.cid }));
      if (o.after) await o.after(f, dd, r); }, { wide: true });
  if (r && o.files) { const fb = $('#itfx', d); if (fb) fileBox(fb, 'it_files', 'ref_id', r.id).catch(() => {}); }
  if (r && o.del) { const bar = $('.df', d); if (bar) { bar.insertAdjacentHTML('afterbegin', `<button type="button" class="btn danger" id="itdel">${esc(tr('حذف'))}</button>`);
    $('#itdel', d).onclick = async () => { if (!await confirmBox(tr('حذف'), tr('يُحذف السجل نهائيا. متابعة؟'), tr('حذف'))) return; try { await db.del(table, { id: 'eq.' + r.id }); route(); } catch (e) { toast(e.message); } }; } }
  if (o.init) o.init(d, r);
  return d;
}
const itFilesBox = () => `<div class="wide" id="itfx"></div>`;
// the change history of a record (audit log)
async function itHistory(entity, id) {
  const rows = await db.rpc('it_history', { p_company: S.cid, p_entity: entity, p_id: id });
  modal(tr('سجل التغييرات'), rows.length ? rows.map(h => `<div class="small" style="border-bottom:1px solid var(--line);padding:6px 0"><b>${esc(h.by)}</b> · ${esc(tr({ insert: 'إضافة', update: 'تعديل', delete: 'حذف' }[h.action] || h.action))} · ${itDT(h.at)}
    ${h.fields ? `<div class="muted" dir="auto">${Object.entries(h.fields).map(([k, v]) => `${esc(k)}: ${esc(JSON.stringify(v[0]))} ← ${esc(JSON.stringify(v[1]))}`).join('<br>')}</div>` : ''}</div>`).join('') : `<p class="muted">${esc(tr('لا توجد تغييرات مسجلة'))}</p>`, { wide: true });
}

/* ---------- reading the customer's own CSV exports (in the browser) ---------- */
function itCsv(text) {
  const t = String(text || '').replace(/^﻿/, ''), first = t.split(/\r?\n/)[0] || '';
  const dl = [',', ';', '\t'].sort((a, b) => first.split(b).length - first.split(a).length)[0];
  const rows = []; let row = [], cur = '', q = false;
  for (let i = 0; i < t.length; i++) { const c = t[i];
    if (q) { if (c === '"' && t[i + 1] === '"') { cur += '"'; i++; } else if (c === '"') q = false; else cur += c; }
    else if (c === '"') q = true; else if (c === dl) { row.push(cur); cur = ''; } else if (c === '\n' || c === '\r') { if (c === '\r' && t[i + 1] === '\n') i++; row.push(cur); rows.push(row); row = []; cur = ''; } else cur += c; }
  if (cur || row.length) { row.push(cur); rows.push(row); }
  const head = (rows.shift() || []).map(h => h.trim().toLowerCase().replace(/[\s_\-.]+/g, ''));
  return rows.filter(r => r.some(x => String(x).trim())).map(r => { const o = {}; head.forEach((h, i) => o[h] = String(r[i] == null ? '' : r[i]).trim()); return o; });
}
// a column under any of its usual names
const itCol = (o, names) => { for (const n of names) { const k = n.toLowerCase().replace(/[\s_\-.]+/g, ''); if (o[k] != null && o[k] !== '') return o[k]; } return ''; };
const IT_COLS = { tag: ['tag', 'asset tag', 'assettag', 'asset', 'الوسم', 'رقم الجهاز'], serial: ['serial', 'serial number', 'serialnumber', 'الرقم التسلسلي'],
  hostname: ['hostname', 'host', 'device name', 'devicename', 'computer name', 'computername', 'device', 'اسم الجهاز', 'ip', 'ip address'] };
const itDev = o => ({ tag: itCol(o, IT_COLS.tag), serial: itCol(o, IT_COLS.serial), hostname: itCol(o, IT_COLS.hostname) });
const itDate = v => { v = String(v || '').trim(); if (/^\d{4}-\d{2}-\d{2}/.test(v)) return v.slice(0, 10); const m = v.match(/^(\d{1,2})[/.](\d{1,2})[/.](\d{4})/); return m ? `${m[3]}-${m[2].padStart(2, '0')}-${m[1].padStart(2, '0')}` : ''; };
function itImport(title, help, map, send) {
  dlg(tr(title), `<p class="small muted" style="margin-top:0">${esc(tr(help))}</p><div class="fg"><div class="wide"><label>${esc(tr('ملف CSV'))}</label><input type="file" id="itcsvf" accept=".csv,text/csv,.txt"></div>
    ${field('أو الصق الأسطر هنا (السطر الأول أسماء الأعمدة)', `<textarea id="itcsvt" rows="6" dir="ltr"></textarea>`, 'wide')}</div>`,
    async () => { const fl = $('#itcsvf').files[0], txt = fl ? await fl.text() : $('#itcsvt').value;
      const rows = itCsv(txt).map(map).filter(Boolean); if (!rows.length) throw new Error(tr('لا توجد أسطر مقروءة في الملف'));
      const r = await send(rows); toast(Object.entries(r || {}).map(([k, v]) => tr(IT_IMPK[k] || k) + ': ' + v).join(' · ')); }, { ok: tr('استيراد') });
}
const IT_IMPK = { imported: 'استُورد', updated: 'حُدّث', unmatched: 'لم يُطابق', unmatched_devices: 'أجهزة غير معروفة', unlicensed: 'بلا ترخيص مسجل', new: 'جديد', seen_again: 'تكرر' };

/* ---------- devices: details, life, history ---------- */
function itAssetForm(a) {
  const st = a ? (['assigned', 'disposed'].includes(a.status) ? null : ['ordered', 'in_stock', 'repair', 'retired', 'lost']) : ['ordered', 'in_stock'];
  dlg(a ? a.tag : tr('جهاز جديد'), `<div class="fg">${field('رقم الجهاز (الوسم)', inp('tag', a ? a.tag : '', 'maxlength="40" required'))}
      ${field('النوع', `<select name="kind">${Object.entries(IT_KIND).map(([k, v]) => opt(k, tr(v), a ? a.kind : 'laptop')).join('')}</select>`)}
      ${field('الشركة المصنعة', inp('brand', a ? a.brand || '' : '', 'maxlength="60"'))}${field('الطراز', inp('model', a ? a.model || '' : '', 'maxlength="80"'))}
      ${field('الرقم التسلسلي', inp('serial', a ? a.serial || '' : '', 'maxlength="80" dir="ltr"'))}${field('اسم الجهاز في الشبكة', inp('host', a ? a.hostname || '' : '', 'maxlength="120" dir="ltr"'))}
      ${field('تاريخ الشراء', `<input type="date" name="pur" value="${esc(a ? a.purchased_on || '' : '')}">`)}${field('التكلفة', inp('cost', a ? a.cost || '' : '', 'type="number" min="0" step="0.01"'))}
      ${field('الضمان حتى', `<input type="date" name="war" value="${esc(a ? a.warranty_until || '' : '')}">`)}
      ${st ? field('الحالة', `<select name="st">${st.map(k => opt(k, tr(IT_AST[k]), a ? a.status : 'in_stock')).join('')}</select>`) : ''}
      ${field('الموقع', inp('loc', a ? a.location || '' : '', 'maxlength="120"'))}
      <div class="wide"><h3>${esc(tr('أمان الجهاز'))}</h3></div>
      ${field('نظام التشغيل', inp('os', a ? a.os || '' : '', 'maxlength="60" dir="ltr"'))}${field('الإصدار', inp('osv', a ? a.os_version || '' : '', 'maxlength="60" dir="ltr"'))}
      ${field('آخر تحديث أمني', `<input type="date" name="patch" value="${esc(a ? a.last_patch_on || '' : '')}">`)}
      <div class="wide row" style="gap:14px;flex-wrap:wrap">${[['enc', 'encrypted', 'القرص مشفر'], ['av', 'av_ok', 'مضاد الفيروسات يعمل'], ['mdm', 'mdm', 'مسجل في إدارة الأجهزة'], ['byod', 'byod', 'جهاز شخصي للموظف']]
        .map(([n, k, t]) => `<label class="small"><input type="checkbox" name="${n}" style="width:auto" ${a && a[k] ? 'checked' : ''}> ${esc(tr(t))}</label>`).join('')}</div>
      ${field('ملاحظات', `<textarea name="notes" rows="2" maxlength="1000">${esc(a ? a.notes || '' : '')}</textarea>`, 'wide')}</div>`,
    async f => { const row = { tag: f.tag.trim(), kind: f.kind, brand: blank(f.brand), model: blank(f.model), serial: blank(f.serial), hostname: blank(f.host), purchased_on: blank(f.pur), cost: blank(f.cost),
        warranty_until: blank(f.war), location: blank(f.loc), notes: blank(f.notes), os: blank(f.os), os_version: blank(f.osv), last_patch_on: blank(f.patch), encrypted: !!f.enc, av_ok: !!f.av, mdm: !!f.mdm, byod: !!f.byod };
      if (st) row.status = f.st;
      if (a) await db.upd('it_assets', { id: 'eq.' + a.id }, row); else await db.ins('it_assets', Object.assign(row, { company_id: S.cid })); }, { wide: true });
}
async function itAssetView(a, ctx, book) {
  const hist = await db.rpc('it_asset_history', { p_asset: a.id }).catch(() => []);
  const fin = typeof can === 'function' && can('je');
  const B = (id, t, cls = '') => `<button type="button" class="btn sm ${cls}" data-aa="${id}">${esc(tr(t))}</button>`;
  const acts = [B('edit', 'تعديل البيانات')];
  if (['in_stock', 'repair'].includes(a.status)) acts.push(B('assign', 'تسليم لموظف', 'pri'));
  if (a.status === 'assigned') acts.push(B('return', 'استرجاع'));
  if (a.status === 'ordered') acts.push(B('received', 'استلام'));
  if (['in_stock', 'assigned'].includes(a.status)) acts.push(B('repair_out', 'إرسال للصيانة'));
  if (a.status === 'repair') acts.push(B('repair_in', 'عاد من الصيانة'));
  if (!['disposed'].includes(a.status)) acts.push(B('maintenance', 'تسجيل صيانة وتكلفتها'));
  if (['in_stock', 'assigned', 'repair'].includes(a.status)) acts.push(B('lost', 'مفقود', 'danger'));
  if (a.status === 'lost') acts.push(B('found', 'وُجد'));
  if (!['assigned', 'disposed'].includes(a.status)) acts.push(B('dispose', 'إتلاف أو تخلص', 'danger'));
  acts.push(B('label', 'طباعة الملصق'), B('history', 'سجل التغييرات'));
  if (fin && !a.fixed_asset_id && a.cost) acts.push(B('fa', 'تسجيل في الأصول الثابتة'));
  const maint = hist.filter(h => h.cost).reduce((s, h) => s + +h.cost, 0);
  const d = modal(a.tag + ' · ' + tr(IT_KIND[a.kind]), `<p class="small" style="margin-top:0"><span class="badge">${esc(tr(IT_AST[a.status]))}</span> ${esc([a.brand, a.model].filter(Boolean).join(' '))}${a.serial ? ' · <span dir="ltr">' + esc(a.serial) + '</span>' : ''}
      ${a.employee_id ? ' · ' + esc(ctx.en(a.employee_id)) : ''}${a.cost ? ' · ' + money(a.cost) : ''}${maint ? ' · ' + esc(tr('الصيانة')) + ' ' + money(maint) : ''}${book ? ` · ${esc(tr('الأصل الثابت'))} <span class="num">${esc(book.code)}</span> (${money(book.cost - book.depreciated)})` : ''}
      ${a.wipe_ref ? ` · ${esc(tr('شهادة مسح البيانات'))} <span class="num">${esc(a.wipe_ref)}</span>` : ''}</p>
    <div class="row" style="gap:6px;flex-wrap:wrap;margin-bottom:10px">${acts.join('')}</div>
    <h3>${esc(tr('حياة الجهاز'))}</h3>${hist.length ? hist.map(h => `<div class="small" style="border-bottom:1px solid var(--line);padding:5px 0"><b>${esc(tr(IT_EV[h.kind] || h.kind))}</b>${h.employee ? ' · ' + esc(uT(h.employee)) : ''}${h.cost ? ' · ' + money(h.cost) : ''} · ${itDT(h.at)} · ${esc(h.by || '')}
      ${h.sign ? ` <span class="badge ${h.sign === 'signed' ? 'ok' : 'wait'}">${esc(tr(h.sign === 'signed' ? 'وقّع الاستلام' : h.sign === 'pending' ? 'بانتظار التوقيع' : 'أُلغي التوقيع'))}</span>` : ''}${h.note ? `<div class="muted">${esc(uN(h.note))}</div>` : ''}</div>`).join('') : `<p class="muted small">—</p>`}
    <div id="itaf" style="margin-top:10px"></div>`, { wide: true });
  fileBox($('#itaf', d), 'it_files', 'ref_id', a.id).catch(() => {});
  const run = async (fn, args, msg) => { try { const r = await db.rpc(fn, args); toast(tr(msg)); route(); return r; } catch (e) { toast(e.message); } };
  $$('[data-aa]', d).forEach(b => b.onclick = async () => { const k = b.dataset.aa; d.close();
    if (k === 'edit') return itAssetForm(a);
    if (k === 'history') return itHistory('it_assets', a.id);
    if (k === 'label') { const w = document.createElement('div'); w.innerHTML = `<div style="text-align:center;width:60mm"><div style="font-size:9pt">${esc(S.company && uN(S.company.name) || '')}</div>${barcodeSvg(a.tag, { h: 30 })}<b>${esc(a.tag)}</b></div>`; return printWith(w.firstElementChild, '@page{size:70mm 40mm;margin:3mm}'); }
    if (k === 'assign') return dlg(tr('تسليم لموظف'), `<div class="fg">${field('الموظف', ctx.empSel('emp', '', true), 'wide')}${field('ملاحظة', inp('note', '', 'maxlength="500"'), 'wide')}
        <label class="row wide" style="gap:8px"><input type="checkbox" name="sign" style="width:auto" checked> ${esc(tr('اطلب توقيع الموظف على الاستلام في «توقيعاتي»'))}</label>
        <p class="muted small wide">${esc(tr('يُسجَّل الجهاز عهدة على الموظف فتظهر في مخالصته عند انتهاء خدمته.'))}</p></div>`,
      async f => { await db.rpc('it_asset_assign', { p_asset: a.id, p_emp: f.emp, p_note: blank(f.note), p_sign: !!f.sign }); toast(tr('سُلّم الجهاز وسُجّلت العهدة')); });
    if (k === 'return') return dlg(tr('استرجاع'), `<div class="fg"><label class="row wide" style="gap:8px"><input type="checkbox" name="dmg" style="width:auto"> ${esc(tr('به تلف (يذهب للصيانة)'))}</label>${field('ملاحظة', inp('note', '', 'maxlength="500"'), 'wide')}</div>`,
      async f => { await db.rpc('it_asset_return', { p_asset: a.id, p_damaged: !!f.dmg, p_note: blank(f.note) }); toast(tr('استُرجع الجهاز وأُغلقت العهدة')); });
    if (['maintenance', 'repair_out', 'repair_in', 'lost', 'found', 'received'].includes(k)) return dlg(tr(IT_EV[k] || 'صيانة'), `<div class="fg">${['maintenance', 'repair_in'].includes(k) ? field('التكلفة', inp('cost', '', 'type="number" min="0" step="0.01"')) : ''}${field('ملاحظة', inp('note', '', `maxlength="1000" ${k === 'lost' ? 'required' : ''}`), 'wide')}</div>`,
      async f => { await db.rpc('it_asset_event', { p_asset: a.id, p_kind: k, p_cost: f.cost ? +f.cost : null, p_note: blank(f.note) }); });
    if (k === 'dispose') return dlg(tr('إتلاف أو تخلص'), `<div class="fg">${field('الطريقة', itSel('m', IT_DISP, 'recycled'))}${field('رقم شهادة مسح البيانات', inp('w', '', 'maxlength="120"'))}${field('ملاحظة', inp('note', '', 'maxlength="500"'), 'wide')}
        <p class="muted small wide">${esc(tr('الأجهزة التي تحفظ بيانات لا يُتخلص منها قبل مسح بياناتها وتسجيل رقم الشهادة. أرفق الشهادة في مرفقات الجهاز.'))}</p></div>`,
      async f => { const r = await db.rpc('it_asset_dispose', { p_asset: a.id, p_method: f.m, p_wipe_ref: f.w, p_note: blank(f.note) });
        toast(r && r.fixed_asset_to_dispose ? tr('أُتلف الجهاز. على المالية استبعاد الأصل الثابت') + ' ' + r.fixed_asset_to_dispose : tr('أُتلف الجهاز')); });
    if (k === 'fa') return dlg(tr('تسجيل في الأصول الثابتة'), `<div class="fg">${field('العمر الإنتاجي (أشهر)', inp('life', '36', 'type="number" min="1" max="600" required'))}${field('الفئة', inp('cat', tr('تقنية المعلومات'), 'maxlength="60"'))}
        <p class="muted small wide">${esc(tr('يُضاف الجهاز لسجل الأصول الثابتة بتكلفته ليُهلك شهريا، بلا قيد شراء جديد لأن فاتورة الشراء قيدته.'))}</p></div>`,
      async f => { await db.rpc('it_asset_capitalize', { p_asset: a.id, p_life_months: +f.life, p_category: blank(f.cat) }); toast(tr('سُجّل في الأصول الثابتة')); });
  });
}
// devices received against a purchase order (or ordered and not yet received)
async function itReceivePo() {
  const pos = await db.rpc('it_po_list', { p_company: S.cid }).catch(() => []);
  dlg(tr('استلام من أمر شراء'), `<div class="fg">${field('أمر الشراء', `<select name="po"><option value="">${esc(tr('بدون أمر شراء'))}</option>${pos.map(p => opt(p.id, p.no + ' · ' + (uT(p.party) || '') + ' · ' + p.date)).join('')}</select>`, 'wide')}
      ${field('الأجهزة (سطر لكل جهاز: الوسم | النوع | الشركة | الطراز | الرقم التسلسلي | التكلفة)', `<textarea name="rows" rows="6" dir="ltr" placeholder="LT-101 | laptop | Dell | 7440 | SN123 | 4600" required></textarea>`, 'wide')}
      <p class="muted small wide">${esc(tr('الأنواع'))}: ${Object.keys(IT_KIND).join(', ')}</p>
      <label class="row wide" style="gap:8px"><input type="checkbox" name="ord" style="width:auto"> ${esc(tr('طُلبت ولم تصل بعد'))}</label></div>`,
    async f => { const rows = f.rows.split('\n').map(l => l.trim()).filter(Boolean).map(l => { const [tag, kind, brand, model, serial, cost] = l.split('|').map(x => (x || '').trim());
        return { tag, kind: IT_KIND[kind] ? kind : 'other', brand, model, serial, cost: cost && !isNaN(+cost) ? +cost : '', ordered: !!f.ord }; });
      const n = await db.rpc('it_assets_receive', { p_company: S.cid, p_po: blank(f.po), p_rows: rows }); toast(tr('سُجّل') + ' ' + n + ' ' + tr('جهاز')); }, { wide: true });
}

/* ---------- software, licences (SAM) ---------- */
async function itSoftwareTab(box, ctx) {
  const [sw, su, ven, sam, cc] = await Promise.all([db.get('it_software', { company_id: 'eq.' + S.cid, order: 'name' }), db.get('it_software_users', { company_id: 'eq.' + S.cid }),
    db.get('it_vendors', { company_id: 'eq.' + S.cid, order: 'name', select: 'id,name' }).catch(() => []), db.rpc('it_sam_report', { p_company: S.cid }).catch(() => ({ software: [], unlicensed: [] })),
    db.get('cost_centers', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => [])]);
  const users = id => su.filter(u => u.software_id === id);
  const yearCost = s => !s.cost ? 0 : s.billing === 'monthly' ? s.cost * 12 : s.billing === 'yearly' ? s.cost : 0;
  const form = s => dlg(s ? uN(s.name) : tr('برنامج أو اشتراك'), `<div class="fg">${field('الاسم', inp('name', s ? s.name : '', 'maxlength="120" required'))}${field('المزوّد', inp('vendor', s ? s.vendor || '' : '', 'maxlength="120"'))}
      ${ven.length ? field('مورد التقنية', `<select name="vid">${none(s && s.vendor_id)}${ven.map(v => opt(v.id, uN(v.name), s && s.vendor_id)).join('')}</select>`) : ''}
      ${field('النوع', `<select name="kind">${Object.entries(IT_SWK).map(([k, v]) => opt(k, tr(v), s ? s.kind : 'subscription')).join('')}</select>`)}${field('نوع الترخيص', itSel('lic', IT_LIC, s ? s.license_type : 'user'))}
      ${field('عدد التراخيص', inp('seats', s && s.seats != null ? s.seats : '', 'type="number" min="0"'))}${field('تكلفة الترخيص الواحد في السنة', inp('unit', s && s.unit_cost != null ? s.unit_cost : '', 'type="number" min="0" step="0.01"'))}
      ${field('التكلفة', inp('cost', s ? s.cost || '' : '', 'type="number" min="0" step="0.01"'))}${field('الدفع', `<select name="bill">${Object.entries(IT_BILL).map(([k, v]) => opt(k, tr(v), s ? s.billing : 'yearly')).join('')}</select>`)}
      ${field('التجديد في', `<input type="date" name="ren" value="${esc(s ? s.renews_on || '' : '')}">`)}${field('المسؤول', ctx.empSel('own', s ? s.owner_emp : ''))}
      ${cc.length ? field('مركز التكلفة', `<select name="cc">${none(s && s.cost_center_id)}${cc.map(c => opt(c.id, uN(c.name), s && s.cost_center_id)).join('')}</select>`) : ''}
      ${field('يُسترجع الترخيص بعد عدم الاستخدام (أيام)', inp('rd', s ? s.reclaim_days : 90, 'type="number" min="7" max="730"'))}
      ${field('ملاحظات', `<textarea name="notes" rows="2" maxlength="1000">${esc(s ? s.notes || '' : '')}</textarea>`, 'wide')}
      ${s ? field('المستخدمون', `<select name="users" multiple size="8" style="height:auto">${ctx.act.map(e => `<option value="${e.id}" ${users(s.id).some(u => u.employee_id === e.id) ? 'selected' : ''}>${esc(uT(e.full_name))}</option>`).join('')}</select>`, 'wide') : ''}
      ${s ? field('الحالة', `<select name="act">${opt('true', tr('نشط'), String(s.active))}${opt('false', tr('موقوف'), String(s.active))}</select>`) : ''}</div>`,
    async (f, d) => { const row = { name: f.name.trim(), vendor: blank(f.vendor), vendor_id: blank(f.vid), kind: f.kind, license_type: f.lic, seats: f.seats === '' ? null : +f.seats, unit_cost: f.unit === '' ? null : +f.unit,
        cost: blank(f.cost), billing: f.bill, renews_on: blank(f.ren), owner_emp: blank(f.own), cost_center_id: blank(f.cc), reclaim_days: +f.rd || 90, notes: blank(f.notes) };
      if (!s) { await db.ins('it_software', Object.assign(row, { company_id: S.cid })); return; }
      await db.upd('it_software', { id: 'eq.' + s.id }, Object.assign(row, { active: f.act === 'true' }));
      const want = [...$('select[name=users]', d).selectedOptions].map(o => o.value), had = users(s.id).map(u => u.employee_id);
      for (const e of want.filter(x => !had.includes(x))) await db.ins('it_software_users', { software_id: s.id, employee_id: e, company_id: S.cid });
      for (const e of had.filter(x => !want.includes(x) && $(`select[name=users] option[value="${x}"]`, d))) await db.del('it_software_users', { software_id: 'eq.' + s.id, employee_id: 'eq.' + e }); }, { wide: true });
  box.innerHTML = '';
  itCard(box, { title: 'البرامج والاشتراكات', rows: sw, add: '+ برنامج', onRow: form, empty: 'لا توجد برامج مسجلة',
    note: tr('التكلفة السنوية للاشتراكات النشطة') + ': ' + moneyN(sw.filter(s => s.active).reduce((a, s) => a + yearCost(s), 0)),
    cols: [{ t: 'البرنامج', h: s => `<b>${esc(uN(s.name))}</b>${s.active ? '' : ` <span class="badge">${esc(tr('موقوف'))}</span>`}<div class="small muted">${esc(s.vendor || '')} · ${esc(tr(IT_SWK[s.kind]))} · ${esc(tr(IT_LIC[s.license_type] || ''))}</div>` },
      { t: 'التراخيص', r: 1, h: s => { const n = users(s.id).length; return `<span class="num ${s.seats != null && n > s.seats ? 'bad' : ''}">${n}${s.seats != null ? ' / ' + s.seats : ''}</span>`; } },
      { t: 'التكلفة', r: 1, h: s => s.cost ? money(s.cost) + ` <span class="small muted">${esc(tr(IT_BILL[s.billing]))}</span>` : '—' },
      { t: 'التجديد', h: s => fdate(s.renews_on) + (s.renews_on && s.renews_on <= addDays(today(), 30) ? ` <span class="badge wait">${esc(tr('قريب'))}</span>` : '') }] });
  const c = itCard(box, { title: 'موقف التراخيص', rows: sam.software, empty: 'لا توجد برامج',
    note: 'المستخدم فعلا مقابل المملوك. الترخيص لكل جهاز يُعدّ من الأجهزة المثبت عليها البرنامج (من استيراد أداة الجرد لديكم). غير المستخدم: موظف انتهت خدمته أو لم يستخدم البرنامج خلال مدة الاسترجاع.',
    head: `<button class="btn" id="itimi">${esc(tr('استيراد البرامج المثبتة'))}</button><button class="btn" id="itimu">${esc(tr('استيراد آخر استخدام'))}</button>`,
    cols: [{ t: 'البرنامج', h: s => `<b>${esc(uN(s.name))}</b><div class="small muted">${esc(tr(IT_LIC[s.type] || ''))}</div>` },
      { t: 'المستخدم / المملوك', r: 1, h: s => `<span class="num ${s.seats != null && s.used > s.seats ? 'bad' : ''}">${s.used}${s.seats != null ? ' / ' + s.seats : ''}</span>` },
      { t: 'أجهزة مثبت عليها', r: 1, h: s => s.devices }, { t: 'تكلفة الترخيص', r: 1, h: s => s.seat_cost ? money(s.seat_cost) : '—' },
      { t: 'غير مستخدمة', h: s => s.idle.length ? `${s.idle.map(i => esc(uN(i.name)) + (i.left ? ` <span class="badge bad">${esc(tr('انتهت خدمته'))}</span>` : '')).join('، ')}
          <div><button class="btn sm" data-rcl="${s.id}">${esc(tr('استرجاع'))} ${s.idle.length}</button>${s.seat_cost ? ` <span class="small ok">${esc(tr('توفير'))} ${money(s.seat_cost * s.idle.length)}</span>` : ''}</div>` : '—' }] });
  if (sam.unlicensed.length) itCard(box, { title: 'برامج مثبتة بلا ترخيص مسجل', rows: sam.unlicensed, cols: [{ t: 'البرنامج', h: u => esc(uN(u.name)) }, { t: 'الأجهزة', r: 1, h: u => u.devices }] });
  $$('[data-rcl]', c).forEach(b => b.onclick = e => { e.stopPropagation(); const s = sam.software.find(x => x.id === b.dataset.rcl);
    confirmBox(tr('استرجاع التراخيص'), tr('تُسحب التراخيص غير المستخدمة من') + ' ' + s.idle.map(i => uN(i.name)).join('، '), tr('استرجاع')).then(async ok => { if (!ok) return;
      const n = await db.rpc('it_sam_reclaim', { p_software: s.id, p_emps: s.idle.map(i => i.employee) }); toast(tr('استُرجع') + ' ' + n); route(); }); });
  $('#itimi', c).onclick = () => itImport('استيراد البرامج المثبتة', 'من تقرير أداة جرد الأجهزة أو إدارة الأجهزة لديكم: عمود للجهاز (الوسم أو الرقم التسلسلي أو اسم الجهاز) واسم البرنامج وإصداره.',
    o => { const dv = itDev(o), name = itCol(o, ['name', 'software', 'application', 'display name', 'displayname', 'product', 'البرنامج']); return name ? Object.assign(dv, { name, version: itCol(o, ['version', 'الإصدار']), publisher: itCol(o, ['publisher', 'vendor', 'الناشر']) }) : null; },
    rows => db.rpc('it_installs_import', { p_company: S.cid, p_rows: rows }));
  $('#itimu', c).onclick = () => dlg(tr('استيراد آخر استخدام'), `<div class="fg">${field('البرنامج', `<select name="sw" required>${sw.map(s => opt(s.id, uN(s.name))).join('')}</select>`, 'wide')}</div>`, async f => {
    itImport('استيراد آخر استخدام', 'من تقرير المستخدمين في لوحة إدارة البرنامج: البريد أو الرقم الوظيفي وتاريخ آخر دخول.',
      o => { const d = itDate(itCol(o, ['last used', 'lastused', 'last login', 'lastlogin', 'last sign in', 'lastsignin', 'last activity', 'lastactivity', 'آخر استخدام'])); return d ? { email: itCol(o, ['email', 'user', 'username', 'upn', 'البريد']), emp_no: itCol(o, ['emp no', 'empno', 'employee number', 'الرقم الوظيفي']), last_used: d } : null; },
      rows => db.rpc('it_usage_import', { p_software: f.sw, p_rows: rows })); });
}

/* ---------- access register: systems, levels, privileged and temporary access ---------- */
async function itAccessTab(box, ctx) {
  const [ac, sys] = await Promise.all([db.get('it_access', { company_id: 'eq.' + S.cid, order: 'revoked_on.nullsfirst,system' }), db.get('it_systems', { company_id: 'eq.' + S.cid, order: 'name' }).catch(() => [])]);
  const sm = {}; sys.forEach(s => sm[s.id] = s);
  const live = ac.filter(a => !a.revoked_on), days = a => { const s = sm[a.system_id]; return a.privileged ? (s ? s.priv_review_days : 30) : (s ? s.review_days : 90); };
  const due = a => !a.revoked_on && (a.reviewed_on || a.granted_on) < addDays(today(), -days(a));
  const who = (S.myEmp && S.myEmp.full_name) || S.session.user.email;
  const form = a => { const d = dlg(a ? a.system : tr('صلاحية جديدة'), `<div class="fg">${field('الموظف', ctx.empSel('emp', a ? a.employee_id : '', true))}
        ${field('النظام', `<select name="sid">${none(a && a.system_id, tr('نظام آخر (اكتب اسمه)'))}${sys.filter(s => !s.is_waad && s.active).map(s => opt(s.id, uN(s.name), a && a.system_id)).join('')}</select>`)}
        ${field('اسم النظام', `<input name="sys" list="itsys" maxlength="120" value="${esc(a ? a.system : '')}"><datalist id="itsys">${['البريد الإلكتروني', 'الخدمات المصرفية للشركات', 'التخزين السحابي', 'نظام المحاسبة السابق', 'الشبكة الداخلية (VPN)', 'منصة قوى', 'منصة مدد', 'التأمينات الاجتماعية', 'فاتورة (زاتكا)'].map(x => `<option value="${esc(x)}">`).join('')}</datalist>`)}
        ${field('المستوى', `<input name="lvl" list="itlvl" maxlength="80" value="${esc(a ? a.level || '' : '')}" placeholder="${esc(tr('مثال: مدير، قراءة فقط'))}"><datalist id="itlvl"></datalist>`)}
        ${field('تاريخ المنح', `<input type="date" name="on" value="${esc(a ? a.granted_on : today())}" required>`)}${field('تنتهي في (للوصول المؤقت)', `<input type="date" name="exp" value="${esc(a ? a.expires_on || '' : '')}">`)}
        <label class="row" style="gap:8px"><input type="checkbox" name="pv" style="width:auto" ${a && a.privileged ? 'checked' : ''}> ${esc(tr('صلاحية مميزة (مدير نظام)'))}</label>
        ${field('ملاحظات', inp('notes', a ? a.notes || '' : '', 'maxlength="500"'), 'wide')}</div>`,
      async f => { if (!f.sid && !(f.sys || '').trim()) throw new Error(tr('اختر النظام أو اكتب اسمه'));
        const row = { employee_id: f.emp, system_id: blank(f.sid), system: (f.sys || '').trim() || '-', level: blank(f.lvl), granted_on: f.on, expires_on: blank(f.exp), privileged: !!f.pv, notes: blank(f.notes) };
        if (a) await db.upd('it_access', { id: 'eq.' + a.id }, row); else await db.ins('it_access', Object.assign(row, { company_id: S.cid, granted_by: who })); });
    const fill = () => { const s = sm[$('select[name=sid]', d).value]; $('#itlvl', d).innerHTML = s ? (s.levels || []).map(l => `<option value="${esc(l)}">`).join('') : ''; };
    $('select[name=sid]', d).onchange = fill; fill();
    if (a) { const bar = $('.df', d); if (bar) { bar.insertAdjacentHTML('afterbegin', `<button type="button" class="btn" id="ithx">${esc(tr('سجل التغييرات'))}</button>`); $('#ithx', d).onclick = () => { d.close(); itHistory('it_access', a.id); }; } } };
  box.innerHTML = '';
  const card = itCard(box, { title: 'صلاحيات الموظفين في الأنظمة', rows: live.concat(ac.filter(a => a.revoked_on).slice(0, 100)), add: '+ صلاحية', onRow: form, empty: 'لا توجد صلاحيات مسجلة',
    note: 'سجّل كل نظام عند كل موظف، وأكّد كل صلاحية في موعد مراجعتها (الصلاحية المميزة أقصر)، وأغلقها عند انتهاء خدمته. الوصول المؤقت يُغلق وحده عند انتهاء مدته.',
    cols: [{ t: 'الموظف', h: a => esc(ctx.en(a.employee_id)) + (ctx.em[a.employee_id] && ctx.em[a.employee_id].end_date && !a.revoked_on ? ` <span class="badge bad">${esc(tr('انتهت خدمته'))}</span>` : '') },
      { t: 'النظام', h: a => esc(a.system) + (a.level ? `<div class="small muted">${esc(a.level)}</div>` : '') + (a.privileged ? ` <span class="badge bad">${esc(tr('مميزة'))}</span>` : '') + (a.expires_on && !a.revoked_on ? ` <span class="badge wait">${esc(tr('حتى'))} ${esc(a.expires_on)}</span>` : '') },
      { t: 'منذ', h: a => fdate(a.granted_on) },
      { t: 'آخر مراجعة', h: a => a.revoked_on ? `<span class="badge">${esc(tr('مغلقة'))} ${esc(a.revoked_on)}</span>${a.revoke_reason ? `<div class="small muted">${esc(a.revoke_reason)}</div>` : ''}` : fdate(a.reviewed_on) + (due(a) ? ` <span class="badge wait">${esc(tr('تحتاج مراجعة'))}</span>` : '') },
      { t: '', h: a => a.revoked_on ? '' : `<div class="row" style="gap:4px;flex-wrap:nowrap"><button class="btn sm" data-itrv="${a.id}">${esc(tr('تأكيد'))}</button><button class="btn sm danger" data-itrk="${a.id}">${esc(tr('إغلاق'))}</button></div>` }] });
  $$('[data-itrv]', card).forEach(b => b.onclick = async e => { e.stopPropagation(); await db.upd('it_access', { id: 'eq.' + b.dataset.itrv }, { reviewed_on: today(), reviewed_by: who }); toast(tr('تم التأكيد')); route(); });
  $$('[data-itrk]', card).forEach(b => b.onclick = e => { e.stopPropagation(); dlg(tr('إغلاق الصلاحية'), `<div class="fg">${field('السبب', inp('why', '', 'maxlength="500"'), 'wide')}</div>`,
    async f => { await db.upd('it_access', { id: 'eq.' + b.dataset.itrk }, { revoked_on: today(), revoked_by: who, revoke_reason: blank(f.why) }); toast(tr('أُغلقت الصلاحية')); }); });
}

/* ---------- changes: affected items, conflicts, freezes, the board, the review after; a calendar ---------- */
async function itChangesTab(box, ctx) {
  const [ch, cis, links, fr] = await Promise.all([db.get('it_changes', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 300 }), db.get('it_cis', { company_id: 'eq.' + S.cid, status: 'eq.active', order: 'name', select: 'id,name' }).catch(() => []),
    db.get('it_change_cis', { company_id: 'eq.' + S.cid }).catch(() => []), db.get('it_freezes', { company_id: 'eq.' + S.cid, order: 'starts_at' }).catch(() => [])]);
  const projs = await db.get('projects', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => []);   // 0303: a change belongs to a project
  const view = c => { const ed = !c || c.status === 'draft', mine = c ? links.filter(l => l.change_id === c.id).map(l => l.ci_id) : [];
    const d = dlg(c ? c.no + ' · ' + uT(c.title) : tr('طلب تغيير'), `<div class="fg">${field('التغيير', inp('title', c ? c.title : '', 'maxlength="200" required' + (ed ? '' : ' disabled')), 'wide')}
        ${field('النوع', `<select name="kind" ${ed ? '' : 'disabled'}>${Object.entries(IT_CHK).map(([k, v]) => opt(k, tr(v), c ? c.kind : 'normal')).join('')}</select>`)}
        ${field('الخطورة', `<select name="risk" ${ed ? '' : 'disabled'}>${Object.entries(IT_RISK).map(([k, v]) => opt(k, tr(v), c ? c.risk : 'medium')).join('')}</select>`)}
        ${field('من', `<input type="datetime-local" name="s" value="${esc(c && c.starts_at ? itLocal(c.starts_at) : '')}" ${ed ? '' : 'disabled'}>`)}${field('إلى', `<input type="datetime-local" name="e" value="${esc(c && c.ends_at ? itLocal(c.ends_at) : '')}" ${ed ? '' : 'disabled'}>`)}
        ${cis.length ? field('العناصر المتأثرة', `<select name="cis" multiple size="5" style="height:auto" ${ed ? '' : 'disabled'}>${cis.map(x => `<option value="${x.id}" ${mine.includes(x.id) ? 'selected' : ''}>${esc(uN(x.name))}</option>`).join('')}</select>`, 'wide') : ''}
        ${field('السبب', `<textarea name="reason" rows="2" maxlength="2000" ${ed ? '' : 'disabled'}>${esc(c ? c.reason || '' : '')}</textarea>`, 'wide')}
        ${field('خطة التنفيذ', `<textarea name="plan" rows="3" maxlength="4000" ${ed ? '' : 'disabled'}>${esc(c ? c.plan || '' : '')}</textarea>`, 'wide')}
        ${field('خطة التراجع', `<textarea name="rb" rows="2" maxlength="4000" ${ed ? '' : 'disabled'}>${esc(c ? c.rollback || '' : '')}</textarea>`, 'wide')}
        ${projs.length || (c && c.project_id) ? field('المشروع', `<select id="chpj">${none(c ? c.project_id : '')}${projs.map(p => opt(p.id, uN(p.name), c ? c.project_id : '')).join('')}</select>`) : ''}
        <div class="wide" id="chck"></div>
        ${c && !ed ? `<div class="wide small">${esc(tr('الحالة'))}: <b>${esc(tr(IT_CHS[c.status]))}</b>${c.approver_name ? ' · ' + esc(c.approver_name) : ''}${c.decision_note ? ' · ' + esc(uN(c.decision_note)) : ''}${c.result_note ? `<div>${esc(tr('النتيجة'))}: ${esc(c.result_note)}</div>` : ''}
            ${c.pir ? `<div>${esc(tr('مراجعة ما بعد التنفيذ'))}: <span class="badge ${c.pir_ok ? 'ok' : 'bad'}">${esc(tr(c.pir_ok ? 'حقق هدفه' : 'لم يحقق هدفه'))}</span> ${esc(c.pir)}</div>` : ''}</div>` + field('ملاحظة', `<textarea id="chn" rows="2" maxlength="2000"></textarea>`, 'wide')
          + `<div class="wide row" style="gap:6px;flex-wrap:wrap">${c.status === 'submitted' ? `<button type="button" class="btn pri" data-cha="approve">${esc(tr('اعتماد'))}</button><button type="button" class="btn danger" data-cha="reject">${esc(tr('رفض'))}</button>` : ''}
            ${c.status === 'approved' ? `<button type="button" class="btn pri" data-cha="done">${esc(tr('نُفّذ بنجاح'))}</button><button type="button" class="btn danger" data-cha="failed">${esc(tr('فشل التنفيذ'))}</button>` : ''}
            ${['submitted', 'approved'].includes(c.status) ? `<button type="button" class="btn" data-cha="cancelled">${esc(tr('إلغاء'))}</button>` : ''}
            ${['done', 'failed'].includes(c.status) && !c.pir ? `<button type="button" class="btn" data-chp="1">${esc(tr('حقق هدفه'))}</button><button type="button" class="btn" data-chp="0">${esc(tr('لم يحقق هدفه'))}</button>` : ''}</div>` : ''}
        ${c ? itFilesBox() : ''}</div>`,
      async f => { if (!ed) return; const row = { title: f.title.trim(), kind: f.kind, risk: f.risk, starts_at: f.s ? new Date(f.s).toISOString() : null, ends_at: f.e ? new Date(f.e).toISOString() : null, reason: blank(f.reason), plan: blank(f.plan), rollback: blank(f.rb) };
        let id = c && c.id; if (c) await db.upd('it_changes', { id: 'eq.' + c.id }, row); else { const [n] = await db.ins('it_changes', Object.assign(row, { company_id: S.cid })); id = n && n.id; }
        const sel = $('select[name=cis]', $('#dlg')); const want = sel ? [...sel.selectedOptions].map(o => o.value) : [];
        for (const x of want.filter(x => !mine.includes(x))) await db.ins('it_change_cis', { change_id: id, ci_id: x, company_id: S.cid });
        for (const x of mine.filter(x => !want.includes(x) && sel && [...sel.options].some(o => o.value === x))) await db.del('it_change_cis', { change_id: 'eq.' + id, ci_id: 'eq.' + x });
        const pj = $('#chpj', $('#dlg')); if (id && pj && !c && pj.value) await db.rpc('it_project_link', { p_kind: 'change', p_id: id, p_project: pj.value });
        if (id) await db.rpc('it_change_step', { p_id: id, p_action: 'submit' }); }, { ok: ed ? tr('إرسال للاعتماد') : tr('إغلاق'), wide: true });
    // an existing change's project is saved at once (also after it was submitted)
    if (c && $('#chpj', d)) $('#chpj', d).onchange = async ev => { try { await db.rpc('it_project_link', { p_kind: 'change', p_id: c.id, p_project: blank(ev.target.value) }); c.project_id = blank(ev.target.value); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } };
    if (c) { fileBox($('#itfx', d), 'it_files', 'ref_id', c.id).catch(() => {});
      db.rpc('it_change_check', { p_id: c.id }).then(x => { const b = $('#chck', d); if (!b) return;
        b.innerHTML = [x.impact.length ? `<div class="note"><b>${esc(tr('يتأثر أيضا'))}:</b> ${x.impact.map(i => esc(uN(i.name))).join('، ')}</div>` : '',
          x.conflicts.length ? `<div class="note bad"><b>${esc(tr('تغييرات أخرى على نفس العناصر في نفس الوقت'))}:</b> ${x.conflicts.map(o => esc(o.no + ' ' + uT(o.title))).join('، ')}</div>` : '',
          x.freezes.length ? `<div class="note bad"><b>${esc(tr('في فترة تجميد'))}:</b> ${x.freezes.map(o => esc(uT(o.title))).join('، ')}</div>` : '',
          x.approvals.length ? `<div class="small"><b>${esc(tr('قرارات مجلس التغيير'))}:</b> ${x.approvals.map(a => `${esc(uN(a.name))} <span class="badge ${a.ok ? 'ok' : 'bad'}">${esc(tr(a.ok ? 'اعتمد' : 'رفض'))}</span>`).join(' · ')}</div>` : ''].join(''); }).catch(() => {}); }
    $$('#dlg [data-cha]').forEach(b => b.onclick = async () => { try { await db.rpc('it_change_step', { p_id: c.id, p_action: b.dataset.cha, p_note: blank($('#chn').value.trim()) }); $('#dlg').close(); route(); } catch (e) { toast(e.message); } });
    $$('#dlg [data-chp]').forEach(b => b.onclick = async () => { try { await db.rpc('it_change_pir', { p_id: c.id, p_ok: b.dataset.chp === '1', p_note: $('#chn').value.trim() }); $('#dlg').close(); route(); } catch (e) { toast(e.message); } });
    return d; };
  box.innerHTML = '';
  itCard(box, { title: 'إدارة التغييرات', rows: ch, add: '+ طلب تغيير', onRow: view, empty: 'لا توجد طلبات تغيير',
    note: 'أي تغيير على الأنظمة أو الشبكة يُعتمد قبل تنفيذه. التغيير القياسي معتمد مسبقا، والعالي الخطورة يعتمده المالك أو مدير النظام، ولا يعتمد صاحب التغيير تغييره. عدد المعتمدين (مجلس التغيير) من الإعدادات، ولا يُرسل تغيير عادي في فترة تجميد.',
    cols: [{ t: 'الرقم', h: c => `<span class="num">${esc(c.no)}</span>` }, { t: 'التغيير', h: c => esc(uT(c.title)) + `<div class="small muted">${esc(tr(IT_CHK[c.kind]))} · ${esc(uT(c.requester_name) || '')}</div>` },
      { t: 'الخطورة', h: c => `<span class="badge ${c.risk === 'high' ? 'bad' : c.risk === 'medium' ? 'wait' : ''}">${esc(tr(IT_RISK[c.risk]))}</span>` }, { t: 'الموعد', h: c => itDT(c.starts_at) },
      { t: 'الحالة', h: c => `<span class="badge ${['done', 'approved'].includes(c.status) ? 'ok' : ['rejected', 'failed'].includes(c.status) ? 'bad' : 'wait'}">${esc(tr(IT_CHS[c.status]))}</span>` }] });
  const up = ch.filter(c => c.starts_at && ['submitted', 'approved'].includes(c.status) && new Date(c.ends_at || c.starts_at) >= new Date()).map(c => ({ at: c.starts_at, end: c.ends_at, t: c.no + ' · ' + c.title, k: 'c' }))
    .concat(fr.filter(f => new Date(f.ends_at) >= new Date()).map(f => ({ at: f.starts_at, end: f.ends_at, t: f.title, k: 'f', id: f.id }))).sort((a, b) => String(a.at).localeCompare(String(b.at)));
  itCard(box, { title: 'تقويم التغييرات وفترات التجميد', rows: up, empty: 'لا توجد تغييرات قادمة', add: '+ فترة تجميد',
    onRow: r => r && r.k === 'c' ? null : itEdit('it_freezes', 'فترة تجميد', [{ k: 'title', l: 'العنوان', req: 1, max: 120, w: 1 }, { k: 'starts_at', l: 'من', t: 'dt', req: 1 }, { k: 'ends_at', l: 'إلى', t: 'dt', req: 1 }, { k: 'note', l: 'ملاحظة', max: 500, w: 1 }],
      r ? fr.find(f => f.id === r.id) : null, ctx, { del: true }),
    cols: [{ t: 'من', h: r => itDT(r.at) }, { t: 'إلى', h: r => itDT(r.end) }, { t: '', h: r => (r.k === 'f' ? `<span class="badge bad">${esc(tr('تجميد'))}</span> ` : '') + esc(r.t) }] });
}

/* ---------- the team and the settings ---------- */
async function itTeamTab(box, ctx) {
  const [mem, team, [st]] = await Promise.all([membersNamed(), db.get('it_team', { company_id: 'eq.' + S.cid }), db.get('it_settings', { company_id: 'eq.' + S.cid }).catch(() => [])]);
  const can = has('owner', 'admin'), em = ctx.em, nm = m => m.name;
  const mx = (st && st.matrix) || IT_DEF_MATRIX, rs = (st && st.res_hours) || { urgent: 4, high: 24, normal: 72, low: 120 }, rp = (st && st.resp_hours) || { urgent: 0.5, high: 2, normal: 8, low: 24 };
  const vd = (st && st.vuln_days) || { critical: 15, high: 30, medium: 90, low: 180, info: 365 }, sv = (k, d) => st && st[k] != null ? st[k] : d;
  const teamUsers = mem.filter(m => m.it && !m.gone), always = m => rolesOf(m).some(r => ['owner', 'admin', 'itadmin'].includes(r)) || (m.it && !team.some(t => t.user_id === m.user_id));
  box.innerHTML = `<div class="card"><h2>${esc(tr('فريق تقنية المعلومات'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('المالك ومدير النظام يرون كل شيء. أضف من يعمل في التقنية ليرى طلبات الدعم والأجهزة والصلاحيات.'))}</p>
      ${tbl([{ t: 'المستخدم', h: m => esc(nm(m)) + (m.role ? ` <span class="badge">${esc(tr(ROLES[m.role] || m.role))}</span>` : '') },
        { t: 'في فريق التقنية', h: m => always(m) ? `<span class="muted small">${esc(tr('دائما'))}</span>` : `<input type="checkbox" data-itt="${m.user_id}" ${team.some(t => t.user_id === m.user_id) ? 'checked' : ''} ${can ? '' : 'disabled'} aria-label="${esc(tr('في فريق التقنية'))}">` }], mem)}</div>
    <form id="itsf" class="card fg" style="margin-top:14px">
      <div class="wide"><h2>${esc(tr('ربط التقنية بالموارد البشرية'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('عند إضافة موظف جديد يُفتح طلب تجهيز بخطواته، وعند تسجيل انتهاء خدمة موظف يُفتح طلب إيقاف يذكر كل صلاحياته وأجهزته المسجلة.'))}</p></div>
      <label class="row" style="gap:8px"><input type="checkbox" name="on" ${st && st.auto_onboard ? 'checked' : ''}> ${esc(tr('طلب تجهيز تلقائي للموظف الجديد'))}</label>
      <label class="row" style="gap:8px"><input type="checkbox" name="off" ${st && st.auto_offboard ? 'checked' : ''}> ${esc(tr('طلب إيقاف تلقائي عند انتهاء الخدمة'))}</label>
      ${field('خطوات التجهيز (سطر لكل خطوة)', `<textarea name="ont" rows="4">${esc(st ? st.onboard_tasks.join('\n') : 'إنشاء البريد الإلكتروني\nإنشاء حسابات الأنظمة حسب الوظيفة\nتجهيز الجهاز وتسليمه\nتعريف الموظف بسياسة استخدام الأجهزة')}</textarea>`, 'wide')}
      ${field('خطوات الإيقاف (تُضاف إليها صلاحياته وأجهزته)', `<textarea name="offt" rows="3">${esc(st ? st.offboard_tasks.join('\n') : 'إيقاف البريد الإلكتروني وتحويله\nنسخ ملفات العمل المهمة\nإيقاف كل الحسابات')}</textarea>`, 'wide')}
      <label class="row wide" style="gap:8px"><input type="checkbox" name="sh" ${sv('sign_handover', true) ? 'checked' : ''}> ${esc(tr('اطلب توقيع الموظف عند تسليم الأجهزة'))}</label>
      <p class="muted small wide">${esc(tr('القيم الافتراضية هنا اقتراحات من وعد وليست أنظمة ملزمة: للتحقق واعتمادها حسب سياسة منشأتك'))}</p>
      <div class="wide"><h2>${esc(tr('الأولوية: الأثر × الإلحاح'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('يختار مقدم الطلب من المتأثر ومدى توقف العمل، وتحدد هذه المصفوفة الأولوية.'))}</p>
        <div class="tw"><table><thead><tr><th>${esc(tr('من المتأثر؟'))} \\ ${esc(tr('هل توقف العمل؟'))}</th>${['high', 'medium', 'low'].map(u => `<th>${esc(tr(IT_URG[u]))}</th>`).join('')}</tr></thead>
        <tbody>${['high', 'medium', 'low'].map(i => `<tr><th>${esc(tr(IT_IMP[i]))}</th>${['high', 'medium', 'low'].map(u => `<td><select name="mx_${i}_${u}" aria-label="${esc(tr(IT_IMP[i]) + ' · ' + tr(IT_URG[u]))}">${Object.entries(IT_PRI).map(([k, v]) => opt(k, tr(v), (mx[i] || {})[u] || IT_DEF_MATRIX[i][u])).join('')}</select></td>`).join('')}</tr>`).join('')}</tbody></table></div></div>
      <div class="wide"><h2>${esc(tr('المستهدفات بالساعات'))}</h2>
        <div class="tw"><table><thead><tr><th>${esc(tr('الأولوية'))}</th><th>${esc(tr('أول استجابة'))}</th><th>${esc(tr('الحل'))}</th></tr></thead><tbody>${['urgent', 'high', 'normal', 'low'].map(p => `<tr><th>${esc(tr(IT_PRI[p]))}</th>
          <td><input type="number" name="rp_${p}" min="0.25" max="2000" step="0.25" value="${esc(rp[p])}" aria-label="${esc(tr('أول استجابة') + ' ' + tr(IT_PRI[p]))}"></td><td><input type="number" name="rs_${p}" min="0.25" max="2000" step="0.25" value="${esc(rs[p])}" aria-label="${esc(tr('الحل') + ' ' + tr(IT_PRI[p]))}"></td></tr>`).join('')}</tbody></table></div></div>
      ${field('التصعيد عند مضي نسبة من الوقت (%)', inp('esc', sv('esc_pct', 75), 'type="number" min="50" max="95"'))}
      ${field('يُصعَّد إلى (إن لم يكن للمجموعة قائد)', `<select name="escu">${none(st && st.esc_user, tr('المالك'))}${teamUsers.map(m => opt(m.user_id, nm(m), st && st.esc_user)).join('')}</select>`)}
      ${field('أيام إعادة فتح الطلب بعد حله', inp('rod', sv('reopen_days', 7), 'type="number" min="1" max="60"'))}
      <label class="row" style="gap:8px"><input type="checkbox" name="ocu" ${sv('oncall_urgent', true) ? 'checked' : ''}> ${esc(tr('الطلب العاجل خارج الدوام يذهب للمناوب'))}</label>
      <div class="wide"><h3>${esc(tr('مستوى الخدمة بساعات العمل'))}</h3></div>
      <label class="row" style="gap:8px"><input type="checkbox" name="uh" ${st && st.use_hours ? 'checked' : ''}> ${esc(tr('احسب مواعيد الطلبات بساعات العمل لا بالساعات الفعلية'))}</label>
      ${field('بداية الدوام', `<input type="time" name="ds" value="${esc(st ? String(st.day_start).slice(0, 5) : '08:00')}">`)}${field('نهاية الدوام', `<input type="time" name="de" value="${esc(st ? String(st.day_end).slice(0, 5) : '17:00')}">`)}
      <div class="wide row" style="gap:10px;flex-wrap:wrap">${['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'].map((dn, i) => `<label class="small"><input type="checkbox" name="wd${i}" style="width:auto" ${(st ? st.work_days : [0, 1, 2, 3, 4]).includes(i) ? 'checked' : ''}> ${esc(tr(dn))}</label>`).join('')}</div>
      <p class="muted small wide">${esc(tr('تُستثنى العطل الرسمية المسجلة في المنشأة، ولا يُحتسب الوقت بانتظار رد المستخدم.'))}</p>
      <div class="wide"><h2>${esc(tr('التغييرات والأصول والأمن'))}</h2></div>
      ${field('عدد المعتمدين للتغيير العادي', inp('cabn', sv('cab_normal', 1), 'type="number" min="1" max="5"'))}${field('عدد المعتمدين للتغيير عالي الخطورة', inp('cabh', sv('cab_high', 1), 'type="number" min="1" max="5"'))}
      ${field('عمر استبدال الأجهزة (سنوات)', inp('ry', sv('replace_years', 4), 'type="number" min="1" max="15"'))}${field('أقصى مدة بلا تحديث أمني (أيام)', inp('pd', sv('patch_days', 30), 'type="number" min="1" max="365"'))}
      <div class="wide"><label>${esc(tr('مهلة معالجة الثغرات بالأيام حسب الخطورة'))}</label><div class="row" style="gap:8px;flex-wrap:wrap">${Object.entries(IT_VSEV).map(([k, v]) => `<label class="small">${esc(tr(v))} <input type="number" name="vd_${k}" min="1" max="3650" value="${esc(vd[k])}" style="width:90px"></label>`).join('')}</div></div>
      ${field('مهلة إبلاغ الجهة المختصة عن حادث يمس بيانات شخصية (ساعات)', inp('bh', sv('breach_hours', ''), 'type="number" min="1" max="720"'))}
      <p class="muted small wide">${esc(tr('اكتب المهلة من المصدر الرسمي (اللائحة التنفيذية لنظام حماية البيانات الشخصية وتعليمات الهيئة الوطنية للأمن السيبراني) بعد التحقق منها؛ وعد لا يضع رقما من عنده.'))}</p>
      <div class="wide"><button type="submit" class="btn pri" id="itss">${esc(tr('حفظ'))}</button></div></form>`;
  $('#itsf', box).onsubmit = async ev => { ev.preventDefault(); const f = formData($('#itsf', box)), lines = v => (v || '').split('\n').map(x => x.trim()).filter(Boolean);
    const wd = [0, 1, 2, 3, 4, 5, 6].filter(i => f['wd' + i]); if (!wd.length) { toast(tr('اختر يوم عمل واحدا على الأقل')); return; }
    const matrix = {}, res = {}, resp = {}, vdays = {};
    ['high', 'medium', 'low'].forEach(i => { matrix[i] = {}; ['high', 'medium', 'low'].forEach(u => matrix[i][u] = f[`mx_${i}_${u}`]); });
    ['urgent', 'high', 'normal', 'low'].forEach(p => { res[p] = +f['rs_' + p] || rs[p]; resp[p] = +f['rp_' + p] || rp[p]; });
    Object.keys(IT_VSEV).forEach(k => vdays[k] = +f['vd_' + k] || vd[k]);
    const row = { company_id: S.cid, auto_onboard: !!f.on, auto_offboard: !!f.off, onboard_tasks: lines(f.ont), offboard_tasks: lines(f.offt), use_hours: !!f.uh, day_start: f.ds || '08:00', day_end: f.de || '17:00', work_days: wd,
      matrix, res_hours: res, resp_hours: resp, esc_pct: +f.esc || 75, esc_user: blank(f.escu), reopen_days: +f.rod || 7, oncall_urgent: !!f.ocu, sign_handover: !!f.sh, cab_normal: +f.cabn || 1, cab_high: +f.cabh || 1,
      replace_years: +f.ry || 4, patch_days: +f.pd || 30, vuln_days: vdays, breach_hours: f.bh ? +f.bh : null, updated_at: new Date().toISOString() };
    try { if (st) await db.upd('it_settings', { company_id: 'eq.' + S.cid }, row); else await db.ins('it_settings', row); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } };
  $$('[data-itt]', box).forEach(c => c.onchange = async () => { try { await db.rpc('it_team_set', { p_company: S.cid, p_user: c.dataset.itt, p_on: c.checked }); toast(tr('تم الحفظ')); } catch (e) { c.checked = !c.checked; toast(e.message); } });
}

/* ---------- the new tabs of the IT page ---------- */
const IT_MORE = {
  // major incidents: one notice to everyone, linked tickets, updates, the review after
  async majors(box, ctx) {
    const [ms, cis, tk] = await Promise.all([db.get('it_majors', { company_id: 'eq.' + S.cid, order: 'started_at.desc', limit: 200 }), db.get('it_cis', { company_id: 'eq.' + S.cid, status: 'eq.active', order: 'name', select: 'id,name' }).catch(() => []),
      db.get('it_tickets', { company_id: 'eq.' + S.cid, major_id: 'not.is.null', select: 'id,no,subject,major_id,status' }).catch(() => [])]);
    const view = m => { if (!m) return dlg(tr('إعلان حادث كبير'), `<div class="fg">${field('العطل', inp('t', '', 'required maxlength="200"'), 'wide')}${field('الخدمة المتأثرة', `<select name="ci"><option value="">—</option>${cis.map(c => opt(c.id, uN(c.name))).join('')}</select>`)}
          ${field('الدرجة', itSel('sev', IT_MSEV, 'sev2'))}${field('الرسالة لكل الموظفين', `<textarea name="n" rows="3" maxlength="1000" required placeholder="${esc(tr('البريد متوقف ونعمل على إعادته، لا داعي لرفع طلبات جديدة'))}"></textarea>`, 'wide')}</div>`,
        async f => { await db.rpc('it_major_declare', { p_company: S.cid, p_title: f.t, p_ci: blank(f.ci), p_severity: f.sev, p_notice: f.n, p_tickets: [] }); toast(tr('أُعلن الحادث وظهر لكل الموظفين')); });
      db.get('it_major_updates', { major_id: 'eq.' + m.id, order: 'at.desc' }).then(up => { const lk = tk.filter(t => t.major_id === m.id), live = !['closed'].includes(m.status);
        const d = dlg(m.no + ' · ' + uT(m.title), `<p class="small" style="margin-top:0"><span class="badge">${esc(tr(IT_MJS[m.status]))}</span> ${esc(tr(IT_MSEV[m.severity]))} · ${esc(m.lead_name || '')} · ${itDT(m.started_at)}${m.resolved_at ? ' → ' + itDT(m.resolved_at) : ''}</p>
          <h3>${esc(tr('التحديثات'))}</h3>${up.map(u => `<div class="small" style="border-bottom:1px solid var(--line);padding:4px 0"><b>${esc(tr(IT_MJS[u.status] || u.status))}</b> · ${itDT(u.at)} · ${esc(uT(u.by_name) || '')}<div>${esc(uT(u.body))}</div></div>`).join('')}
          <h3>${esc(tr('الطلبات المرتبطة'))} <span class="badge num">${lk.length}</span></h3><div class="small">${lk.map(t => `<span class="num">${esc(t.no)}</span> ${esc(uT(t.subject))}`).join(' · ') || '—'}</div>
          <div class="fg" style="margin-top:10px">${live ? field('الحالة الجديدة', itSel('st', IT_MJS, m.status)) + field('تحديث للموظفين', `<textarea name="b" rows="2" maxlength="1000"></textarea>`, 'wide') : ''}
            <div class="wide"><h3>${esc(tr('مراجعة ما بعد الحادث'))}</h3></div>${field('السبب الجذري', `<textarea name="rc" rows="2" maxlength="4000">${esc(m.root_cause || '')}</textarea>`, 'wide')}
            ${field('ماذا حدث وماذا تعلمنا', `<textarea name="pm" rows="3" maxlength="8000">${esc(m.postmortem || '')}</textarea>`, 'wide')}${field('الإجراءات لمنع تكراره', `<textarea name="ac" rows="2" maxlength="4000">${esc(m.actions || '')}</textarea>`, 'wide')}${itFilesBox()}</div>`,
          async f => { await db.rpc('it_major_review', { p_id: m.id, p_root: f.rc, p_review: f.pm, p_actions: f.ac });
            if (live && (f.st !== m.status || (f.b || '').trim())) await db.rpc('it_major_update', { p_id: m.id, p_status: f.st, p_body: (f.b || '').trim() || tr(IT_MJS[f.st]) }); }, { wide: true });
        fileBox($('#itfx', d), 'it_files', 'ref_id', m.id).catch(() => {}); }); };
    itCard(box, { title: 'الحوادث الكبرى', rows: ms, add: '+ إعلان حادث كبير', onRow: view, empty: 'لا توجد حوادث كبرى',
      note: 'عطل يمس كثيرين: يُعلن مرة فيظهر لكل موظف في «طلب دعم تقني» مع آخر تحديث، ويضغط المتأثر «أنا متأثر أيضا» بدل رفع طلب. عند حله تُغلق كل الطلبات المرتبطة بنفس الإجابة، ولا يُغلق قبل كتابة السبب الجذري والمراجعة.',
      cols: [{ t: 'الرقم', h: m => `<span class="num">${esc(m.no)}</span>` }, { t: 'العطل', h: m => esc(uT(m.title)) + `<div class="small muted">${esc(m.notice || '')}</div>` },
        { t: 'الدرجة', h: m => `<span class="badge ${m.severity === 'sev1' ? 'bad' : 'wait'}">${esc(tr(IT_MSEV[m.severity]))}</span>` }, { t: 'الحالة', h: m => `<span class="badge ${['resolved', 'closed'].includes(m.status) ? 'ok' : 'bad'}">${esc(tr(IT_MJS[m.status]))}</span>` },
        { t: 'الطلبات', r: 1, h: m => tk.filter(t => t.major_id === m.id).length }, { t: 'البداية', h: m => itDT(m.started_at) }] });
  },
  // knowledge base
  async kb(box, ctx) {
    const [ks, pr] = await Promise.all([db.get('it_kb', { company_id: 'eq.' + S.cid, order: 'updated_at.desc' }), db.get('it_problems', { company_id: 'eq.' + S.cid, select: 'id,no,title' }).catch(() => [])]);
    const KS = { draft: 'مسودة', published: 'منشورة', retired: 'مؤرشفة' };
    itCard(box, { title: 'قاعدة المعرفة', rows: ks, add: '+ مقالة', empty: 'لا توجد مقالات',
      note: 'يبحث فيها الموظف من «طلب دعم تقني» قبل رفع الطلب، وتظهر له المقالات أثناء كتابة موضوع طلبه. حوّل حل طلب أو خطأً معروفا إلى مقالة من نافذته.',
      onRow: k => itEdit('it_kb', 'مقالة', [{ k: 'title', l: 'العنوان', req: 1, w: 1 }, { k: 'body', l: 'المحتوى', t: 'area', rows: 8, max: 20000, req: 1, w: 1 }, { k: 'category', l: 'الفئة', t: 'sel', blank: 1, o: Object.entries(IT_CAT) },
          { k: 'audience', l: 'لمن', t: 'sel', o: { all: 'كل الموظفين', team: 'فريق التقنية فقط' }, d: 'all' }, { k: 'status', l: 'الحالة', t: 'sel', o: KS, d: 'draft' }, { k: 'review_on', l: 'تُراجع في', t: 'date' },
          { k: 'problem_id', l: 'المشكلة', t: 'sel', blank: 1, o: pr.map(p => [p.id, p.no + ' · ' + p.title]) }, { k: 'tags', l: 'كلمات للبحث (افصل بفاصلة)', w: 1, max: 300 }],
        k ? Object.assign({}, k, { tags: (k.tags || []).join('، ') }) : null, ctx, { name: k => k.no + ' · ' + k.title, files: true, del: true, extra: () => itFilesBox(), fix: f => ({ tags: (f.tags || '').split(/[،,]/).map(x => x.trim()).filter(Boolean).slice(0, 20) }) }),
      cols: [{ t: 'الرقم', h: k => `<span class="num">${esc(k.no)}</span>` }, { t: 'المقالة', h: k => esc(uT(k.title)) + `<div class="small muted">${esc(tr(IT_CAT[k.category] || '') || '')}</div>` },
        { t: 'الحالة', h: k => `<span class="badge ${k.status === 'published' ? 'ok' : ''}">${esc(tr(KS[k.status]))}</span>${k.audience === 'team' ? ` <span class="badge">${esc(tr('للفريق'))}</span>` : ''}` },
        { t: 'مشاهدات', r: 1, h: k => k.views }, { t: 'حلّت المشكلة', r: 1, h: k => k.solved }, { t: 'مفيدة / غير مفيدة', r: 1, h: k => `${k.helpful} / ${k.unhelpful}` }] });
  },
  // support groups, their members and the on-call rota
  async groups(box, ctx) {
    const [gs, gm, oc, mem, team] = await Promise.all([db.get('it_groups', { company_id: 'eq.' + S.cid, order: 'name' }), db.get('it_group_members', { company_id: 'eq.' + S.cid }), db.get('it_oncall', { company_id: 'eq.' + S.cid, ends_at: 'gte.' + new Date(Date.now() - 7 * 864e5).toISOString(), order: 'starts_at' }),
      membersNamed(), db.get('it_team', { company_id: 'eq.' + S.cid })]);
    const tu = mem.filter(m => m.it && !m.gone), nm = u => (mem.find(x => x.user_id === u) || { name: '—' }).name;
    const uSel = (n, v, req) => `<select name="${n}" ${req ? 'required' : ''}>${none(v)}${tu.map(m => opt(m.user_id, nm(m.user_id), v)).join('')}</select>`;
    itCard(box, { title: 'مجموعات الدعم', rows: gs, add: '+ مجموعة', empty: 'لا توجد مجموعات',
      note: 'يذهب الطلب للمجموعة التي تغطي نوعه، ثم لأحد أعضائها بالتناوب أو للأقل انشغالا. قائد المجموعة يصله التصعيد.',
      onRow: g => { const mine = g ? gm.filter(x => x.group_id === g.id).map(x => x.user_id) : [];
        dlg(g ? uN(g.name) : tr('مجموعة جديدة'), `<div class="fg">${field('الاسم', inp('name', g ? g.name : '', 'required maxlength="80"'))}${field('طريقة التوزيع', itSel('m', IT_GM, g ? g.method : 'round_robin'))}${field('القائد', uSel('lead', g && g.lead_user))}
            <div class="wide"><label>${esc(tr('الأنواع التي تغطيها'))}</label><div class="row" style="gap:10px;flex-wrap:wrap">${Object.entries(IT_CAT).map(([k, v]) => `<label class="small"><input type="checkbox" name="c_${k}" style="width:auto" ${g && (g.categories || []).includes(k) ? 'checked' : ''}> ${esc(tr(v))}</label>`).join('')}</div></div>
            ${field('الأعضاء', `<select name="mem" multiple size="6" style="height:auto">${tu.map(m => `<option value="${m.user_id}" ${mine.includes(m.user_id) ? 'selected' : ''}>${esc(nm(m.user_id))}</option>`).join('')}</select>`, 'wide')}
            ${g ? field('الحالة', `<select name="act">${opt('true', tr('نشط'), String(g.active))}${opt('false', tr('موقوف'), String(g.active))}</select>`) : ''}</div>`,
          async (f, d) => { const row = { name: f.name.trim(), method: f.m, lead_user: blank(f.lead), categories: Object.keys(IT_CAT).filter(k => f['c_' + k]), active: g ? f.act === 'true' : true };
            let id = g && g.id; if (g) await db.upd('it_groups', { id: 'eq.' + g.id }, row); else { const [n] = await db.ins('it_groups', Object.assign(row, { company_id: S.cid })); id = n.id; }
            const want = [...$('select[name=mem]', d).selectedOptions].map(o => o.value);
            for (const u of want.filter(x => !mine.includes(x))) await db.ins('it_group_members', { group_id: id, user_id: u, company_id: S.cid });
            for (const u of mine.filter(x => !want.includes(x) && tu.some(m => m.user_id === x))) await db.del('it_group_members', { group_id: 'eq.' + id, user_id: 'eq.' + u }); }, { wide: true }); },
      cols: [{ t: 'المجموعة', h: g => `<b>${esc(uN(g.name))}</b>${g.active ? '' : ` <span class="badge">${esc(tr('موقوف'))}</span>`}<div class="small muted">${(g.categories || []).map(c => esc(tr(IT_CAT[c]))).join('، ')}</div>` },
        { t: 'التوزيع', h: g => esc(tr(IT_GM[g.method])) }, { t: 'القائد', h: g => g.lead_user ? esc(nm(g.lead_user)) : '—' }, { t: 'الأعضاء', h: g => gm.filter(x => x.group_id === g.id).map(x => esc(nm(x.user_id))).join('، ') || '—' }] });
    itCard(box, { title: 'جدول المناوبة', rows: oc, add: '+ مناوبة', empty: 'لا توجد مناوبات',
      note: 'الطلب العاجل خارج الدوام يُسند للمناوب ويظهر له استدعاء في «طلب دعم تقني» وفي التنبيهات. إشعار الجوال الفوري ينتظر ربط واتساب الرسمي.',
      onRow: o => dlg(o ? tr('مناوبة') : tr('مناوبة جديدة'), `<div class="fg">${field('المناوب', uSel('u', o && o.user_id, true))}${field('المجموعة', `<select name="g">${none(o && o.group_id, tr('كل الطلبات'))}${gs.map(g => opt(g.id, uN(g.name), o && o.group_id)).join('')}</select>`)}
          ${field('من', `<input type="datetime-local" name="s" required value="${esc(o ? itLocal(o.starts_at) : '')}">`)}${field('إلى', `<input type="datetime-local" name="e" required value="${esc(o ? itLocal(o.ends_at) : '')}">`)}${field('ملاحظة', inp('n', o ? o.note || '' : '', 'maxlength="300"'), 'wide')}</div>`,
        async f => { const row = { user_id: f.u, group_id: blank(f.g), starts_at: new Date(f.s).toISOString(), ends_at: new Date(f.e).toISOString(), note: blank(f.n) };
          if (o) await db.upd('it_oncall', { id: 'eq.' + o.id }, row); else await db.ins('it_oncall', Object.assign(row, { company_id: S.cid })); }),
      cols: [{ t: 'المناوب', h: o => esc(nm(o.user_id)) + (new Date(o.starts_at) <= new Date() && new Date(o.ends_at) > new Date() ? ` <span class="badge ok">${esc(tr('الآن'))}</span>` : '') },
        { t: 'المجموعة', h: o => o.group_id ? esc(uN((gs.find(g => g.id === o.group_id) || {}).name) || '') : esc(tr('كل الطلبات')) }, { t: 'من', h: o => itDT(o.starts_at) }, { t: 'إلى', h: o => itDT(o.ends_at) }] });
  },
  // the IT mailbox: the same read-only job as customer service turns e-mails into tickets
  async mail(box) {
    const [mb] = await db.get('it_mailboxes', { company_id: 'eq.' + S.cid }).catch(() => []);
    const ST = { ok: 'يعمل', auth: 'كلمة مرور التطبيق غير صحيحة', connect: 'تعذّر الاتصال بالخادم', error: 'خطأ' };
    box.innerHTML = `<form id="itmf" class="card fg"><div class="wide"><h2>${esc(tr('استقبال الطلبات من البريد'))}</h2>
        <p class="muted small" style="margin-top:0">${esc(tr('تُقرأ رسائل صندوق بريد التقنية (مثل it@شركتك) كل عشر دقائق بنفس طريقة بريد خدمة العملاء: للقراءة فقط، لا يُحذف ولا يُنقل شيء. الرسالة من بريد موظف تفتح طلبا باسمه، والرد الذي يذكر رقم الطلب يضاف ملاحظة عليه.'))}</p>
        ${mb ? `<p class="small">${esc(tr('الحالة'))}: <b>${esc(mb.enabled ? tr(ST[mb.last_status] || 'بانتظار أول قراءة') : tr('موقوف'))}</b>${mb.last_check_at ? ' · ' + itDT(mb.last_check_at) : ''} · ${esc(tr('طلبات من البريد'))} <span class="num">${mb.total}</span></p>` : ''}</div>
      ${field('عنوان البريد', inp('em', mb ? mb.email : '', 'required dir="ltr" type="email" maxlength="200"'))}${field('خادم IMAP', inp('host', mb ? mb.host : '', 'required dir="ltr" placeholder="imap.gmail.com" maxlength="120"'))}
      ${field('اسم المستخدم (إن اختلف)', inp('user', mb && mb.username !== mb.email ? mb.username : '', 'dir="ltr" maxlength="200"'))}${field('كلمة مرور التطبيق', `<input name="pw" type="password" autocomplete="new-password" dir="ltr" placeholder="${esc(mb ? tr('اتركها فارغة لإبقائها') : '')}">`)}
      <label class="row wide" style="gap:8px"><input type="checkbox" name="only" style="width:auto" ${!mb || mb.only_staff ? 'checked' : ''}> ${esc(tr('اقبل الرسائل من بريد موظفي المنشأة فقط'))}</label>
      <div class="wide row" style="gap:6px"><button type="submit" class="btn pri">${esc(tr('حفظ'))}</button>${mb && mb.enabled ? `<button type="button" class="btn danger" id="itmo">${esc(tr('إيقاف'))}</button>` : ''}</div></form>`;
    $('#itmf', box).onsubmit = async ev => { ev.preventDefault(); const f = formData($('#itmf', box));
      try { await db.rpc('it_mailbox_set', { p_company: S.cid, p_email: f.em, p_host: f.host, p_username: f.user || '', p_password: f.pw || '', p_only_staff: !!f.only }); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } };
    if ($('#itmo', box)) $('#itmo', box).onclick = async () => { await db.rpc('it_mailbox_off', { p_company: S.cid }); route(); };
  },
  // the dashboard: volume, service level, rating, technicians, changes, assets, cost; exported to CSV
  async dash(box) {
    const qp = new URLSearchParams(location.hash.split('?')[1] || ''), days = +(qp.get('d') || 90), to = today(), from = addDays(to, -days);
    const x = await db.rpc('it_dashboard', { p_company: S.cid, p_from: from, p_to: to });
    const k = (t, v, b) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${b ? 'bad' : ''}">${v == null ? '—' : v}</div></div>`;
    const bars = (obj, lab) => { const e = Object.entries(obj || {}).sort((a, b) => b[1] - a[1]), mx = Math.max(1, ...e.map(z => z[1]));
      return e.length ? e.map(([a, n]) => `<div class="row small" style="gap:8px;align-items:center;margin:3px 0"><span style="min-width:120px">${esc(lab(a))}</span><span style="flex:1;background:var(--line);border-radius:4px"><span style="display:block;height:10px;width:${Math.round(100 * n / mx)}%;background:#217FE1;border-radius:4px"></span></span><b class="num">${n}</b></div>`).join('') : `<p class="muted small">—</p>`; };
    const wk = x.weekly || [], wm = Math.max(1, ...wk.map(w => w.n));
    box.innerHTML = `<div class="row" style="gap:6px;margin-bottom:10px;flex-wrap:wrap">${[30, 90, 180, 365].map(d => `<a class="btn sm ${d === days ? 'pri' : ''}" href="#/it?t=dash&d=${d}">${d} ${esc(tr('يوم'))}</a>`).join('')}<button class="btn sm" id="itdx">${esc(tr('تصدير CSV'))}</button></div>
      <div class="grid" style="margin-bottom:14px">${k('الطلبات', x.tickets)}${k('تم حلها', x.resolved)}${k('متوسط أول استجابة (ساعة)', x.avg_first_response_h)}${k('متوسط وقت الحل (ساعة)', x.avg_resolve_h)}
        ${k('أول استجابة في الموعد', x.response_met == null ? null : x.response_met + '%')}${k('الحل في الموعد', x.resolve_met == null ? null : x.resolve_met + '%')}${k('الحل من أول تواصل', x.fcr == null ? null : x.fcr + '%')}${k('نسبة إعادة الفتح', x.reopen_rate == null ? null : x.reopen_rate + '%')}
        ${k('رضا الموظفين (من 5)', x.csat == null ? null : x.csat + ' (' + x.csat_n + ')')}${k('طلبات تجنبتها قاعدة المعرفة', x.kb_solved)}${k('حوادث كبرى', x.majors)}${k('نجاح التغييرات', x.changes.success == null ? null : x.changes.success + '%')}
        ${k('تكلفة التقنية السنوية', money(x.cost_year))}${k('لكل موظف', x.employees ? money(x.cost_year / x.employees) : null)}${k('أجهزة بلغت عمر الاستبدال', x.assets_age.replace_due, x.assets_age.replace_due)}${k('حوادث أمنية مفتوحة', x.sec_open, x.sec_open)}</div>
      <div class="card" style="margin-bottom:14px"><h2>${esc(tr('الطلبات أسبوعيا'))}</h2><div class="row" style="align-items:flex-end;gap:3px;height:120px" role="img" aria-label="${esc(tr('الطلبات أسبوعيا'))}">${wk.map(w => `<span title="${esc(w.week)}: ${w.n}" style="flex:1;background:#217FE1;border-radius:3px 3px 0 0;height:${Math.max(4, Math.round(110 * w.n / wm))}px"></span>`).join('') || '—'}</div></div>
      <div class="g2p"><div class="card"><h2>${esc(tr('حسب النوع'))}</h2>${bars(x.by_category, a => tr(IT_CAT[a] || a))}</div><div class="card"><h2>${esc(tr('حسب المصدر'))}</h2>${bars(x.by_source, a => tr(IT_SRC[a] || a))}</div></div>
      <div class="g2p" style="margin-top:14px"><div class="card"><h2>${esc(tr('الأجهزة الأكثر أعطالا'))}</h2>${tbl([{ t: 'الجهاز', h: r => `<span class="num">${esc(r.tag)}</span> ${esc(tr(IT_KIND[r.kind] || ''))}` }, { t: 'الطلبات', r: 1, h: r => r.n }], x.top_assets, { empty: 'لا توجد', search: false })}</div>
        <div class="card"><h2>${esc(tr('الخدمات الأكثر أعطالا'))}</h2>${tbl([{ t: 'الخدمة', h: r => esc(uN(r.name)) }, { t: 'الطلبات', r: 1, h: r => r.n }], x.top_services, { empty: 'لا توجد', search: false })}</div></div>
      <div class="card" style="margin-top:14px"><h2>${esc(tr('الفنيون'))}</h2>${tbl([{ t: 'الفني', h: r => esc(uN(r.name) || '—') }, { t: 'مفتوحة الآن', r: 1, h: r => r.open }, { t: 'حلّها', r: 1, h: r => r.resolved }, { t: 'متوسط وقت الحل (ساعة)', r: 1, h: r => r.avg_h == null ? '—' : r.avg_h }, { t: 'الرضا', r: 1, h: r => r.csat == null ? '—' : r.csat }], x.technicians, { empty: 'لا توجد', cards: true })}</div>
      <div class="g2p" style="margin-top:14px"><div class="card"><h2>${esc(tr('أعمار الأجهزة'))}</h2>${bars({ [tr('أقل من سنة')]: x.assets_age.lt1, [tr('سنة إلى سنتين')]: x.assets_age.y1_2, [tr('سنتان إلى ثلاث')]: x.assets_age.y2_3, [tr('أكثر من ثلاث سنوات')]: x.assets_age.y3_plus, [tr('غير معروف')]: x.assets_age.unknown }, a => a)}</div>
        <div class="card"><h2>${esc(tr('الثغرات المفتوحة'))}</h2>${bars(x.vulns, a => tr(IT_VSEV[a] || a))}</div></div>`;
    $('#itdx', box).onclick = () => { const L = [['المؤشر', 'القيمة'], ['الفترة', from + ' — ' + to], ['الطلبات', x.tickets], ['تم حلها', x.resolved], ['متوسط أول استجابة (ساعة)', x.avg_first_response_h], ['متوسط وقت الحل (ساعة)', x.avg_resolve_h],
        ['أول استجابة في الموعد %', x.response_met], ['الحل في الموعد %', x.resolve_met], ['الحل من أول تواصل %', x.fcr], ['نسبة إعادة الفتح %', x.reopen_rate], ['رضا الموظفين', x.csat], ['طلبات تجنبتها قاعدة المعرفة', x.kb_solved],
        ['نجاح التغييرات %', x.changes.success], ['تكلفة التقنية السنوية', x.cost_year], ['الموظفون', x.employees]].concat(x.technicians.map(t => ['الفني: ' + (t.name || ''), t.resolved + ' / ' + (t.avg_h == null ? '' : t.avg_h) + ' / ' + (t.csat == null ? '' : t.csat)]));
      const csv = '﻿' + L.map(r => r.map(v => '"' + String(csvSafe(v == null ? '' : typeof v === 'string' ? tr(v) : v)).replace(/"/g, '""') + '"').join(',')).join('\r\n');
      const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([csv], { type: 'text/csv' })); a.download = 'it-dashboard-' + to + '.csv'; a.click(); setTimeout(() => URL.revokeObjectURL(a.href), 2000); };
  },
  // periodic device count: scan barcodes (scanner or the phone's camera), then the devices not found
  async audits(box, ctx) {
    const qp = new URLSearchParams(location.hash.split('?')[1] || ''), cur = qp.get('a'), aus = await db.get('it_audits', { company_id: 'eq.' + S.cid, order: 'started_at.desc', limit: 50 });
    if (cur) { const au = aus.find(x => x.id === cur); if (!au) return;
      const [lines, miss] = await Promise.all([db.get('it_audit_lines', { audit_id: 'eq.' + cur, order: 'seen_at.desc' }), db.rpc('it_audit_missing', { p_audit: cur })]);
      box.innerHTML = `<div class="card"><a href="#/it?t=audits" class="small back">${esc(tr('جرد الأجهزة'))}</a><h2>${esc(uT(au.title))} ${au.location ? `· ${esc(uT(au.location))}` : ''} <span class="badge">${esc(tr(au.status === 'open' ? 'مفتوح' : 'مغلق'))}</span></h2>
        ${au.status === 'open' ? `<div class="row" style="gap:8px;flex-wrap:wrap"><input id="itsc" dir="ltr" autocomplete="off" style="max-width:320px" placeholder="${esc(tr('امسح الباركود أو اكتب رقم الجهاز ثم اضغط إدخال'))}">
          ${'BarcodeDetector' in window ? `<button type="button" class="btn" id="itcam">${esc(tr('المسح بكاميرا الجوال'))}</button>` : ''}<button class="btn danger" id="itac">${esc(tr('إغلاق الجرد'))}</button></div><div class="small" id="itsm" role="status" style="margin-top:6px"></div>` : ''}
        <p class="small">${esc(tr('عُثر عليها'))}: <b class="num">${lines.length}</b> · ${esc(tr('لم يُعثر عليها بعد'))}: <b class="num ${miss.length ? 'bad' : ''}">${miss.length}</b></p></div>
        <div class="card" style="margin-top:14px"><h2>${esc(tr('لم يُعثر عليها'))}</h2>${tbl([{ t: 'الجهاز', h: a => `<b class="num">${esc(a.tag)}</b> ${esc(tr(IT_KIND[a.kind] || ''))}` }, { t: 'الموقع', h: a => esc(uT(a.location) || '—') }, { t: 'الموظف', h: a => esc(uT(a.employee) || '—') },
          { t: '', h: a => au.status === 'closed' ? `<button class="btn sm danger" data-lost="${a.id}">${esc(tr('مفقود'))}</button>` : '' }], miss, { empty: 'لا يوجد', cards: true })}</div>`;
      const scan = async v => { v = String(v || '').trim(); if (!v) return; const r = await db.rpc('it_audit_scan', { p_audit: cur, p_code: v }).catch(e => ({ err: e.message }));
        $('#itsm', box).innerHTML = r.err ? `<span class="bad">${esc(r.err)}</span>` : !r.found ? `<span class="bad">${esc(tr('غير مسجل'))}: ${esc(v)}</span>` : `<span class="ok">${esc(r.tag)} · ${esc(tr(IT_KIND[r.kind] || ''))}${r.employee ? ' · ' + esc(uT(r.employee)) : ''}${r.again ? ' · ' + esc(tr('مُسح من قبل')) : ''}</span>`;
        if (navigator.vibrate && r.found) navigator.vibrate(60); };
      if ($('#itsc', box)) $('#itsc', box).onkeydown = e => { if (e.key !== 'Enter') return; e.preventDefault(); scan(e.target.value); e.target.value = ''; };
      if ($('#itac', box)) $('#itac', box).onclick = async () => { await db.rpc('it_audit_close', { p_audit: cur }); route(); };
      $$('[data-lost]', box).forEach(b => b.onclick = () => dlg(tr('مفقود'), `<div class="fg">${field('ملاحظة', inp('note', tr('لم يُعثر عليه في الجرد') + ' ' + au.title, 'required maxlength="500"'), 'wide')}</div>`, async f => { await db.rpc('it_asset_event', { p_asset: b.dataset.lost, p_kind: 'lost', p_note: f.note }); }));
      if ($('#itcam', box)) $('#itcam', box).onclick = async () => { let stream; try { stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment' } }); } catch (e) { return toast(tr('لم يُسمح باستخدام الكاميرا')); }
        const d = modal(tr('المسح بالكاميرا'), `<video id="itcv" playsinline muted style="width:100%;max-height:60vh;background:#000;border-radius:8px"></video><p class="small" id="itcm">${esc(tr('وجّه الكاميرا إلى الباركود'))}</p>`);
        const v = $('#itcv', d); v.srcObject = stream; await v.play().catch(() => {}); const det = new BarcodeDetector(); let last = '', lastAt = 0, live = true;
        d.addEventListener('close', () => { live = false; stream.getTracks().forEach(t => t.stop()); route(); }, { once: true });
        const loop = async () => { if (!live) return; try { const r = await det.detect(v); const c = r[0] && r[0].rawValue; if (c && (c !== last || Date.now() - lastAt > 1500)) { last = c; lastAt = Date.now(); await scan(c); $('#itcm', d).textContent = $('#itsm', box).textContent; } } catch (e) {} setTimeout(loop, 250); }; loop(); };
      return; }
    itCard(box, { title: 'جرد الأجهزة', rows: aus, add: '+ جرد جديد', empty: 'لا توجد عمليات جرد',
      note: 'افتح جردا (للمنشأة كلها أو لموقع)، وامسح ملصق كل جهاز بقارئ الباركود أو بكاميرا الجوال، ثم أغلقه لترى الأجهزة التي لم يُعثر عليها. اطبع الملصقات من تبويب الأجهزة.',
      onRow: a => { if (a) { location.hash = '#/it?t=audits&a=' + a.id; return; } dlg(tr('جرد جديد'), `<div class="fg">${field('العنوان', inp('t', tr('جرد') + ' ' + today(), 'required maxlength="120"'))}${field('الموقع (اختياري)', inp('l', '', 'maxlength="120"'))}</div>`,
        async f => { const [n] = await db.ins('it_audits', { company_id: S.cid, title: f.t.trim(), location: blank(f.l), by_name: (S.myEmp && S.myEmp.full_name) || null }); setTimeout(() => { location.hash = '#/it?t=audits&a=' + n.id; }, 50); }); },
      cols: [{ t: 'الجرد', h: a => esc(uT(a.title)) + (a.location ? `<div class="small muted">${esc(uT(a.location))}</div>` : '') }, { t: 'الحالة', h: a => `<span class="badge ${a.status === 'open' ? 'wait' : 'ok'}">${esc(tr(a.status === 'open' ? 'مفتوح' : 'مغلق'))}</span>` }, { t: 'البداية', h: a => itDT(a.started_at) }] });
  },
  // CMDB: items, their dependencies and the impact map
  async cmdb(box, ctx) {
    const [cis, rels, as] = await Promise.all([db.get('it_cis', { company_id: 'eq.' + S.cid, order: 'name' }), db.get('it_ci_rels', { company_id: 'eq.' + S.cid }), db.get('it_assets', { company_id: 'eq.' + S.cid, select: 'id,tag', order: 'tag' })]);
    const cm = {}; cis.forEach(c => cm[c.id] = c);
    const spec = [{ k: 'name', l: 'الاسم', req: 1, max: 120 }, { k: 'kind', l: 'النوع', t: 'sel', o: IT_CIK, d: 'application' }, { k: 'criticality', l: 'الأهمية', t: 'sel', o: IT_CRIT, d: 'medium' },
      { k: 'environment', l: 'البيئة', t: 'sel', o: IT_ENV, d: 'prod' }, { k: 'owner_emp', l: 'المسؤول', t: 'emp' }, { k: 'asset_id', l: 'الجهاز', t: 'sel', blank: 1, o: as.map(a => [a.id, a.tag]) },
      { k: 'location', l: 'الموقع', max: 120 }, { k: 'svc_status', l: 'الحالة التشغيلية', t: 'sel', o: IT_SVC, d: 'operational' }, { k: 'status', l: 'الحالة', t: 'sel', o: { active: 'نشط', retired: 'مستبعد' }, d: 'active' },
      { k: 'show_on_status', l: 'يظهر للموظفين في صفحة حالة الأنظمة', t: 'bool' }, { k: 'description', l: 'الوصف', t: 'area', max: 1000, w: 1 }];
    const view = c => { const d = itEdit('it_cis', 'عنصر تهيئة', spec, c, ctx, { del: true, extra: r => r ? `<div class="wide" id="cimp"></div><div class="wide"><h3>${esc(tr('يعتمد على'))}</h3>${rels.filter(x => x.from_ci === r.id).map(x => `<div class="small">${esc(tr(IT_REL[x.kind]))} <b>${esc(uN((cm[x.to_ci] || {}).name) || '')}</b> <button type="button" class="btn sm" data-rdel="${x.id}">${esc(tr('حذف'))}</button></div>`).join('') || '—'}
          <div class="row" style="gap:6px;margin-top:6px;flex-wrap:wrap"><select id="rk">${Object.entries(IT_REL).map(([k, v]) => opt(k, tr(v))).join('')}</select><select id="rt">${cis.filter(x => x.id !== r.id).map(x => opt(x.id, uN(x.name))).join('')}</select><button type="button" class="btn sm" id="radd">${esc(tr('إضافة'))}</button></div></div>` : '' });
      if (!c) return; db.rpc('it_ci_impact', { p_ci: c.id }).then(x => { const b = $('#cimp', d); if (b) b.innerHTML = `<div class="note"><b>${esc(tr('إذا توقف هذا العنصر يتأثر'))}:</b> ${x.length ? x.map(i => esc(uN(i.name)) + ` <span class="badge ${['critical', 'high'].includes(i.criticality) ? 'bad' : ''}">${esc(tr(IT_CRIT[i.criticality]))}</span>`).join('، ') : esc(tr('لا شيء مسجل'))}</div>`; }).catch(() => {});
      $$('[data-rdel]', d).forEach(b => b.onclick = async () => { await db.del('it_ci_rels', { id: 'eq.' + b.dataset.rdel }); d.close(); route(); });
      const ad = $('#radd', d); if (ad) ad.onclick = async () => { try { await db.ins('it_ci_rels', { company_id: S.cid, from_ci: c.id, to_ci: $('#rt', d).value, kind: $('#rk', d).value }); d.close(); route(); } catch (e) { toast(e.message); } }; };
    itCard(box, { title: 'عناصر التهيئة', rows: cis, add: '+ عنصر', onRow: view, empty: 'لا توجد عناصر',
      note: 'الخدمات والتطبيقات والخوادم وقواعد البيانات والشبكات وما يعتمد كل منها عليه. تُعرف منها الخدمات المتأثرة عند عطل أو تغيير، وتظهر الخدمات المختارة للموظفين في صفحة حالة الأنظمة.',
      cols: [{ t: 'العنصر', h: c => `<b>${esc(uN(c.name))}</b><div class="small muted">${esc(tr(IT_CIK[c.kind]))} · ${esc(tr(IT_ENV[c.environment]))}</div>` }, { t: 'الأهمية', h: c => `<span class="badge ${['critical', 'high'].includes(c.criticality) ? 'bad' : ''}">${esc(tr(IT_CRIT[c.criticality]))}</span>` },
        { t: 'الحالة التشغيلية', h: c => `<span class="badge ${c.svc_status === 'operational' ? 'ok' : c.svc_status === 'outage' ? 'bad' : 'wait'}">${esc(tr(IT_SVC[c.svc_status]))}</span>${c.show_on_status ? ` <span class="badge">${esc(tr('ظاهر للموظفين'))}</span>` : ''}` },
        { t: 'يعتمد على', h: c => rels.filter(x => x.from_ci === c.id).map(x => esc(uN((cm[x.to_ci] || {}).name) || '')).join('، ') || '—' }, { t: 'المسؤول', h: c => c.owner_emp ? esc(ctx.en(c.owner_emp)) : '—' }] });
  },
  // endpoint compliance (from the customer's MDM / antivirus export, or entered on the device)
  async endpoints(box) {
    const [rows, fr] = await Promise.all([db.rpc('it_endpoint_report', { p_company: S.cid }), db.rpc('it_endpoint_freshness', { p_company: S.cid }).catch(() => null)]), bad = rows.filter(r => r.issues.length);
    const IS = { encryption: 'غير مشفر', antivirus: 'بلا مضاد فيروسات', patch: 'تحديثات متأخرة', mdm: 'غير مسجل في الإدارة', stale: 'لم يظهر منذ مدة' };
    // 0340: the data comes from the company's device-management tool by file; say how old it is, and warn when it is older than the company's limit
    if (fr) { const fc = document.createElement('div'); fc.className = 'note' + (fr.late ? ' warn' : ''); fc.style.marginBottom = '12px';
      fc.innerHTML = `${esc(tr('آخر استيراد من أداة إدارة الأجهزة'))}: <b class="num">${fr.at ? esc(saT(fr.at)) : esc(tr('لم يُستورد بعد'))}</b>${fr.rows != null ? ' · ' + esc(tr('أجهزة محدّثة')) + ' <span class="num">' + fr.rows + '</span>' : ''}
        ${fr.late ? '<br><b>' + esc(tr('البيانات قديمة: صدّر تقرير الأجهزة من أداتكم (مثل Intune ← الأجهزة ← تصدير) واستورده هنا.')) + '</b>' : ''}
        <div class="row small" style="gap:6px;margin-top:6px;align-items:center">${esc(tr('نبّهني إذا مضى على آخر استيراد أكثر من'))} <input type="number" id="itesd" min="1" max="90" value="${fr.stale_days}" style="width:70px"> ${esc(tr('يوم'))} <button type="button" class="btn sm" id="itess">${esc(tr('حفظ'))}</button></div>`;
      box.appendChild(fc);
      $('#itess', fc).onclick = () => busy($('#itess', fc), async () => { try { await db.rpc('it_ep_stale_set', { p_company: S.cid, p_days: +$('#itesd', fc).value }); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } }); }
    const yn = v => v === true ? `<span class="ok">✓</span>` : v === false ? `<span class="bad">✗</span>` : '—';
    itCard(box, { title: 'امتثال الأجهزة', rows, empty: 'لا توجد أجهزة', note: tr('الممتثل: قرص مشفر، مضاد فيروسات يعمل، تحديث أمني حديث، ومسجل في أداة إدارة الأجهزة (إلا الجهاز الشخصي). غير الممتثلة الآن') + ': ' + bad.length,
      head: `<button class="btn" id="itepi">${esc(tr('استيراد من أداة إدارة الأجهزة'))}</button>`,
      cols: [{ t: 'الجهاز', h: r => `<b class="num">${esc(r.tag)}</b> ${esc(tr(IT_KIND[r.kind] || ''))}${r.byod ? ` <span class="badge">${esc(tr('شخصي'))}</span>` : ''}<div class="small muted">${esc(r.os || '')}${r.employee ? ' · ' + esc(uT(r.employee)) : ''}</div>` },
        { t: 'مشفر', h: r => yn(r.encrypted) }, { t: 'مضاد الفيروسات', h: r => yn(r.av) }, { t: 'إدارة الأجهزة', h: r => yn(r.mdm) }, { t: 'آخر تحديث', h: r => fdate(r.patched) }, { t: 'آخر ظهور', h: r => fdate(r.seen) },
        { t: 'الملاحظات', h: r => r.issues.length ? r.issues.map(i => `<span class="badge bad">${esc(tr(IS[i]))}</span>`).join(' ') : `<span class="badge ok">${esc(tr('ممتثل'))}</span>` }] });
    $('#itepi', box).onclick = () => itImport('استيراد من أداة إدارة الأجهزة', 'تقرير CSV من Intune أو أي أداة لديكم: عمود للجهاز (الوسم أو الرقم التسلسلي أو اسم الجهاز)، ونظام التشغيل، والتشفير، ومضاد الفيروسات، وتاريخ آخر تحديث، وآخر ظهور. ملف التصدير من Intune يُقرأ كما هو (Device name، Serial number، OS، OS version، Encrypted، Last check-in).',
      o => { const dv = itDev(o); if (!dv.tag && !dv.serial && !dv.hostname) return null; const r = Object.assign(dv, { os: itCol(o, ['os', 'operating system', 'operatingsystem', 'نظام التشغيل']), os_version: itCol(o, ['os version', 'osversion', 'version', 'الإصدار']),
          patched_on: itDate(itCol(o, ['last patch', 'lastpatch', 'patched on', 'patchedon', 'last update', 'lastupdate', 'آخر تحديث'])), last_seen: itDate(itCol(o, ['last seen', 'lastseen', 'last check in', 'lastcheckin', 'last sync', 'lastsync', 'آخر ظهور'])) });
        const en = itCol(o, ['encrypted', 'encryption', 'bitlocker', 'filevault', 'التشفير']), av = itCol(o, ['av', 'antivirus', 'defender', 'mdatp', 'مضاد الفيروسات']), md = itCol(o, ['mdm', 'managed', 'enrolled']);
        if (en) r.encrypted = en; if (av) r.av = av; if (md) r.mdm = md; return r; }, rows => db.rpc('it_endpoints_import', { p_company: S.cid, p_rows: rows }));
  },
  // certificates, domains and DNS
  async certs(box, ctx) {
    const [cs, cis] = await Promise.all([db.get('it_certs', { company_id: 'eq.' + S.cid, order: 'expires_on' }), db.get('it_cis', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => [])]);
    const left = c => Math.round((new Date(c.expires_on) - new Date(today())) / 864e5);
    itCard(box, { title: 'الشهادات والنطاقات', rows: cs, add: '+ شهادة أو نطاق', empty: 'لا توجد شهادات',
      note: 'شهادات SSL وتوقيع البرمجيات وشهادة الفوترة الإلكترونية والنطاقات وسجلات DNS بتواريخ انتهائها: انتهاء شهادة سبب شائع للانقطاع. تظهر في التنبيهات قبل 30 يوما.',
      onRow: c => itEdit('it_certs', 'شهادة أو نطاق', [{ k: 'kind', l: 'النوع', t: 'sel', o: IT_CERTK, d: 'ssl' }, { k: 'name', l: 'الاسم أو النطاق', req: 1, ltr: 1 }, { k: 'issuer', l: 'الجهة المصدرة أو المسجّل', max: 120 },
          { k: 'location', l: 'مثبتة على', max: 200 }, { k: 'ci_id', l: 'العنصر', t: 'sel', blank: 1, o: cis.map(x => [x.id, x.name]) }, { k: 'issued_on', l: 'تاريخ الإصدار', t: 'date' }, { k: 'expires_on', l: 'تاريخ الانتهاء', t: 'date', req: 1 },
          { k: 'owner_emp', l: 'المسؤول', t: 'emp' }, { k: 'auto_renew', l: 'تجديد تلقائي', t: 'bool' }, { k: 'active', l: 'نشطة', t: 'bool', d: true }, { k: 'notes', l: 'ملاحظات (سجلات DNS وغيرها)', t: 'area', max: 2000, w: 1 }],
        c, ctx, { del: true, files: true, extra: () => itFilesBox() }),
      cols: [{ t: 'الاسم', h: c => `<b dir="ltr">${esc(uN(c.name))}</b><div class="small muted">${esc(tr(IT_CERTK[c.kind]))}${c.issuer ? ' · ' + esc(c.issuer) : ''}</div>` }, { t: 'مثبتة على', h: c => esc(uT(c.location) || '—') },
        { t: 'تنتهي', h: c => fdate(c.expires_on) + ` <span class="badge ${left(c) < 0 ? 'bad' : left(c) <= 30 ? 'wait' : ''}">${left(c) < 0 ? esc(tr('منتهية')) : left(c) + ' ' + esc(tr('يوم'))}</span>` }, { t: 'تجديد تلقائي', h: c => c.auto_renew ? '✓' : '—' }] });
  },
  // access review campaigns
  async reviews(box, ctx) {
    const qp = new URLSearchParams(location.hash.split('?')[1] || ''), cur = qp.get('r');
    const [rs, sys] = await Promise.all([db.get('it_reviews', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), db.get('it_systems', { company_id: 'eq.' + S.cid, order: 'name' }).catch(() => [])]);
    if (cur) { const r = rs.find(x => x.id === cur); if (!r) return; const items = await db.get('it_review_items', { review_id: 'eq.' + cur, order: 'person' });
      box.innerHTML = `<a href="#/it?t=reviews" class="small back">${esc(tr('مراجعات الصلاحيات'))}</a>`;
      const c = itCard(box, { title: r.no + ' · ' + r.title, rows: items, empty: 'لا توجد بنود', note: tr('موعد الانتهاء') + ' ' + r.due_on + ' · ' + tr('لم يُقرر') + ': ' + items.filter(i => !i.decision).length,
        head: r.status === 'open' ? `<button class="btn" id="itrc">${esc(tr('إغلاق المراجعة'))}</button>` : '',
        cols: [{ t: 'الموظف', h: i => esc(uT(i.person) || '—') }, { t: 'النظام', h: i => esc(i.system) + (i.privileged ? ` <span class="badge bad">${esc(tr('مميزة'))}</span>` : '') }, { t: 'المستوى', h: i => esc(itLevel(i.level) || '—') },
          { t: 'المراجع', h: i => esc(i.reviewer_name || '—') }, { t: 'القرار', h: i => i.decision ? `<span class="badge ${i.decision === 'keep' ? 'ok' : 'bad'}">${esc(tr(i.decision === 'keep' ? 'إبقاء' : 'سحب'))}</span> <span class="small muted">${esc(i.decided_by || '')}${i.note ? ' · ' + esc(uN(i.note)) : ''}</span>` : `<span class="badge wait">${esc(tr('بانتظار'))}</span>` }] });
      if ($('#itrc', c)) $('#itrc', c).onclick = async () => { const x = await db.rpc('it_review_close', { p_id: cur }); toast(tr('أُغلقت المراجعة') + ' · ' + tr('لم يُقرر') + ' ' + x.undecided); route(); };
      return; }
    // 0303: campaigns launched by themselves every 3 / 6 / 12 months (the server's daily job), reviewers reminded on the phone
    const [st] = await db.get('it_settings', { company_id: 'eq.' + S.cid, select: 'review_every_months,review_days,review_last_auto' }).catch(() => [null]);
    const sc = document.createElement('div'); sc.className = 'card'; sc.style.marginBottom = '14px';
    sc.innerHTML = `<h2>${esc(tr('الإطلاق التلقائي للمراجعات'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('تبدأ مراجعة جديدة لكل الصلاحيات تلقائيا عند حلول موعدها، وتصل للمراجعين، ويُذكَّر المتأخر منهم بإشعار على جواله قبل الموعد بثلاثة أيام وكل يوم بعد تجاوزه.'))}</p>
      <div class="row" style="gap:8px;flex-wrap:wrap;align-items:center"><select id="itrsm" style="width:auto" aria-label="${esc(tr('الإطلاق التلقائي للمراجعات'))}"><option value="">${esc(tr('يدويا فقط'))}</option>${[3, 6, 12].map(m => opt(m, tr('كل') + ' ' + m + ' ' + tr('أشهر'), st && st.review_every_months)).join('')}</select>
        <label class="small row" style="gap:4px">${esc(tr('مدة المراجعة (يوم)'))} <input type="number" id="itrsd" min="3" max="60" style="width:80px" value="${(st && st.review_days) || 14}"></label>
        <button class="btn sm pri" id="itrss">${esc(tr('حفظ'))}</button>${st && st.review_last_auto ? `<span class="small muted">${esc(tr('آخر إطلاق تلقائي'))}: <span class="num">${esc(st.review_last_auto)}</span></span>` : ''}</div>`;
    box.appendChild(sc);
    $('#itrss', sc).onclick = () => busy($('#itrss', sc), async () => { try { const m = $('#itrsm', sc).value; await db.rpc('it_review_schedule_set', { p_company: S.cid, p_months: m ? +m : null, p_days: +$('#itrsd', sc).value || 14 }); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } });
    itCard(box, { title: 'مراجعات الصلاحيات', rows: rs, add: '+ مراجعة جديدة', empty: 'لا توجد مراجعات',
      note: 'تذهب كل صلاحية قائمة (ومنها مستخدمو وعد أنفسهم) لمدير الموظف ليؤكدها أو يسحبها، ويُحفظ قراره. سحب صلاحية في وعد يفتح طلبا للمالك أو مدير النظام ليعدلها من صفحة المستخدمين.',
      onRow: r => { if (r) { location.hash = '#/it?t=reviews&r=' + r.id; return; }
        dlg(tr('مراجعة جديدة'), `<div class="fg">${field('العنوان', inp('t', tr('مراجعة صلاحيات') + ' ' + today().slice(0, 7), 'required maxlength="200"'), 'wide')}${field('تنتهي في', `<input type="date" name="d" required value="${addDays(today(), 14)}">`)}
            ${field('الأنظمة (فارغ = كلها)', `<select name="s" multiple size="5" style="height:auto">${sys.filter(s => !s.is_waad).map(s => opt(s.id, uN(s.name))).join('')}</select>`, 'wide')}
            <label class="row wide" style="gap:8px"><input type="checkbox" name="w" style="width:auto" checked> ${esc(tr('ضمّن مستخدمي وعد وصلاحياتهم'))}</label></div>`,
          async (f, d) => { const s = [...$('select[name=s]', d).selectedOptions].map(o => o.value);
            const x = await db.rpc('it_review_start', { p_company: S.cid, p_title: f.t, p_due: f.d, p_systems: s.length ? s : null, p_waad: !!f.w }); toast(tr('أُرسلت للمراجعين') + ' · ' + x.items); }); },
      cols: [{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'المراجعة', h: r => esc(uT(r.title)) }, { t: 'تنتهي', h: r => fdate(r.due_on) + (r.status === 'open' && r.due_on < today() ? ` <span class="badge bad">${esc(tr('متأخرة'))}</span>` : '') },
        { t: 'الحالة', h: r => `<span class="badge ${r.status === 'open' ? 'wait' : 'ok'}">${esc(tr(r.status === 'open' ? 'مفتوحة' : 'مغلقة'))}</span>` }] });
  },
  // systems with their levels, segregation-of-duties rules, Waad's own users
  async systems(box, ctx) {
    const [sys, rules, conf, wa] = await Promise.all([db.get('it_systems', { company_id: 'eq.' + S.cid, order: 'name' }), db.get('it_sod_rules', { company_id: 'eq.' + S.cid, order: 'title' }),
      db.rpc('it_sod_conflicts', { p_company: S.cid }).catch(() => []), db.rpc('it_waad_access', { p_company: S.cid }).catch(() => [])]);
    const sm = {}; sys.forEach(s => sm[s.id] = s);
    const lines = v => (v || '').split(/[\n،,]/).map(x => x.trim()).filter(Boolean);
    itCard(box, { title: 'الأنظمة ومستويات الصلاحية', rows: sys, add: '+ نظام', empty: 'لا توجد أنظمة',
      head: sys.some(s => s.is_waad) ? '' : `<button class="btn" id="itws">${esc(tr('أضف نظام وعد'))}</button>`,
      note: 'كل نظام بمستويات صلاحيته، والمستويات المميزة (إدارة النظام) تُراجع في مدة أقصر. نظام «وعد» يمثل أدوار وصلاحيات مستخدمي وعد نفسه.',
      onRow: s => itEdit('it_systems', 'نظام', [{ k: 'name', l: 'الاسم', req: 1, max: 120 }, { k: 'owner_emp', l: 'مالك النظام (يعتمد طلبات الوصول)', t: 'emp' }, { k: 'levels', l: 'مستويات الصلاحية (افصل بفاصلة)', w: 1, max: 1000 },
          { k: 'privileged', l: 'المستويات المميزة (افصل بفاصلة)', w: 1, max: 1000 }, { k: 'review_days', l: 'المراجعة كل (يوم)', t: 'num', d: 90 }, { k: 'priv_review_days', l: 'مراجعة الصلاحية المميزة كل (يوم)', t: 'num', d: 30 },
          { k: 'description', l: 'الوصف', t: 'area', max: 1000, w: 1 }, { k: 'active', l: 'نشط', t: 'bool', d: true }],
        s ? Object.assign({}, s, { levels: (s.levels || []).join('، '), privileged: (s.privileged || []).join('، ') }) : null, ctx, { del: !(s && s.is_waad), fix: f => ({ levels: lines(f.levels), privileged: lines(f.privileged) }) }),
      cols: [{ t: 'النظام', h: s => `<b>${esc(uN(s.name))}</b>${s.is_waad ? ` <span class="badge">${esc(tr('وعد'))}</span>` : ''}<div class="small muted">${(s.levels || []).map(esc).join('، ')}</div>` },
        { t: 'المميزة', h: s => (s.privileged || []).map(esc).join('، ') || '—' }, { t: 'المالك', h: s => s.owner_emp ? esc(ctx.en(s.owner_emp)) : '—' }, { t: 'المراجعة', h: s => `<span class="num">${s.review_days} / ${s.priv_review_days}</span> ${esc(tr('يوم'))}` }] });
    if ($('#itws', box)) $('#itws', box).onclick = async () => { await db.rpc('it_waad_system', { p_company: S.cid }); route(); };
    const lv = (sid, l) => esc(uN((sm[sid] || {}).name) || '') + (l ? ' · ' + esc(l) : ' · ' + esc(tr('أي مستوى')));
    itCard(box, { title: 'قواعد فصل المهام', rows: rules, add: '+ قاعدة', empty: 'لا توجد قواعد',
      note: 'صلاحيتان لا يجمعهما شخص واحد (مثل إنشاء أمر الشراء واعتماد الدفع). يظهر التعارض أدناه وعند اعتماد طلب صلاحية. القاعدة المانعة ترفض منح الصلاحية الثانية لمن يملك الأولى، في سجل الأنظمة وفي أدوار وعد وصلاحياته؛ والقاعدة غير المانعة تكشف التعارض فقط.',
      onRow: r => { const so = sys.map(s => [s.id, s.name]); itEdit('it_sod_rules', 'قاعدة فصل المهام', [{ k: 'title', l: 'القاعدة', req: 1, w: 1 }, { k: 'a_system', l: 'النظام الأول', t: 'sel', o: so, req: 1 }, { k: 'a_level', l: 'المستوى (فارغ = أي مستوى)', max: 80 },
        { k: 'b_system', l: 'النظام الثاني', t: 'sel', o: so, req: 1 }, { k: 'b_level', l: 'المستوى (فارغ = أي مستوى)', max: 80 }, { k: 'prevent', l: 'يمنع المنح (لا يكتفي بالكشف)', t: 'bool' }, { k: 'note', l: 'ملاحظة', max: 500, w: 1 }], r, ctx, { del: true }); },
      cols: [{ t: 'القاعدة', h: r => esc(uT(r.title)) + ` <span class="badge ${r.prevent ? 'bad' : ''}">${esc(tr(r.prevent ? 'يمنع المنح' : 'يكشف فقط'))}</span>` }, { t: 'لا يجتمع', h: r => lv(r.a_system, r.a_level) + ' <b>×</b> ' + lv(r.b_system, r.b_level) }] });
    itCard(box, { title: 'التعارضات القائمة', rows: conf, empty: 'لا توجد تعارضات', cols: [{ t: 'الموظف', h: c => esc(uN(c.name)) }, { t: 'القاعدة', h: c => esc(c.rule) }, { t: 'يجمع', h: c => esc(c.a) + ' <b>+</b> ' + esc(c.b) }] });
    itCard(box, { title: 'مستخدمو وعد وصلاحياتهم', rows: wa, empty: 'لا يوجد', note: 'تُعدّل من صفحة المستخدمين (للمالك ومدير النظام)، وتدخل في مراجعات الصلاحيات تلقائيا.',
      cols: [{ t: 'المستخدم', h: m => esc(uN(m.name)) + (m.left ? ` <span class="badge bad">${esc(tr('انتهت خدمته'))}</span>` : '') }, { t: 'الدور', h: m => esc(tr(ROLES[m.role] || m.role)) + (m.extra_roles.length ? ' + ' + m.extra_roles.map(r => esc(tr(ROLES[r] || r))).join('، ') : '') },
        { t: 'الصلاحيات', h: m => m.perms.length ? `<span class="small">${m.perms.map(p => esc(itLevel(p))).join('، ')}</span>` : '—' }, { t: 'الفروع', h: m => m.branches ? `<span class="num">${m.branches.length}</span>` : esc(tr('كل الفروع')) }] });
    if (has('owner', 'admin')) { const sb = document.createElement('div'); sb.className = 'card'; sb.id = 'sod'; sb.style.marginTop = '14px'; box.appendChild(sb); await sodCard(sb, true); }   // «زائدة» 2026-12-22: was #/sod in finance
  },
  // 0303: phishing drills inside Waad — a realistic notice in the staff's bell; opening it counts as a click, reporting it is the right answer
  async phish(box, ctx) {
    const [rs, deps] = await Promise.all([db.rpc('phish_results', { p_company: S.cid }).catch(() => []), db.get('departments', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => [])]);
    const pct = (a, n) => n ? Math.round(a * 100 / n) + '%' : '—';
    box.insertAdjacentHTML('beforeend', `<div class="note">${esc(tr('التمرين داخل وعد فقط: لا يُرسل أي بريد ولا رسالة خارج النظام. يصل الإشعار إلى جرس الموظفين المختارين بنص يشبه الإشعارات المعتادة، ومن يفتحه يُسجَّل نقره ويرى درسا قصيرا، ومن يبلّغ عنه يُسجَّل تصرفه الصحيح. فريق التقنية لا يصله التمرين.'))}</div>`);
    const view = c => modal(c.no + ' · ' + uT(c.title), `<p class="small muted" style="margin-top:0">${esc(tr('نص الإشعار'))}: «${esc(c.lure)}»</p>
      <div class="grid" style="margin-bottom:10px">${[['المستهدفون', c.targets], ['فتحوا الرابط', c.clicked + ' (' + pct(c.clicked, c.targets) + ')'], ['أبلغوا عنه', c.reported + ' (' + pct(c.reported, c.targets) + ')']].map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${esc(String(v))}</div></div>`).join('')}</div>
      ${tbl([{ t: 'الموظف', h: x => esc(uN(x.name) || '—') }, { t: 'فتح الرابط', h: x => x.clicked ? `<span class="badge bad">${esc(tr('نعم'))}</span> <span class="small num">${itDT(x.clicked)}</span>` : '—' },
        { t: 'أبلغ', h: x => x.reported ? `<span class="badge ok">${esc(tr('نعم'))}</span> <span class="small num">${itDT(x.reported)}</span>` : '—' }], c.people || [], { empty: 'لا يوجد' })}
      ${c.status === 'open' ? `<button type="button" class="btn" id="phcl">${esc(tr('إنهاء الحملة'))}</button>` : ''}`, { wide: true, ok: tr('إغلاق') });
    itCard(box, { title: 'تمارين التصيّد', rows: rs, add: '+ تمرين جديد', empty: 'لا توجد تمارين',
      note: 'قِس وعي الموظفين برسالة مشبوهة تجريبية، ثم تابع نسبة من فتحها ومن أبلغ عنها في كل تمرين.',
      onRow: c => { if (c) { const d = view(c); if ($('#phcl', d)) $('#phcl', d).onclick = async () => { try { await db.rpc('phish_close', { p_id: c.id }); d.close(); route(); } catch (e) { toast(e.message); } }; return; }
        dlg(tr('تمرين تصيّد جديد'), `<div class="fg">${field('اسم التمرين (لا يراه الموظفون)', inp('t', '', 'required maxlength="120"'), 'wide')}
            ${field('نص الإشعار الذي يصل للموظف', inp('l', tr('تحديث مطلوب: أكّد بيانات حسابك قبل إيقافه'), 'required maxlength="200"'), 'wide')}
            ${field('الدرس الذي يظهر بعد الفتح أو البلاغ', `<textarea name="s" rows="4" maxlength="2000">${esc(tr('علامات الرسالة المشبوهة: الاستعجال، وطلب بيانات الدخول، ورابط لا تعرف مصدره. لا تُدخل كلمة مرورك إلا في صفحة الدخول المعتادة، وأبلغ فريق التقنية عن أي رسالة مريبة.'))}</textarea>`, 'wide')}
            ${field('القسم (فارغ = كل الموظفين)', `<select name="dp"><option value="">${esc(tr('كل الموظفين'))}</option>${deps.map(x => opt(x.id, uN(x.name))).join('')}</select>`)}
            ${field('مدة التمرين (يوم)', inp('n', '7', 'type="number" min="1" max="30" required'))}</div>`,
          async f => { const x = await db.rpc('phish_start', { p_company: S.cid, p_title: f.t, p_lure: f.l, p_lesson: blank(f.s), p_dept: blank(f.dp), p_days: +f.n || 7 }); toast(tr('بدأ التمرين') + ' · ' + x.targets); }); },
      cols: [{ t: 'الرقم', h: c => `<span class="num">${esc(c.no)}</span>` }, { t: 'التمرين', h: c => esc(uT(c.title)) + (c.dept ? `<div class="small muted">${esc(uN(c.dept))}</div>` : '') },
        { t: 'فتحوا الرابط', h: c => `<span class="num">${c.clicked} / ${c.targets}</span> <span class="badge ${c.clicked ? 'bad' : 'ok'}">${pct(c.clicked, c.targets)}</span>` },
        { t: 'أبلغوا عنه', h: c => `<span class="num">${c.reported}</span> <span class="badge ok">${pct(c.reported, c.targets)}</span>` },
        { t: 'الحالة', h: c => `<span class="badge ${c.status === 'open' ? 'wait' : ''}">${esc(tr(c.status === 'open' ? 'جارٍ' : 'منتهٍ'))}</span> <span class="small num">${fdate(c.closes_on)}</span>` }] });
  },
  // security incidents: report → triage → contain → eradicate → recover → close with lessons learned
  async secinc(box, ctx) {
    const [si, as] = await Promise.all([db.get('it_sec_incidents', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 300 }), db.get('it_assets', { company_id: 'eq.' + S.cid, select: 'id,tag', order: 'tag' })]);
    const STEPS = [['triage', 'بدء التقييم'], ['contained', 'تم الاحتواء'], ['eradicated', 'أُزيل السبب'], ['recovered', 'تم التعافي'], ['closed', 'إغلاق'], ['false_positive', 'إنذار كاذب'], ['authority', 'أُبلغت الجهة المختصة'], ['subjects', 'أُبلغ أصحاب البيانات'], ['lead', 'أتولى قيادته']];
    const view = s => { if (!s) return dlg(tr('حادث أمني جديد'), `<div class="fg">${field('النوع', itSel('k', IT_SECK, 'phishing'))}${field('العنوان', inp('t', '', 'required maxlength="200"'), 'wide')}${field('الوصف', `<textarea name="b" rows="3" maxlength="4000"></textarea>`, 'wide')}</div>`,
        async f => { await db.rpc('it_sec_report', { p_company: S.cid, p_kind: f.k, p_title: f.t, p_body: f.b }); });
      db.get('it_sec_events', { incident_id: 'eq.' + s.id, order: 'at' }).then(ev => { const open = !['closed', 'false_positive'].includes(s.status);
        const d = itEdit('it_sec_incidents', 'حادث أمني', [{ k: 'title', l: 'العنوان', req: 1, w: 1 }, { k: 'kind', l: 'النوع', t: 'sel', o: IT_SECK }, { k: 'severity', l: 'الخطورة', t: 'sel', o: IT_SEV },
            { k: 'description', l: 'الوصف', t: 'area', max: 4000, w: 1 }, { k: 'affected', l: 'المتأثر (أنظمة، أجهزة، أشخاص)', t: 'area', max: 2000, w: 1 }, { k: 'asset_id', l: 'الجهاز', t: 'sel', blank: 1, o: as.map(a => [a.id, a.tag]) },
            { k: 'personal_data', l: 'يمس بيانات شخصية', t: 'bool' }, { k: 'records_affected', l: 'عدد السجلات المتأثرة', t: 'num', min: 0 }, { k: 'lessons', l: 'الدروس المستفادة', t: 'area', max: 4000, w: 1 }], s, ctx,
          { name: s => s.no + ' · ' + s.title, files: true, extra: () => `<div class="wide small"><b>${esc(tr('الحالة'))}:</b> <span class="badge">${esc(tr(IT_SECS[s.status]))}</span> · ${esc(s.reporter_name || '')} · ${itDT(s.detected_at)}${s.lead_name ? ' · ' + esc(tr('القائد')) + ' ' + esc(s.lead_name) : ''}
              ${s.authority_at ? ` · ${esc(tr('أُبلغت الجهة'))} ${itDT(s.authority_at)} ${esc(s.authority_ref || '')}` : ''}</div>
            <div class="wide"><h3>${esc(tr('الخط الزمني'))}</h3>${ev.map(e => `<div class="small"><b>${esc(tr((STEPS.find(x => x[0] === e.step) || [0, e.step])[1]))}</b> · ${itDT(e.at)} · ${esc(uT(e.by_name) || '')}${e.body ? ' · ' + esc(uT(e.body)) : ''}</div>`).join('') || '—'}</div>
            <div class="wide">${field('ملاحظة الخطوة', `<input id="secn" maxlength="2000">`)}<div class="row" style="gap:6px;flex-wrap:wrap;margin-top:6px">${STEPS.filter(x => open || x[0] === 'note').map(([k, t]) => `<button type="button" class="btn sm ${['closed', 'false_positive'].includes(k) ? 'danger' : ''}" data-sst="${k}">${esc(tr(t))}</button>`).join('')}<button type="button" class="btn sm" data-sst="note">${esc(tr('ملاحظة'))}</button></div></div>` + itFilesBox() });
        $$('[data-sst]', d).forEach(b => b.onclick = async () => { const k = b.dataset.sst; let ref = null; if (k === 'authority') { ref = prompt(tr('رقم البلاغ لدى الجهة (اختياري)')) || null; }
          try { await db.rpc('it_sec_step', { p_id: s.id, p_step: k, p_note: blank($('#secn', d).value.trim()), p_ref: ref }); d.close(); route(); } catch (e) { toast(e.message); } }); }); };
    itCard(box, { title: 'الحوادث الأمنية', rows: si, add: '+ حادث', onRow: view, empty: 'لا توجد حوادث',
      note: 'يبلّغ أي موظف من «طلب دعم تقني»، ويراها فريق التقنية فقط. الخطوات بالترتيب: التقييم، الاحتواء، إزالة السبب، التعافي، ثم الإغلاق بالدروس المستفادة. مهلة إبلاغ الجهة المختصة عن تسرب البيانات الشخصية من الإعدادات بعد التحقق من المصدر الرسمي.',
      cols: [{ t: 'الرقم', h: s => `<span class="num">${esc(s.no)}</span>` }, { t: 'الحادث', h: s => esc(uT(s.title)) + `<div class="small muted">${esc(tr(IT_SECK[s.kind]))} · ${esc(s.reporter_name || '')}</div>` },
        { t: 'الخطورة', h: s => `<span class="badge ${['high', 'critical'].includes(s.severity) ? 'bad' : 'wait'}">${esc(tr(IT_SEV[s.severity]))}</span>${s.personal_data ? ` <span class="badge bad">${esc(tr('بيانات شخصية'))}</span>` : ''}` },
        { t: 'الحالة', h: s => `<span class="badge ${['closed', 'false_positive'].includes(s.status) ? 'ok' : 'wait'}">${esc(tr(IT_SECS[s.status]))}</span>` }, { t: 'الاكتشاف', h: s => itDT(s.detected_at) }] });
  },
  // vulnerabilities from the customer's scan reports
  async vulns(box, ctx) {
    const [vs, as, chs] = await Promise.all([db.get('it_vulns', { company_id: 'eq.' + S.cid, order: 'due_on', limit: 1000 }), db.get('it_assets', { company_id: 'eq.' + S.cid, select: 'id,tag', order: 'tag' }),
      db.get('it_changes', { company_id: 'eq.' + S.cid, select: 'id,no,title', order: 'created_at.desc', limit: 100 }).catch(() => [])]);
    const am = {}; as.forEach(a => am[a.id] = a.tag);
    const openV = vs.filter(v => ['open', 'in_progress'].includes(v.status)), rest = vs.filter(v => !['open', 'in_progress'].includes(v.status)).slice(0, 200);
    const form = v => itEdit('it_vulns', 'ثغرة', [{ k: 'title', l: 'الثغرة', req: 1, max: 300, w: 1 }, { k: 'ref', l: 'المرجع (CVE)', max: 60, ltr: 1 }, { k: 'severity', l: 'الخطورة', t: 'sel', o: IT_VSEV, d: 'medium' }, { k: 'cvss', l: 'درجة CVSS', t: 'num', min: 0, maxv: 10 },
        { k: 'asset_id', l: 'الجهاز', t: 'sel', blank: 1, o: as.map(a => [a.id, a.tag]) }, { k: 'host', l: 'العنوان أو اسم الجهاز', max: 200, ltr: 1 }, { k: 'found_on', l: 'تاريخ الاكتشاف', t: 'date', d: today() }, { k: 'due_on', l: 'موعد المعالجة', t: 'date' },
        { k: 'status', l: 'الحالة', t: 'sel', o: IT_VST, d: 'open' }, { k: 'change_id', l: 'تغيير المعالجة', t: 'sel', blank: 1, o: chs.map(c => [c.id, c.no + ' · ' + c.title]) },
        { k: 'accept_reason', l: 'سبب قبول الخطر', t: 'area', max: 1000, w: 1 }, { k: 'accept_until', l: 'يُراجع القبول في', t: 'date' }, { k: 'notes', l: 'ملاحظات', max: 1000, w: 1 }], v, ctx, { del: true, files: true, extra: () => itFilesBox() });
    const cols = [{ t: 'الثغرة', h: v => esc(uT(v.title)) + `<div class="small muted" dir="ltr">${esc(v.ref || '')}${v.source ? ' · ' + esc(v.source) : ''}</div>` }, { t: 'الخطورة', h: v => `<span class="badge ${['critical', 'high'].includes(v.severity) ? 'bad' : v.severity === 'medium' ? 'wait' : ''}">${esc(tr(IT_VSEV[v.severity]))}</span>${v.cvss != null ? ` <span class="num small">${v.cvss}</span>` : ''}` },
      { t: 'الجهاز', h: v => v.asset_id ? `<span class="num">${esc(am[v.asset_id] || '')}</span>` : `<span dir="ltr">${esc(v.host || '—')}</span>` }, { t: 'الموعد', h: v => fdate(v.due_on) + (['open', 'in_progress'].includes(v.status) && v.due_on < today() ? ` <span class="badge bad">${esc(tr('متأخرة'))}</span>` : '') },
      { t: 'الحالة', h: v => `<span class="badge ${v.status === 'fixed' ? 'ok' : ''}">${esc(tr(IT_VST[v.status]))}</span>` }];
    const c = itCard(box, { title: 'الثغرات المفتوحة', rows: openV, add: '+ ثغرة', onRow: form, empty: 'لا توجد ثغرات مفتوحة', cols,
      note: 'من تقارير الفحص لديكم (CSV) أو يدويا. موعد المعالجة من خطورة الثغرة حسب أيام المنشأة في الإعدادات، والخطر المقبول للمالك أو مدير النظام بسبب وتاريخ مراجعة.',
      head: `<button class="btn" id="itvi">${esc(tr('استيراد تقرير فحص'))}</button>` });
    itCard(box, { title: 'المعالجة والمقبولة', rows: rest, onRow: form, cols, empty: 'لا توجد' });
    $('#itvi', c).onclick = () => dlg(tr('استيراد تقرير فحص'), `<div class="fg">${field('أداة الفحص', inp('src', '', 'maxlength="80" placeholder="Nessus / OpenVAS / Qualys"'))}</div>`, async f =>
      itImport('استيراد تقرير فحص', 'أعمدة التقرير: المرجع (CVE أو رقم الإضافة)، العنوان، الخطورة أو درجة CVSS، والجهاز (الوسم أو اسم الجهاز أو العنوان).',
        o => { const dv = itDev(o), title = itCol(o, ['title', 'name', 'vulnerability', 'plugin name', 'pluginname', 'الثغرة', 'synopsis']); if (!title && !itCol(o, ['cve', 'ref'])) return null;
          return Object.assign(dv, { host: itCol(o, ['host', 'ip', 'ip address', 'ipaddress', 'hostname', 'asset']), ref: itCol(o, ['cve', 'ref', 'reference', 'plugin id', 'pluginid', 'id']), title, severity: itCol(o, ['severity', 'risk', 'risk factor', 'riskfactor', 'الخطورة']), cvss: itCol(o, ['cvss', 'cvss score', 'cvssscore', 'cvss base score', 'cvssbasescore', 'cvss v3 base score', 'cvssv3basescore']) }); },
        rows => db.rpc('it_vulns_import', { p_company: S.cid, p_source: f.src, p_rows: rows })));
  },
  // controls register: NCA ECC or any framework; the company enters or imports the controls' text
  async controls(box, ctx) {
    const qp = new URLSearchParams(location.hash.split('?')[1] || ''), cur = qp.get('f');
    const [fw, comp] = await Promise.all([db.get('it_frameworks', { company_id: 'eq.' + S.cid, order: 'code' }), db.rpc('it_compliance', { p_company: S.cid }).catch(() => [])]);
    if (cur) { const f = fw.find(x => x.id === cur), cp = comp.find(x => x.id === cur) || {}; if (!f) return;
      const cs = await db.get('it_controls', { framework_id: 'eq.' + cur, order: 'code' });
      box.innerHTML = `<a href="#/it?t=controls" class="small back">${esc(tr('سجل الضوابط'))}</a>`;
      if ((cp.domains || []).length) itCard(box, { title: tr('الامتثال حسب النطاق') + ' · ' + (cp.score == null ? '—' : cp.score + '%'), rows: cp.domains, cols: [{ t: 'النطاق', h: d => esc(d.domain) }, { t: 'الضوابط', r: 1, h: d => d.n }, { t: 'النسبة', r: 1, h: d => d.score == null ? '—' : `<b class="${d.score >= 80 ? 'ok' : d.score >= 50 ? '' : 'bad'}">${d.score}%</b>` }] });
      const c = itCard(box, { title: f.code + ' · ' + f.name, rows: cs, add: '+ ضابط', empty: 'لا توجد ضوابط بعد: أضفها أو استوردها',
        head: `<button class="btn" id="itcT">${esc(tr('نموذج ملف الضوابط'))}</button> <button class="btn" id="itci">${esc(tr('استيراد الضوابط'))}</button>`,
        onRow: x => itEdit('it_controls', 'ضابط', [{ k: 'code', l: 'رقم الضابط', req: 1, max: 40, ltr: 1 }, { k: 'domain', l: 'النطاق الرئيسي', max: 200 }, { k: 'subdomain', l: 'النطاق الفرعي', max: 200 },
            { k: 'title', l: 'العنوان', max: 300, w: 1 }, { k: 'body', l: 'نص الضابط (كما في مصدره)', t: 'area', max: 4000, w: 1 }, { k: 'status', l: 'التقييم', t: 'sel', o: IT_CST, d: 'not_assessed' }, { k: 'owner_emp', l: 'المسؤول', t: 'emp' },
            { k: 'evidence', l: 'الأدلة', t: 'area', max: 2000, w: 1 }, { k: 'plan', l: 'خطة المعالجة', t: 'area', max: 2000, w: 1 }, { k: 'plan_due', l: 'موعد الخطة', t: 'date' }, { k: 'next_review', l: 'المراجعة القادمة', t: 'date' }],
          x, ctx, { del: true, files: true, name: x => x.code + (x.title ? ' · ' + x.title : ''), fix: () => ({ framework_id: cur }), extra: x => (x && x.assessed_on ? `<p class="small muted wide">${esc(tr('آخر تقييم'))}: ${esc(x.assessed_on)} · ${esc(x.assessed_by || '')}</p>` : '') + itFilesBox() }),
        cols: [{ t: 'الضابط', h: x => `<b class="num">${esc(x.code)}</b> ${esc(uT(x.title) || '')}<div class="small muted">${esc([x.domain, x.subdomain].filter(Boolean).join(' · '))}</div>` },
          { t: 'التقييم', h: x => `<span class="badge ${x.status === 'implemented' ? 'ok' : x.status === 'partial' ? 'wait' : x.status === 'not_implemented' ? 'bad' : ''}">${esc(tr(IT_CST[x.status]))}</span>` },
          { t: 'المسؤول', h: x => x.owner_emp ? esc(ctx.en(x.owner_emp)) : '—' }, { t: 'الخطة', h: x => x.plan_due ? fdate(x.plan_due) + (x.plan_due < today() && ['partial', 'not_implemented'].includes(x.status) ? ` <span class="badge bad">${esc(tr('متأخرة'))}</span>` : '') : '—' }] });
      // 0340: the empty file with the columns the import reads; the company fills it from the official edition it follows (Waad does not republish the controls)
      $('#itcT', c).onclick = () => anSave(new Blob(['\ufeff' + ['رقم الضابط', 'النطاق الرئيسي', 'النطاق الفرعي', 'العنوان', 'النص'].join(',') + '\r\n'], { type: 'text/csv;charset=utf-8' }), 'controls-template.csv');
      $('#itci', c).onclick = () => itImport('استيراد الضوابط', 'ملف CSV بأعمدة: رقم الضابط، النطاق الرئيسي، النطاق الفرعي، العنوان، النص. انسخ الضوابط من الإصدار الرسمي الذي تلتزم به منشأتك (مثل الضوابط الأساسية للأمن السيبراني من موقع الهيئة الوطنية للأمن السيبراني).',
        o => { const code = itCol(o, ['code', 'control', 'control id', 'controlid', 'id', 'رقم الضابط', 'الرقم']); return code ? { code, domain: itCol(o, ['domain', 'النطاق الرئيسي', 'المكون الأساسي', 'النطاق']), subdomain: itCol(o, ['subdomain', 'sub domain', 'النطاق الفرعي', 'المكون الفرعي']),
          title: itCol(o, ['title', 'name', 'العنوان']), body: itCol(o, ['text', 'body', 'description', 'control text', 'controltext', 'النص', 'نص الضابط']) } : null; },
        rows => db.rpc('it_controls_import', { p_framework: cur, p_rows: rows }));
      return; }
    itCard(box, { title: 'سجل الضوابط', rows: fw, add: '+ إطار', empty: 'لا توجد أطر',
      note: 'للضوابط الأساسية للأمن السيبراني (ECC) أو ضوابط البيانات أو الحوسبة السحابية أو ISO 27001 أو سياساتكم الداخلية: أدخل الضوابط أو استوردها من المصدر الرسمي الذي تلتزم به منشأتك، وقيّم كل ضابط، وأرفق أدلته، وتابع خطة معالجته. وعد لا يضع نص الضوابط من عنده.',
      onRow: f => { if (f) { location.hash = '#/it?t=controls&f=' + f.id; return; } itEdit('it_frameworks', 'إطار', [{ k: 'code', l: 'الرمز', req: 1, max: 40, ltr: 1, ph: 'ECC' }, { k: 'name', l: 'الاسم', req: 1 }, { k: 'version', l: 'الإصدار', max: 40 }, { k: 'source_note', l: 'المصدر', max: 500, w: 1, ph: 'nca.gov.sa' }], null, ctx); },
      cols: [{ t: 'الإطار', h: f => `<b>${esc(f.code)}</b> ${esc(uN(f.name))}<div class="small muted">${esc(f.version || '')}${f.source_note ? ' · ' + esc(f.source_note) : ''}</div>` },
        { t: 'الضوابط', r: 1, h: f => { const c = comp.find(x => x.id === f.id); return c ? `${c.applicable} / ${c.total}` : '—'; } },
        { t: 'الامتثال', r: 1, h: f => { const c = comp.find(x => x.id === f.id); return c && c.score != null ? `<b class="${c.score >= 80 ? 'ok' : c.score >= 50 ? '' : 'bad'}">${c.score}%</b>` : '—'; } },
        { t: 'خطط متأخرة', r: 1, h: f => { const c = comp.find(x => x.id === f.id); return c && c.plans_late ? `<span class="bad">${c.plans_late}</span>` : 0; } }] });
  },
  // backups and disaster recovery of the company's own systems, with restore tests
  async backups(box, ctx) {
    const [bs, cis] = await Promise.all([db.get('it_backups', { company_id: 'eq.' + S.cid, order: 'name' }), db.get('it_cis', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => [])]);
    const due = b => !b.last_test_on || b.last_test_on < addDays(today(), -b.test_every_days);
    itCard(box, { title: 'النسخ الاحتياطي والتعافي من الكوارث', rows: bs, add: '+ نسخة احتياطية', empty: 'لا توجد',
      note: 'لكل نظام مهم: ماذا يُنسخ، وكم مرة، وأين، ومدة الاحتفاظ، وأقصى فقد مقبول للبيانات (RPO) وأقصى وقت للاسترجاع (RTO)، وخطة التعافي، ونتيجة كل اختبار استرجاع.',
      onRow: b => { const d = itEdit('it_backups', 'نسخة احتياطية', [{ k: 'name', l: 'النظام أو البيانات', req: 1, w: 1 }, { k: 'ci_id', l: 'العنصر', t: 'sel', blank: 1, o: cis.map(x => [x.id, x.name]) }, { k: 'scope', l: 'ما يُنسخ', max: 500, w: 1 },
          { k: 'method', l: 'الطريقة', t: 'sel', o: IT_BKM, d: 'full' }, { k: 'frequency', l: 'التكرار', t: 'sel', o: IT_BKF, d: 'daily' }, { k: 'location', l: 'المكان', t: 'sel', o: IT_BKL, d: 'offsite' }, { k: 'retention_days', l: 'الاحتفاظ (يوم)', t: 'num', min: 1 },
          { k: 'rpo_hours', l: 'RPO (ساعة)', t: 'num', min: 0 }, { k: 'rto_hours', l: 'RTO (ساعة)', t: 'num', min: 0 }, { k: 'encrypted', l: 'مشفرة', t: 'bool' }, { k: 'offline_copy', l: 'نسخة غير متصلة', t: 'bool' }, { k: 'owner_emp', l: 'المسؤول', t: 'emp' },
          { k: 'last_backup_on', l: 'آخر نسخة', t: 'date' }, { k: 'test_every_days', l: 'اختبار الاسترجاع كل (يوم)', t: 'num', d: 90 }, { k: 'dr_plan', l: 'خطة التعافي', t: 'area', rows: 5, max: 8000, w: 1 }, { k: 'active', l: 'نشطة', t: 'bool', d: true }], b, ctx,
        { del: true, extra: r => r ? `<div class="wide"><button type="button" class="btn sm pri" id="bkt">${esc(tr('تسجيل اختبار استرجاع'))}</button> <span class="small">${esc(tr('آخر اختبار'))}: ${fdate(r.last_test_on)} ${r.last_test_result ? esc(tr(IT_BKR[r.last_test_result])) : ''}</span></div>` : '' });
        if (b) $('#bkt', d).onclick = () => { d.close(); dlg(tr('اختبار استرجاع'), `<div class="fg">${field('التاريخ', `<input type="date" name="on" value="${today()}" required>`)}${field('النتيجة', itSel('r', IT_BKR, 'pass'))}${field('مدة الاسترجاع (ساعة)', inp('h', '', 'type="number" min="0" step="0.25"'))}${field('ملاحظة', inp('n', '', 'maxlength="1000"'), 'wide')}</div>`,
          async f => { await db.rpc('it_backup_test', { p_backup: b.id, p_on: f.on, p_result: f.r, p_hours: f.h === '' ? null : +f.h, p_note: blank(f.n) }); }); }; },
      cols: [{ t: 'النظام', h: b => `<b>${esc(uN(b.name))}</b><div class="small muted">${esc(tr(IT_BKM[b.method]))} · ${esc(tr(IT_BKF[b.frequency]))} · ${esc(tr(IT_BKL[b.location]))}${b.encrypted ? ' · ' + esc(tr('مشفرة')) : ''}</div>` },
        { t: 'RPO / RTO', h: b => `<span class="num">${b.rpo_hours == null ? '—' : b.rpo_hours} / ${b.rto_hours == null ? '—' : b.rto_hours}</span>` }, { t: 'آخر نسخة', h: b => fdate(b.last_backup_on) },
        { t: 'آخر اختبار', h: b => fdate(b.last_test_on) + (b.last_test_result ? ` <span class="badge ${b.last_test_result === 'pass' ? 'ok' : 'bad'}">${esc(tr(IT_BKR[b.last_test_result]))}</span>` : '') + (due(b) ? ` <span class="badge wait">${esc(tr('حان الاختبار'))}</span>` : '')
          + (b.rto_hours != null && b.last_restore_hours > b.rto_hours ? ` <span class="badge bad">${esc(tr('تجاوز RTO'))}</span>` : '') }] });
  },
  // IT vendors: the supplier, its contracts and notice dates, its software, bills this year, ratings
  async vendors(box, ctx) {
    const [ov, vs, sup] = await Promise.all([db.rpc('it_vendor_overview', { p_company: S.cid }), db.get('it_vendors', { company_id: 'eq.' + S.cid, order: 'name' }), db.rpc('it_supplier_list', { p_company: S.cid }).catch(() => [])]);
    const view = o => { const v = o ? vs.find(x => x.id === o.id) : null;
      const d = itEdit('it_vendors', 'مورد تقنية', [{ k: 'name', l: 'الاسم', req: 1 }, { k: 'party_id', l: 'المورد في الحسابات', t: 'sel', blank: 1, o: sup.map(s => [s.id, s.name]) }, { k: 'category', l: 'الفئة', t: 'sel', o: IT_VCAT, d: 'services' },
          { k: 'account_manager', l: 'مدير الحساب', max: 120 }, { k: 'support_email', l: 'بريد الدعم', max: 200, ltr: 1 }, { k: 'support_phone', l: 'هاتف الدعم', max: 40, ltr: 1 },
          { k: 'sla_response_hours', l: 'زمن الاستجابة المتفق (ساعة)', t: 'num', min: 0 }, { k: 'sla_resolution_hours', l: 'زمن الحل المتفق (ساعة)', t: 'num', min: 0 }, { k: 'notes', l: 'ملاحظات', max: 1000, w: 1 }, { k: 'active', l: 'نشط', t: 'bool', d: true }], v, ctx,
        { del: true, files: true, extra: () => (o ? `<div class="wide"><h3>${esc(tr('العقود'))}</h3>${o.contracts.map(c => `<div class="small">${esc(c.no || '')} ${esc(uT(c.title))} · ${esc(tr('ينتهي'))} ${fdate(c.end)} · ${esc(tr('آخر موعد للإشعار'))} ${fdate(c.notice)}${c.auto_renew ? ' · ' + esc(tr('يتجدد تلقائيا')) : ''} · ${money(c.value)}</div>`).join('') || `<p class="muted small">${esc(tr('العقود تُسجّل في «العقود» على نفس المورد'))}</p>`}
            <h3>${esc(tr('تقييم الأداء'))}</h3><div class="row" style="gap:6px;flex-wrap:wrap"><input id="vp" placeholder="${esc(tr('الفترة، مثل 2026-Q4'))}" maxlength="40" style="max-width:160px">${['vq', 'vd', 'vs'].map((k, i) => `<label class="small">${esc(tr(['الجودة', 'الالتزام بالمواعيد', 'الدعم'][i]))} <select id="${k}">${[5, 4, 3, 2, 1].map(n => opt(n, n)).join('')}</select></label>`).join('')}<button type="button" class="btn sm" id="vadd">${esc(tr('إضافة تقييم'))}</button></div></div>` : '') + itFilesBox() });
      const ad = $('#vadd', d); if (ad) ad.onclick = async () => { try { await db.ins('it_vendor_reviews', { vendor_id: o.id, company_id: S.cid, period: $('#vp', d).value.trim() || today().slice(0, 7), quality: +$('#vq', d).value, delivery: +$('#vd', d).value, support: +$('#vs', d).value }); toast(tr('تم الحفظ')); d.close(); route(); } catch (e) { toast(e.message); } }; };
    itCard(box, { title: 'موردو التقنية', rows: ov, add: '+ مورد', onRow: view, empty: 'لا يوجد موردون',
      note: 'اربط كل مورد تقنية بالمورد في الحسابات، فتظهر عقوده من «العقود» بآخر موعد لإشعار عدم التجديد، وفواتيره هذه السنة، وبرامجه، وتقييم أدائه.',
      cols: [{ t: 'المورد', h: v => `<b>${esc(uN(v.name))}</b><div class="small muted">${esc(tr(IT_VCAT[v.category]))}${v.party ? ' · ' + esc(uT(v.party)) : ''}</div>` }, { t: 'العقود', r: 1, h: v => v.contracts.length },
        { t: 'أقرب إشعار', h: v => { const n = v.contracts.filter(c => c.notice && c.end >= today()).map(c => c.notice).sort()[0]; return n ? fdate(n) + (n <= addDays(today(), 30) ? ` <span class="badge wait">${esc(tr('قريب'))}</span>` : '') : '—'; } },
        { t: 'البرامج', r: 1, h: v => v.software }, { t: 'فواتير هذه السنة', r: 1, h: v => money(v.bills_year) }, { t: 'التقييم', r: 1, h: v => v.rating == null ? '—' : `${v.rating} / 5` }] });
  },
  // IT budget vs plan vs the books; cost shown back per department
  async budget(box) {
    const qp = new URLSearchParams(location.hash.split('?')[1] || ''), y = +(qp.get('y') || today().slice(0, 4));
    const [x, bs] = await Promise.all([db.rpc('it_spend', { p_company: S.cid, p_year: y }), db.get('it_budgets', { company_id: 'eq.' + S.cid, year: 'eq.' + y })]);
    const rows = Object.keys(IT_BCAT).map(k => ({ k, b: +(x.budget[k] || 0), p: +(x.plan[k] || 0) })), tb = rows.reduce((s, r) => s + r.b, 0), tp = rows.reduce((s, r) => s + r.p, 0);
    box.innerHTML = `<div class="row" style="gap:6px;margin-bottom:10px">${[y - 1, y, y + 1].map(v => `<a class="btn sm ${v === y ? 'pri' : ''}" href="#/it?t=budget&y=${v}">${v}</a>`).join('')}</div>
      <div class="grid" style="margin-bottom:14px">${[['الميزانية', money(tb)], ['المخطط من السجلات', money(tp)], ['المسجل في الحسابات لموردي التقنية', money(x.books)], ['لكل موظف', x.employees ? money(tp / x.employees) : '—']].map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${v}</div></div>`).join('')}</div>`;
    const c = itCard(box, { title: tr('ميزانية التقنية') + ' ' + y, rows, note: 'المخطط من السجلات: الاشتراكات النشطة سنويا، والأجهزة المشتراة في السنة، وتكلفة الصيانة، وعقود موردي التقنية. المسجل في الحسابات: فواتير الشراء من موردي التقنية المربوطين.',
      cols: [{ t: 'البند', h: r => esc(tr(IT_BCAT[r.k])) }, { t: 'الميزانية', r: 1, h: r => `<input type="number" min="0" step="0.01" data-bud="${r.k}" value="${r.b || ''}" style="width:130px" aria-label="${esc(tr(IT_BCAT[r.k]))}">` },
        { t: 'المخطط', r: 1, h: r => money(r.p) }, { t: 'الفرق', r: 1, h: r => r.b ? `<span class="${r.p > r.b ? 'bad' : 'ok'}">${money(r.b - r.p)}</span>` : '—' }], head: `<button class="btn pri" id="itbs">${esc(tr('حفظ الميزانية'))}</button>` });
    $('#itbs', c).onclick = async () => { try { for (const i of $$('[data-bud]', c)) { const k = i.dataset.bud, v = i.value === '' ? null : +i.value, ex = bs.find(b => b.category === k);
        if (ex && v == null) await db.del('it_budgets', { id: 'eq.' + ex.id }); else if (ex) await db.upd('it_budgets', { id: 'eq.' + ex.id }, { amount: v }); else if (v != null) await db.ins('it_budgets', { company_id: S.cid, year: y, category: k, amount: v }); }
      toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } };
    itCard(box, { title: 'تكلفة التقنية حسب الإدارة', rows: x.by_dept, empty: 'لا توجد بيانات', note: 'التراخيص المسندة لموظفي كل إدارة بتكلفتها السنوية، والأجهزة التي بحوزتهم موزعة على عمر الاستبدال.',
      cols: [{ t: 'الإدارة', h: r => esc(uN(r.dept)) }, { t: 'الموظفون', r: 1, h: r => r.people }, { t: 'التراخيص', r: 1, h: r => money(r.software) }, { t: 'الأجهزة', r: 1, h: r => money(r.hardware) }, { t: 'الإجمالي', r: 1, h: r => `<b>${money(r.total)}</b>` }] });
  },
};

// the bell (core.js calls it): pages for the person on call, escalations, reviews waiting, a solution to rate, major incidents
async function itNotifs(add, safe) {
  if (typeof tierOn === 'function' && !tierOn('numow')) return;
  // 0340: the device-compliance data is older than the company's limit (IT team only)
  if (has('owner', 'admin', 'itadmin') || S.itTeam) { const f = await safe(db.rpc('it_endpoint_freshness', { p_company: S.cid })); if (f && f.late) add(tr('بيانات امتثال الأجهزة قديمة: استورد تقرير أداة إدارة الأجهزة'), '#/it?t=endpoints'); }
  const x = await safe(db.rpc('it_my_alerts', { p_company: S.cid }));
  if (!x || !x.pages) return;
  x.pages.forEach(p => add(tr('استدعاء مناوبة') + ': ' + p.no + ' · ' + p.subject, '#/myit', { hot: 1, at: p.at }));
  (x.majors || []).forEach(m => add(tr('عطل عام') + ': ' + m.title, '#/myit', { hot: 1, at: m.at }));
  if (x.escalations) add(x.escalations + ' ' + tr('طلبات دعم صُعّدت إليك'), '#/it?t=tickets', { hot: 1 });
  if (x.reviews) add(x.reviews + ' ' + tr('صلاحيات بانتظار مراجعتك'), '#/myit', { hot: 1 });
  if (x.rate) add(x.rate + ' ' + tr('طلبات دعم حُلّت بانتظار تقييمك'), '#/myit');
}

/* ===== 0303: phishing drills as everyone sees them — the notice in the bell, and the page its link opens ===== */
async function phishNotifs(add, safe) {
  if (!S.cid) return;
  const r = await safe(db.rpc('phish_mine', { p_company: S.cid })) || [];
  r.forEach(x => add(x.lure, '#/ph/' + x.token, { at: x.at }));   // looks like any notice on purpose (not translated)
}
VIEWS['#/phish'] = async page => { location.hash = '#/it?t=phish'; };
VIEWS['#/ph'] = async (page, arg) => {
  const tok = String(arg || '').split('?')[0];
  if (!/^[0-9a-f-]{36}$/i.test(tok)) { page.innerHTML = `<div class="note">${esc(tr('الرابط غير صالح'))}</div>`; return; }
  const mine = await db.rpc('phish_mine', { p_company: S.cid }).catch(() => []), x = (mine || []).find(m => m.token === tok);
  const done = (r) => { page.innerHTML = `<div class="card" style="max-width:640px;margin:20px auto">
      ${r.reported ? `<h1>${esc(tr('أحسنت!'))}</h1><p>${esc(tr('كان هذا تمرين توعية من إدارة التقنية، وتصرفك هو الصحيح: الإبلاغ عن الرسالة المشبوهة دون فتح رابطها.'))}</p>`
        : `<h1>${esc(tr('كان هذا تمرين توعية'))}</h1><p>${esc(tr('كان هذا تمرين توعية من إدارة التقنية، ولم يحدث أي ضرر. في المرة القادمة تحقق من الرسالة قبل فتح رابطها، وأبلغ عنها إن بدت مريبة.'))}</p>`}
      ${r.lesson ? `<div class="note" style="white-space:pre-wrap">${esc(uT(r.lesson))}</div>` : ''}<p><a class="btn" href="#/home">${esc(tr('العودة للرئيسية'))}</a></p></div>`; };
  if (!x) { page.innerHTML = `<div class="note">${esc(tr('انتهى هذا الإشعار'))}</div>`; return; }   // already acted on, or the drill ended
  page.innerHTML = `<div class="card" style="max-width:640px;margin:20px auto"><p style="font-size:17px" data-nt>${esc(x.lure)}</p>
    <div class="row" style="gap:8px;flex-wrap:wrap"><button class="btn pri" id="phgo">${esc(tr('فتح الرابط'))}</button><button class="btn" id="phrep">${esc(tr('إبلاغ: رسالة مشبوهة'))}</button></div></div>`;
  const act = rep => async () => { try { done(await db.rpc('phish_act', { p_token: tok, p_report: rep })); } catch (e) { toast(e.message); } };
  $('#phgo', page).onclick = act(false); $('#phrep', page).onclick = act(true);
};

/* «زائدة» 2026-12-22: the conflicts between Waad's own roles and permissions (sod_conflicts, owner and admin): in «الأنظمة وفصل المهام»
   with IT on, else on #/sod (fingaps.js). Accepting a risk records the compensating control. */
async function sodCard(box, inIt) {
  const x = await db.rpc('sod_conflicts', { p_company: S.cid });
  box.innerHTML = `${inIt ? `<h2>${esc(tr('تعارض الصلاحيات داخل وعد'))}</h2>` : ''}<div class="muted small">${esc(tr('من يجمع صلاحيتين يجب فصلهما، كإعداد القيد وترحيله، أو البيع والإلغاء. أزل إحدى الصلاحيتين من صفحة الصلاحيات، أو سجّل الضابط البديل إذا قبلت المخاطرة.'))}</div>
    ${tbl([{ t: 'المستخدم', h: r => esc(uN(r.name) || r.email || '') + `<div class="small muted" dir="ltr">${esc(r.email || '')}</div>` }, { t: 'الدور', h: r => esc(tr(ROLES[r.role] || r.role)) }, { t: 'التعارض', h: r => esc(tr(r.label)) },
      { t: 'الضابط البديل', h: r => r.accepted ? `<span class="badge ok">${esc(tr('مقبول'))}</span> <span class="small">${esc(r.accepted)}</span>` : `<button class="btn sm" data-sa="${r.user}:${r.rule}">${esc(tr('قبول المخاطرة'))}</button>` }], x.rows, { empty: 'لا توجد تعارضات' })}
    <p class="small muted">${esc(tr('المالك والمدير العام يملكان كل الصلاحيات بطبيعة دورهما'))}: ${x.full.map(u => esc(u.email || '')).join('، ')}${inIt ? ` · <a href="#/permissions">${esc(tr('الصلاحيات'))}</a>` : ''}</p>`;
  $$('[data-sa]', box).forEach(b => b.onclick = () => { const [u, r] = b.dataset.sa.split(':');
    modal(tr('قبول المخاطرة'), field('الضابط البديل (مثلا: يراجع المالك القيود شهريا)', '<textarea name="n" rows="2" required></textarea>', 'wide'), { onOk: async f => { await db.rpc('sod_accept', { p_company: S.cid, p_user: u, p_rule: r, p_note: f.n }); route(); } }); });
}
