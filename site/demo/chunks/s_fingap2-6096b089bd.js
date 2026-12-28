void 's';
async function zatcaXmlSave(docId, no) {
const [z] = await db.get('zatca_docs', { doc_id: 'eq.' + docId, select: 'xml' });
if (!z || !z.xml) throw new Error(tr('لا يوجد ملف XML محفوظ لهذا المستند بعد'));
anSave(new Blob([z.xml], { type: 'application/xml' }), String(no).replace(/[^\w-]+/g, '_') + '.xml');
}
async function acctMeta(a) {
const m = await db.rpc('fs_map', { p_company: S.cid }).catch(() => ({ lines: [] }));
const lines = m.lines.filter(l => l.stmt === (['rev', 'exp'].includes(a.type) ? 'is' : 'bs'));
modal(tr('إعدادات الحساب') + ' ' + a.code, `<div class="fg">${field('اسم الحساب', inp('an', a.name || '', 'required maxlength="120"'), 'wide')}${enF('an_en', a.name_en || '')}
      ${field('بند القوائم المالية', `<select name="fs"><option value="">${esc(tr('حسب رقم الحساب (افتراضي)'))}</option>${lines.map(l => opt(l.code, (LANG === 'en' && l.name_en) || uN(l.name), a.fs_line)).join('')}</select>`, 'wide')}
      ${['asset', 'liab'].includes(a.type) ? field('عملة الحساب (فارغ = عملة الدفاتر)', inp('cur', a.currency || '', 'dir="ltr" maxlength="3" placeholder="USD"')) : ''}
      <label class="row"><input type="checkbox" name="control"${a.control ? ' checked' : ''}> ${esc(tr('حساب رقابة: لا يُقيد عليه يدويا، رصيده من مستنداته'))}</label>
      <label class="row"><input type="checkbox" name="nm"${a.no_manual ? ' checked' : ''}> ${esc(tr('ممنوع القيد اليدوي'))}</label>
      <label class="row"><input type="checkbox" name="inactive"${a.inactive ? ' checked' : ''}> ${esc(tr('موقوف (لا يقبل قيودا جديدة)'))}</label></div>`, {
onOk: async f => { const meta = { control: !!f.control, no_manual: !!f.nm, inactive: !!f.inactive, fs_line: f.fs || null };

if ((f.an || '').trim() !== (a.name || '') || (f.an_en || '').trim() !== (a.name_en || '')) await db.rpc('account_rename', { p_company: S.cid, p_code: a.code, p_name: (f.an || '').trim(), p_name_en: blank((f.an_en || '').trim()) });
if (['asset', 'liab'].includes(a.type)) meta.currency = (f.cur || '').trim().toUpperCase() || null;
await db.rpc('account_meta_set', { p_company: S.cid, p_code: a.code, p_meta: meta }); cache.acc = null; toast(tr('تم الحفظ')); route(); } });
}
async function rpTrial(rb, { from, to, br, cc, lv }) {
const x = await db.rpc('trial_balance_full', { p_company: S.cid, p_from: from, p_to: to, p_branch: br || null, p_cc: cc || null, p_level: lv ? +lv : null }), rows = x.rows;
const t = k => r2(rows.reduce((a, r) => a + n0(r[k]), 0)), m = v => n0(v) ? money(v) : '', bal = Math.abs(t('cdr') - t('ccr')) < 0.01;
rb.innerHTML = tbl([{ t: 'الرمز', h: r => `<span class="num">${esc(r.code)}</span>` }, { t: 'الحساب', h: r => esc((LANG === 'en' && r.name_en) || uN(r.name)) },
{ t: 'افتتاحي مدين', r: 1, h: r => m(r.odr) }, { t: 'افتتاحي دائن', r: 1, h: r => m(r.ocr) }, { t: 'حركة مدين', r: 1, h: r => m(r.dr) }, { t: 'حركة دائن', r: 1, h: r => m(r.cr) }, { t: 'ختامي مدين', r: 1, h: r => m(r.cdr) }, { t: 'ختامي دائن', r: 1, h: r => m(r.ccr) }], rows,
{ empty: 'لا توجد حركات', foot: `<td colspan="2">الإجمالي ${bal ? '<span class="badge ok">متوازن</span>' : '<span class="badge bad">غير متوازن</span>'}</td>${['odr', 'ocr', 'dr', 'cr', 'cdr', 'ccr'].map(k => `<td class="r num">${money(t(k))}</td>`).join('')}` })
+ (cc ? `<p class="small muted">${esc(tr('ميزان مركز التكلفة يشمل سطور القيود الموسومة به فقط، فلا يلزم أن يتوازن.'))}</p>` : '');
return x;
}
async function rpLedger(rb, p) {
const PG = 1000, x = await db.rpc('general_ledger', { p_company: S.cid, p, p_offset: 0, p_limit: PG }), am = {}; x.accounts.forEach(a => am[a.code] = a);
let rows = x.rows; const one = x.accounts.length === 1, nm = c => (am[c] ? (LANG === 'en' && am[c].name_en) || uN(am[c].name) : '');
const more = async all => { do { const r = await db.rpc('general_ledger', { p_company: S.cid, p, p_offset: rows.length, p_limit: 5000 }); if (!r.rows.length) break; rows = rows.concat(r.rows); } while (all && rows.length < x.total); draw(); };
const draw = () => {
rb.innerHTML = (one ? `<div class="card" style="padding:10px"><b><span class="num">${esc(x.accounts[0].code)}</span> ${esc(nm(x.accounts[0].code))}</b> · ${esc(tr('رصيد أول المدة'))} <b class="num">${money(x.accounts[0].open)}</b> · ${esc(tr('مدين'))} <span class="num">${money(x.accounts[0].debit)}</span> · ${esc(tr('دائن'))} <span class="num">${money(x.accounts[0].credit)}</span> · ${esc(tr('رصيد آخر المدة'))} <b class="num">${money(x.accounts[0].close)}</b></div>`
: x.accounts.length ? `<h2>${esc(tr('ملخص الحسابات'))}</h2>` + tbl([{ t: 'الحساب', h: a => `<span class="num">${esc(a.code)}</span> ${esc(nm(a.code))}` }, { t: 'رصيد أول المدة', r: 1, h: a => money(a.open) }, { t: 'مدين', r: 1, h: a => money(a.debit) }, { t: 'دائن', r: 1, h: a => money(a.credit) }, { t: 'رصيد آخر المدة', r: 1, h: a => money(a.close) }], x.accounts,
{ foot: `<td>${esc(tr('الإجمالي'))}</td><td></td><td class="r num">${money(x.accounts.reduce((s, a) => s + n0(a.debit), 0))}</td><td class="r num">${money(x.accounts.reduce((s, a) => s + n0(a.credit), 0))}</td><td></td>` }) + `<h2>${esc(tr('الحركات'))}</h2>` : '')
+ tbl([...(one ? [] : [{ t: 'الحساب', h: r => `<span class="num">${esc(r.code)}</span> ${esc(nm(r.code))}` }]), { t: 'التاريخ', h: r => fdate(r.date) }, { t: 'القيد', h: r => `<a class="num" href="#/journal?no=${encodeURIComponent(r.no)}">${esc(r.no)}</a>` }, { t: 'البيان', h: r => esc(uN(r.memo) || '') },
{ t: 'مدين', r: 1, h: r => n0(r.debit) ? money(r.debit) : '' }, { t: 'دائن', r: 1, h: r => n0(r.credit) ? money(r.credit) : '' }, { t: 'الرصيد', r: 1, h: r => money(r.balance) }], rows, { empty: 'لا توجد حركات' })
+ (rows.length < x.total ? `<p class="row small" style="gap:8px;align-items:center"><span class="muted">${esc(tr('المعروض'))} <span class="num">${rows.length.toLocaleString('en')}</span> ${esc(tr('من'))} <span class="num">${n0(x.total).toLocaleString('en')}</span></span><button type="button" class="btn sm" data-glm>${esc(tr('عرض المزيد'))}</button><button type="button" class="btn sm" data-gla>${esc(tr('عرض الكل'))}</button></p>` : '');
if ($('[data-glm]', rb)) { $('[data-glm]', rb).onclick = e => busy(e.target, () => more(false)); $('[data-gla]', rb).onclick = e => busy(e.target, () => more(true)); }
};
draw();
return { loadAll: () => rows.length < x.total ? more(true) : null };
}
async function rpAging(rb, kind, to, g) {
const x = await db.rpc('aging_more', { p_company: S.cid, p_kind: kind, p_as_of: to, p_group: g }), bk = x.buckets, rows = x.rows, sales = kind === 'sales';
const lab = bk.map((b, i) => (i ? bk[i - 1] + 1 : 1) + '–' + b).concat('+' + bk[bk.length - 1]), s = f => r2(rows.reduce((a, r) => a + n0(f(r)), 0));
rb.innerHTML = tbl([{ t: g === 'rep' ? 'المندوب' : g === 'branch' ? 'الفرع' : sales ? 'العميل' : 'المورد', h: r => `<span data-nt>${esc((LANG === 'en' && r.name_en) || r.name || tr(g === 'rep' ? 'بلا مندوب' : 'بلا فرع'))}</span>` }, { t: 'غير مستحق', r: 1, h: r => money(r.not_due) },
...lab.map((l, i) => ({ t: l, r: 1, h: r => money(r.amounts[i]) })), { t: 'دفعات غير مخصصة', r: 1, h: r => money(r.unallocated) }, { t: 'الصافي', r: 1, h: r => '<b>' + money(r.net) + '</b>' }], rows,
{ empty: 'لا توجد أرصدة مفتوحة', foot: `<td>${esc(tr('الإجمالي'))}</td><td class="r num">${money(s(r => r.not_due))}</td>${lab.map((l, i) => `<td class="r num">${money(s(r => r.amounts[i]))}</td>`).join('')}<td class="r num">${money(s(r => r.unallocated))}</td><td class="r num"><b>${money(s(r => r.net))}</b></td>` })
+ (has('owner', 'admin', 'finance') ? `<div class="row small" style="gap:6px;margin-top:8px;flex-wrap:wrap;align-items:center"><label style="margin:0">${esc(tr('الشرائح بالأيام'))}</label><input id="agb" dir="ltr" value="${bk.join(',')}" style="max-width:220px"><button type="button" class="btn sm" id="agbs">${esc(tr('حفظ الشرائح'))}</button></div>` : '');
if ($('#agbs', rb)) $('#agbs', rb).onclick = () => busy($('#agbs', rb), async () => { try { await db.rpc('aging_buckets_set', { p_company: S.cid, p_buckets: $('#agb', rb).value.split(/[,،\s]+/).filter(Boolean).map(Number) }); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } });
}
