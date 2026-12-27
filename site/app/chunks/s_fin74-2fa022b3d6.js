void 's';
async function f74OffList(el) {
if (!f74OffCan()) return;
const xs = await db.rpc('pos_offline_review', { p_company: S.cid }); if (!xs.length || !el.isConnected) return;
el.insertAdjacentHTML('beforeend', `<div class="card" id="ofrv"><h2>${esc(tr('مبيعات دون اتصال تنتظر المراجعة'))} <span class="badge wait num">${xs.length}</span></h2>${xs.map(f74OffRow).join('<hr>')}</div>`); f74OffBind($('#ofrv', el));
}
async function f74Petty(d, c) {
const vr = n0(c.vat) ? await db.get('vat_returns', Object.assign(C(), { period_from: 'lte.' + c.date, period_to: 'gte.' + c.date, select: 'id', limit: 1 })).catch(() => []) : [], bk = (S.company || {}).books_closed_through;
if (!$('#pcv', d) || !(vr.length || (bk && c.date <= bk))) return;
$('#pcv', d).innerHTML = `<div class="note small">${esc(tr(vr.length ? 'قُدّم الإقرار الضريبي لشهر هذه التسوية: عند الاعتماد يُسجّل قيدها بتاريخ اليوم وتُخصم ضريبتها في الإقرار الحالي (اللائحة التنفيذية، م49/8). ويبقى تاريخ المستندات كما هو.' : 'شهر هذه التسوية مقفل في الدفاتر: عند الاعتماد يُسجّل قيدها بتاريخ اليوم. ويبقى تاريخ المستندات كما هو.'))}</div>`;
}
const F74_AV = { std: 'خاضع بنسبة 15%: أجهزة وأثاث ومعدات، وسيارة للعمل فقط', restricted: 'سيارة متاحة للاستخدام الشخصي لم تُخصم ضريبة شرائها: خارج الضريبة', estate: 'عقار: معفى من ضريبة القيمة المضافة', export: 'يُشحن للمشتري خارج المملكة: تصدير بنسبة صفر' };
async function f74AssetBox() {
const ps = vatReg() ? await db.get('parties', Object.assign(C(), { kind: 'eq.customer', active: 'is.true', order: 'name', select: 'id,name,country' })) : [];
return { html: !vatReg() ? '' : `<div id="avx" class="wide" hidden><div class="fg">${field('هل البيع خاضع لضريبة القيمة المضافة؟', `<select name="vk" id="avk"><option value="">${esc(tr('اختر'))}</option>${Object.keys(F74_AV).map(k => opt(k, tr(F74_AV[k]))).join('')}</select>`, 'wide')}
      <div id="avp" hidden>${field('المشتري (تصدر له فاتورة ضريبية)', `<select name="vp">${partyOpts(ps)}</select>`)}</div><div id="avc" hidden>${field('بلد الوصول (حرفان مثل AE)', inp('vc', '', 'dir="ltr" maxlength="2"'))}</div><div id="avr" hidden class="wide">${field('ما يثبت أنها متاحة للاستخدام الشخصي ولم تُخصم ضريبتها', inp('vr', '', 'maxlength="300"'))}</div></div>
      <p class="small" id="avt"></p><p class="muted small">${esc(tr('بيع أصل استُعمل في النشاط توريد خاضع للضريبة ولو اشتُري دون ضريبة. والسيارة المقيدة وحدها لا ضريبة على بيعها (دليل الأصول الرأسمالية، واللائحة التنفيذية م50). إن لم تكن متأكدا فاسأل محاسبك.'))}</p></div>`,
bind: (d, amt, book) => { if (!$('#avk', d)) return; const a = $(`[name=${amt}]`, d), sync = () => { const v = n0(a.value), k = $('#avk', d).value; $('#avx', d).hidden = !(v > 0); $('#avp', d).hidden = !['std', 'estate', 'export'].includes(k); $('#avc', d).hidden = k !== 'export'; $('#avr', d).hidden = k !== 'restricted';
const x = F74.asset(k, v, book); $('#avt', d).innerHTML = k ? `${esc(tr('الضريبة'))} <b class="num">${money(x.vat)}</b> · ${esc(tr('المبلغ مع الضريبة'))} <b class="num">${money(x.total)}</b>${book == null ? '' : ` · ${esc(tr(x.gain < 0 ? 'خسارة' : 'ربح'))} <b class="num">${money(Math.abs(x.gain))}</b>`}` : ''; };
a.addEventListener('input', sync); $('#avk', d).onchange = sync; sync(); },

save: async (id, date, pct, amount, acc, f) => { if (!(amount > 0)) return pct >= 100 ? db.rpc('asset_dispose', { p_id: id, p_date: date, p_amount: 0, p_account: acc }) : db.rpc('asset_partial_dispose', { p_id: id, p_date: date, p_pct: pct, p_amount: 0, p_account: acc });
if (vatReg() && !f.vk) throw new Error('حدّد هل بيع هذا الأصل خاضع لضريبة القيمة المضافة');
if (vatReg() && f.vk !== 'restricted' && !f.vp) throw new Error('اختر المشتري من العملاء: للبيع فاتورة باسمه');
if (f.vk === 'export' && blank(f.vc) && !F74.abroad(f.vc)) throw new Error('بلد وصول التصدير حرفان لدولة خارج المملكة مثل AE');
return db.rpc('asset_sell', { p_id: id, p_date: date, p_pct: pct, p: { amount, account: acc, vat: f.vk || null, party: f.vp || null, export_to: blank(f.vc), reason: blank(f.vr) } }); } };
}
async function f74Matched(page, code, m) {
const mon = /^\d{4}-\d{2}$/.test(m || '') ? m : '', flt = Object.assign(C(), { account_code: 'eq.' + code, status: 'eq.matched', order: 'day.desc,id', limit: 50 });
if (mon) { const n = new Date(Date.UTC(+mon.slice(0, 4), +mon.slice(5, 7), 0)).toISOString().slice(0, 10); flt.and = `(day.gte.${mon}-01,day.lte.${n})`; }
const xs = await db.get('bank_lines', flt); if (!page.isConnected || (!xs.length && !mon)) return;
const jl = x => [x.journal_line_id].concat(x.jl_more || []).filter(Boolean), ids = xs.flatMap(jl);
const ls = ids.length ? await db.get('journal_lines', { id: 'in.(' + ids.join(',') + ')', select: 'id,entry_id,debit,credit' }) : [], lm = {}; ls.forEach(l => lm[l.id] = l);
const eids = [...new Set(ls.map(l => l.entry_id))], es = eids.length ? await db.get('journal_entries', { id: 'in.(' + eids.join(',') + ')', select: 'id,no,date,memo,source,source_id' }) : [], em = {}; es.forEach(e => em[e.id] = e);
const ent = x => [...new Set(jl(x).map(i => (lm[i] || {}).entry_id))].map(i => em[i]).filter(Boolean);
if (!page.isConnected) return;
page.insertAdjacentHTML('beforeend', `<div class="card" id="bmd"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap"><h2 style="margin:0">${esc(tr('حركات مطابقة'))} <span class="num">${xs.length}</span></h2><label class="row small" style="gap:6px;margin:0">${esc(tr('الشهر'))} <input type="month" id="bmo" value="${esc(mon)}" style="width:auto"></label></div>
      ${tbl([{ t: 'تاريخ البنك', h: r => fdate(r.day) }, { t: 'وصف البنك', h: r => esc(uT(r.description) || r.ref || '') }, { t: 'المبلغ', r: 1, h: r => `<span class="${n0(r.amount) < 0 ? 'bad' : ''}">${money(r.amount)}</span>` },
{ t: 'القيد في الدفاتر', h: r => ent(r).map(e => `<div><span class="num">${esc(e.no)}</span> · ${esc(uN(e.memo) || '')}</div>`).join('') }, { t: '', h: r => `<button type="button" class="btn sm" data-bun="${r.id}">${esc(tr('التراجع عن المطابقة'))}</button>` }], xs, { empty: 'لا حركات مطابقة في هذا الشهر' })}
      ${xs.length === 50 ? `<p class="small muted">${esc(tr('تظهر أحدث 50 حركة: اختر الشهر لترى غيرها.'))}</p>` : ''}</div>`);
$('#bmo', page).onchange = e => location.hash = '#/bankmatch?a=' + code + (e.target.value ? '&m=' + e.target.value : '');
$$('[data-bun]', page).forEach(b => b.onclick = () => busy(b, async () => { try {
const x = xs.find(r => r.id === b.dataset.bun), stop = t => { modal(tr('لا يمكن التراجع عن المطابقة'), `<p>${esc(tr(t))}</p>`); };

const cl = await db.get('bank_cleared', { company_id: 'eq.' + S.cid, line_id: 'in.(' + jl(x).join(',') + ')', select: 'recon_id' });
if (cl.length && (await db.get('bank_recons', { id: 'in.(' + [...new Set(cl.map(c => c.recon_id))].join(',') + ')', status: 'eq.done', select: 'id', limit: 1 })).length)
return stop('هذه الحركة داخل تسوية بنكية مكتملة. إن كان القيد نفسه خطأ فاعكسه من القيود اليومية، ويظهر القيد وعكسه في التسوية التالية.');
const fee = ent(x).find(e => e.source === 'bank' && e.source_id === x.id), fl = fee && ls.find(l => l.entry_id === fee.id && jl(x).includes(l.id));
if (fee && !can('jepost')) return stop('سُجّل مع هذه المطابقة قيد للفرق، ويعكسه من يملك صلاحية ترحيل القيود.');
const bk = (S.company || {}).books_closed_through, lk = fee ? await db.get('module_locks', { company_id: 'eq.' + S.cid, module: 'eq.bank', through: 'gte.' + x.day, select: 'module', limit: 1 }).catch(() => []) : [];
const shut = (bk && x.day <= bk) || lk.length;
modal(tr('التراجع عن المطابقة'), `<p>${fdate(x.day)} · ${esc(uT(x.description) || x.ref || '')} · <b class="num">${money(x.amount)}</b></p><p>${esc(tr('تعود الحركة مفتوحة لتطابقها بالقيد الصحيح، ولا تتغير القيود التي طوبقت بها.'))}</p>
        ${fee ? `<p>${esc(tr('ويُعكس قيد الفرق الذي سُجّل مع المطابقة'))} <span class="num">${esc(fee.no)}</span>${fl ? ` (<b class="num">${money(Math.abs(n0(fl.debit) - n0(fl.credit)))}</b>)` : ''} ${esc(tr('مرة واحدة.'))}</p>` : ''}
        ${fee && shut ? `<p class="note small" id="bus">${esc(tr('فترة هذه الحركة مقفلة، فيُسجّل قيد العكس بتاريخ اليوم.'))}</p>` : ''}`,
{ ok: 'التراجع عن المطابقة', onOk: async () => { await db.rpc('bank_unmatch', { p_line: x.id }); toast(tr('عادت الحركة مفتوحة')); route(); } });
} catch (e) { toast(e.message); } }));
}
async function f74Many(r, acc) {
const bk = await db.rpc('bank_open_book', { p_line: r.line_id });
if (!bk.length) return toast(tr('لا قيود غير مطابقة على هذا الحساب خلال 30 يوما'));
const d = modal(tr('مطابقة بأكثر من قيد'), `<p>${fdate(r.day)} · ${esc(uT(r.description) || '')} · <b class="num">${money(r.amount)}</b></p><input type="search" id="bqs" placeholder="${esc(tr('ابحث برقم القيد أو البيان أو المبلغ'))}" aria-label="${esc(tr('بحث'))}">
      <div class="tw" style="max-height:300px;overflow:auto;margin-top:8px"><table><thead><tr><th></th><th>${esc(tr('التاريخ'))}</th><th>${esc(tr('القيد'))}</th><th class="r">${esc(tr('المبلغ'))}</th></tr></thead><tbody>${bk.map(b => `<tr data-t="${esc((b.no + ' ' + (b.memo || '') + ' ' + b.amount).toLowerCase())}"><td><input type="checkbox" data-bk="${b.jl}" data-v="${b.amount}" style="width:auto" aria-label="${esc(b.no)}"></td><td>${fdate(b.date)}</td><td><span class="num">${esc(b.no)}</span><div class="small muted" data-nt>${esc(b.memo || '')}</div></td><td class="r num">${money(b.amount)}</td></tr>`).join('')}</tbody></table></div>
      <p>${esc(tr('الفرق'))}: <b class="num" id="bqd"></b></p><div class="fg" id="bqr">${field('حساب الفرق (مثل عمولة البنك)', `<select name="a"><option value="">${esc(tr('اختر'))}</option>${accOpts(acc, a => a.type === 'exp' || a.type === 'rev')}</select>`)}${field('البيان', inp('m', tr('عمولة بنكية'), 'maxlength="200"'))}</div>`,
{ wide: true, ok: 'مطابقة', onOk: async f => { const ids = $$('[data-bk]:checked', d).map(c => +c.dataset.bk); if (!ids.length) throw new Error('اختر قيدا واحدا على الأقل');
await db.rpc('bank_match_many', { p_line: r.line_id, p_jls: ids, p_rest: diff() ? blank(f.a) : null, p_memo: blank(f.m) }); toast(tr('طوبقت')); route(); } });
const diff = () => F74.rest(r.amount, $$('[data-bk]:checked', d).map(c => c.dataset.v)), sync = () => { const x = diff(); $('#bqd', d).textContent = money(x); $('#bqr', d).hidden = !x || !can('jepost'); };
d.addEventListener('change', e => { if (e.target.matches('[data-bk]')) sync(); }); sync();
$('#bqs', d).oninput = e => { const q = e.target.value.trim().toLowerCase(); $$('tr[data-t]', d).forEach(t => { t.hidden = !!q && !t.dataset.t.includes(q); }); };
}
