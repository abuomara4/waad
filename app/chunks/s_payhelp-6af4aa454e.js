void 's';
const phCounts = c => [['error', 'أخطاء'], ['check', 'للتأكد'], ['done', 'تأكدتم منها']].filter(([k]) => c[k] || (k === 'error' && !c.check && !c.done)).map(([k, t]) => `${esc(tr(t))}: <b class="num${k === 'error' && c[k] ? ' bad' : ''}">${c[k]}</b>`).join(' · ');
const phLink = (run, t = 'فتح المساعد') => `<a href="#/payhelp?run=${esc(run)}" data-ia="dlgx">${esc(tr(t))}</a>`;
async function phCard(page, run, openLine) {
const e = new URLSearchParams(location.hash.split('?')[1] || '').get('e'); if (e) { history.replaceState(null, '', location.hash.split('?')[0]); openLine(e); }   
if (run.status !== 'draft') return;
const n = document.createElement('div'); n.className = 'card'; n.id = 'phcard'; n.setAttribute('role', 'status'); n.style.cssText = 'padding:12px 14px;margin:10px 0';
n.innerHTML = `<span class="muted">${esc(tr('المساعد يراجع المسير…'))}</span>`; ($('.paysteps', page) || $('.head', page)).insertAdjacentElement('afterend', n);
const x = await db.rpc('pay_help', { p_run: run.id }).catch(() => null); if (!page.isConnected) return;
if (!x) { n.innerHTML = `<span class="muted">${esc(tr('تعذر على المساعد مراجعة المسير الآن.'))}</span> ${phLink(run.id, 'المحاولة من صفحته')}`; return; }
const c = PH95.count(x.rows);
n.innerHTML = `<div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap;align-items:center"><div><b>${esc(tr('راجع المساعد المسير'))}</b><div class="small">${c.error + c.check + c.done ? phCounts(c) : `✓ ${esc(tr('لم يجد المساعد ما يحتاج مراجعة.'))}`}</div></div><a class="btn" href="#/payhelp?run=${esc(run.id)}">${esc(tr('عرض ما وجده'))}</a></div>`;
}
async function phSay(run, skip = []) {
const x = await Promise.race([db.rpc('pay_help', { p_run: run.id }).catch(() => null), new Promise(r => setTimeout(r, 8000, null))]);
if (!x) return { open: 0, text: tr('تعذر على المساعد مراجعة المسير الآن.'), html: `<div class="note" data-phfail style="margin-bottom:8px">${esc(tr('تعذر على المساعد مراجعة المسير الآن.'))} ${phLink(run.id)}</div>` };
const c = PH95.count(x.rows), o = PH95.open(x.rows, skip), by = [...new Set(x.rows.filter(r => r.mark && r.mark.by).map(r => r.mark.by))], none = !(c.error + c.check + c.done);
const line = none ? esc(tr('لم يجد المساعد ما يحتاج مراجعة.')) : `${esc(tr('راجع المساعد المسير'))}. ${phCounts(c)}${by.length ? ` (<span data-nt>${esc(by.slice(0, 3).join('، '))}</span>)` : ''}`;
return { open: o.length, all: c.error, html: `<div class="note${o.length ? ' warn' : ''}" data-phsum style="margin-bottom:8px">${line}${o.length ? `<ul class="small" style="margin:6px 0 0;padding-inline-start:18px;max-height:38vh;overflow:auto">${o.slice(0, 20).map(r => `<li><b data-nt>${esc(uT(r.name))}</b>: ${esc(tr(PH95.say(r).t))}. ${phFigs(r)}</li>`).join('')}</ul>${o.length > 20 ? `<div class="small">${esc(tr('و'))} <span class="num">${o.length - 20}</span> ${esc(tr('غيرها'))}</div>` : ''}` : ''}${none ? '' : `<div class="small" style="margin-top:4px">${phLink(run.id)}</div>`}</div>` };
}
async function phSign(run) {
const h = await phSay(run); if (!h.open) return true;
return new Promise(res => { const d = modal(tr('اعتماد المسير'), `${h.html}<p>${esc(tr('ما زالت في المسير أخطاء لم تُعالج. الأفضل إصلاحها أو كتابة ما تأكدت منه قبل الاعتماد.'))}</p>`, { ok: 'اعتماد رغم ذلك', onOk: async () => res(true) }); d.addEventListener('close', () => res(false), { once: true }); });
}
const phOf = a => a.of === 2 ? esc(tr('في آخر فاتورتين')) : `${esc(tr('في'))} <span class="num">${a.used}</span> ${esc(tr('من آخر'))} <span class="num">${a.of}</span> ${esc(tr('فواتير'))}`;
const phAcc = (accs, code) => { const a = accs.find(z => z.code === code); return `<span class="num">${esc(code)}</span> ${esc(a ? uN(a.name) : '')}`; };
const phOkBtn = (k, t = 'قبول') => `<button type="button" class="btn sm" data-phk="${k}">${esc(tr(t))}</button>`;
async function phBill(page, x) {
const lb = $('#lb', page), sup = $('#dpt', page), box = document.createElement('div'); box.id = 'phb'; box.setAttribute('aria-live', 'polite'); $('.dtot', page).insertAdjacentElement('afterend', box);
let h = null, seq = 0, last = '';
const codes = x.accs.map(a => a.code), blank0 = () => x.lines.filter(l => !l.what && !l.bc), acc = () => PH95.account(h, codes), cc = () => $('[name=cost_center]', page), cur = () => ($('#dcur', page) || {}).value || '', rate = () => n0(($('#dfx', page) || {}).value);
const ccOn = () => h && h.cc && cc() && !cc().value && [...cc().options].some(o => o.value === h.cc.id), dueOn = () => h && h.due && h.due.days > 0 && !x.party().terms_days && $('#ddu', page).value === $('#ddt', page).value;
const take = l => { const a = acc(); if (!a || l.what) return; l.what = 'a:' + a.code; if (l.vat == null && h.vat) l.vat = +h.vat.rate; };
const paint = () => { $$('[data-ph]', lb).forEach(n => n.remove()); const a = acc(), out = [];
$$('tr', lb).forEach(row => { const l = x.lines[+row.dataset.i]; if (!l) return;
if (a && !l.what) row.cells[0].insertAdjacentHTML('beforeend', `<div class="small" data-ph style="margin-top:4px">${esc(tr('مقترح'))}: <b>${phAcc(x.accs, a.code)}</b> · ${phOf(a)} ${phOkBtn('l' + row.dataset.i)}</div>`);
const it = h && l.what && l.what.startsWith('i:') ? h.items[l.what.slice(2)] : null, up = PH95.dearer(l.price, it, cur(), rate());
if (up) row.cells[2].insertAdjacentHTML('beforeend', `<div class="small bad" data-ph style="margin-top:4px">${esc(tr('أعلى من آخر سعر'))} <span class="num">${up}%</span>: <span class="num">${it.cur && it.cur === cur() ? fxAmt(it.fx, it.cur) : money(it.price)}</span> · <span class="num">${fdate(it.on)}</span></div>`); });
if (h) { const far = PH95.far(x.total(), h.usual), n = [a && blank0().length ? 1 : 0, ccOn() ? 1 : 0, dueOn() ? 1 : 0].reduce((s, v) => s + v, 0) + (a ? Math.max(0, blank0().length - 1) : 0);
if (far) out.push(`<div class="note warn" data-phfar>${esc(tr('مبلغ هذه الفاتورة بعيد عن المعتاد من هذا المورد'))}: <b class="num">${money(x.total())}</b> · ${esc(tr('المعتاد'))} <b class="num">${money(h.usual.median)}</b>. ${esc(tr('تأكد من المبلغ والأصفار قبل الترحيل.'))}</div>`);
const li = [ccOn() ? `${esc(tr('مركز التكلفة المعتاد'))}: <b data-nt>${esc(h.cc.name)}</b> · ${phOf(h.cc)} ${phOkBtn('cc')}` : '', dueOn() ? `${esc(tr('الاستحقاق المعتاد بعد'))} <b>${esc(arCount(h.due.days, 'يوم'))}</b> · ${phOf(h.due)} ${phOkBtn('due')}` : '',
h.tax && a ? `${esc(tr('معالجة الضريبة المعتادة لهذا الحساب'))}: <b>${esc(tr(h.tax.use === 'x' ? 'لتوريدات معفاة' : h.tax.use === 'c' ? 'مشترك' : { S: 'خاضع للنسبة الأساسية', Z: 'نسبة الصفر', E: 'معفى', O: 'خارج النطاق' }[h.tax.cat] || ''))}</b>. ${esc(tr('تُسجل من صفحة الفاتورة بعد الترحيل.'))}` : '',
h.paid && h.paid.days > 0 ? `${esc(tr('تسددون له عادة بعد'))} <b>${esc(arCount(h.paid.days, 'يوم'))}</b>` : ''].filter(Boolean);
if (li.length || n > 1) out.push(`<div class="note small" data-phsug><b>${esc(tr('المساعد: من فواتير هذا المورد السابقة'))}</b>${li.length ? `<ul style="margin:6px 0 0;padding-inline-start:18px">${li.map(t => `<li style="margin-top:4px">${t}</li>`).join('')}</ul>` : ''}${n > 1 ? `<div style="margin-top:8px">${phOkBtn('all', 'قبول الكل')}</div>` : ''}</div>`); }
const s = out.join(''); if (s !== last) { box.innerHTML = s; last = s; } };
const load = async () => { const p = sup.value, k = ++seq; h = null; paint(); if (!p) return; const z = await db.rpc('bill_hint', { p_company: S.cid, p_party: p }).catch(() => null); if (k === seq && page.isConnected) { h = z; paint(); } };
const doCc = () => { if (!ccOn()) return; cc().value = h.cc.id; cc().dispatchEvent(new Event('change', { bubbles: true })); }, doDue = () => { if (!dueOn()) return; const d = $('#ddu', page); d.value = addDays($('#ddt', page).value, h.due.days); d.dispatchEvent(new Event('input', { bubbles: true })); };
$('#df', page).addEventListener('click', e => { const b = e.target.closest('[data-phk]'); if (!b) return; const k = b.dataset.phk;
if (k[0] === 'l') take(x.lines[+k.slice(1)] || { what: 1 }); if (k === 'all') blank0().forEach(take); if (k === 'cc' || k === 'all') doCc(); if (k === 'due' || k === 'all') doDue();
if (k[0] === 'l' || k === 'all') x.draw(); paint(); });

new MutationObserver(paint).observe(lb, { childList: true });
['input', 'change'].forEach(t => $('#df', page).addEventListener(t, e => { if (e.target === sup) { if (t === 'change') load(); return; } if (e.target.dataset.f !== 'what') setTimeout(paint, 0); }));

const id = new URLSearchParams(location.hash.split('?')[1] || '').get('inbox');
if (/^[0-9a-f-]{36}$/.test(id || '') && !x.lines.some(l => l.what || l.price)) {
const [s] = await db.get('supplier_inbox', { company_id: 'eq.' + S.cid, id: 'eq.' + id }).catch(() => []), f = $('#df', page).elements;
if (s && page.isConnected && !x.lines.some(l => l.what || l.price)) {
if (s.party_id && [...sup.options].some(o => o.value === s.party_id)) { sup.value = s.party_id; sup.dispatchEvent(new Event('change', { bubbles: true })); }
if (s.supplier_ref) f.ref.value = s.supplier_ref; if (s.inv_date && s.inv_date <= today()) { $('#ddt', page).value = s.inv_date; $('#ddt', page).dispatchEvent(new Event('change', { bubbles: true })); }

if (s.amount != null && s.vat != null && n0(s.amount) > n0(s.vat)) { x.lines[0].price = r2(n0(s.amount) - n0(s.vat)); x.lines[0].vat = n0(s.vat) > 0 ? 15 : 0; x.draw(); if (f.vt) { f.vt.value = n0(s.vat); x.calc(); } }
$('#df', page).insertAdjacentHTML('beforebegin', `<div class="note small" id="phin">${esc(tr('من الفاتورة الواردة'))} <span class="num">${esc(s.supplier_ref || '')}</span>${s.amount != null ? ` · ${esc(tr('المبلغ شامل الضريبة'))} <b class="num">${money(s.amount)}</b>` : ''}. ${esc(tr('راجع البنود، وبعد الترحيل اربطها من «فواتير الموردين الواردة».'))}</div>`); paint(); } }
if (sup.value && !seq) load();
}
async function phInbox(box, party, amount) {
if (!box) return; const k = box.phk = (box.phk || 0) + 1; if (!party) { box.innerHTML = ''; return; }
const [h, accs] = await Promise.all([db.rpc('bill_hint', { p_company: S.cid, p_party: party }).catch(() => null), accounts().catch(() => [])]); if (box.phk !== k || !box.isConnected) return;
const a = h && PH95.account(h, accs.map(z => z.code)), far = h && PH95.far(amount, h.usual);
box.innerHTML = (far ? `<div class="note warn" data-phfar>${esc(tr('مبلغ هذه الفاتورة بعيد عن المعتاد من هذا المورد'))}: <b class="num">${money(amount)}</b> · ${esc(tr('المعتاد'))} <b class="num">${money(h.usual.median)}</b></div>` : '')
+ (a ? `<p class="small" data-phacc>${esc(tr('الحساب المعتاد لهذا المورد'))}: <b>${phAcc(accs, a.code)}</b> · ${phOf(a)}</p>` : '');
}
