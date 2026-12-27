void 's';
async function salesSet(force) {
if (force || !cache.salesset || cache.salesset.cid !== S.cid) cache.salesset = Object.assign({}, SALES_DEF, (await db.get('sales_settings', { company_id: 'eq.' + S.cid }).catch(() => []))[0], { cid: S.cid });
return cache.salesset;
}
async function creditPanel(el, party, extra) {
if (!el) return;
el.innerHTML = ''; if (!party) return;
const st = await db.rpc('credit_status', { p_company: S.cid, p_party: party }).catch(() => null); if (!st || !el.isConnected) return;
const ex = n0(st.exposure) + n0(extra), lim = st.limit == null ? null : n0(st.limit), over = lim != null && ex > lim, held = !!st.held;
const bits = [tr('الرصيد') + ' ' + money(st.balance), tr('أوامر مفتوحة') + ' ' + money(st.open_orders)];
if (lim != null) bits.push(tr('حد الائتمان') + ' ' + money(lim));
if (st.group && st.group.limit != null) bits.push(tr('حد المجموعة') + ' ' + money(st.group.limit) + ' · ' + tr('تعرض المجموعة') + ' ' + money(st.group.exposure));   
if (n0(st.overdue_days)) bits.push(tr('أقدم تأخير') + ' ' + arCount(st.overdue_days, 'يوم'));
const stop = (over && st.credit_at === 'order') || held;
el.innerHTML = `<div class="${stop || over ? 'note' : 'small muted'}" role="status"${stop ? ' style="border-color:var(--bad,#c0392b);color:var(--bad,#c0392b)"' : ''}>${esc(bits.join(' · '))}${over ? ` · <b>${esc(tr('التعرض مع هذا المستند'))} ${money(ex)}</b>` : ''}
    ${stop ? `<div>${esc(tr(held ? 'العميل متأخر في السداد أكثر مما تسمح به المنشأة.' : 'يتجاوز حد الائتمان: لا يُحفظ أمر البيع ولا يُسلَّم إلا باعتماد مكتوب.'))}
      ${has('owner', 'admin', 'finance') ? ` <button type="button" class="btn sm" data-crap>${esc(tr('اعتماد التجاوز'))}</button>` : ` ${esc(tr('اطلب الاعتماد من المالك أو المدير المالي.'))}`}</div>` : ''}</div>`;
const b = $('[data-crap]', el); if (b) b.onclick = () => creditApproveDlg(party, Math.ceil(ex), () => creditPanel(el, party, extra));
}
async function posReturnDlg(shift) {
const s = await salesSet(), need = (s.sup_actions || []).includes('return') || !can('void');
const d = modal(tr('مرتجع أو استبدال'), `<div class="row" style="gap:6px"><input id="prn" dir="ltr" placeholder="${esc(tr('رقم الإيصال أو الفاتورة'))}" aria-label="${esc(tr('رقم الإيصال أو الفاتورة'))}" style="flex:1;min-width:0"><button type="button" class="btn" id="prf">${esc(tr('بحث'))}</button></div><div id="prt" hidden style="margin-top:8px"><label class="small" for="prtot">${esc(tr('إجمالي الإيصال كما هو مطبوع، لبيع من فرع آخر'))}</label><input id="prtot" dir="ltr" inputmode="decimal" autocomplete="off" maxlength="20" style="width:100%"></div><div id="prb" style="margin-top:10px"></div>`, { ok: null });
const find = async () => {
const no = $('#prn', d).value.trim(); if (!no) return;
const box = $('#prb', d), tot = $('#prt', d).hidden ? '' : $('#prtot', d).value.trim(); let err = '';
const v = await db.rpc('pos_receipt_find', { p_company: S.cid, p_no: no, p_total: tot || null }).catch(e => { err = e.message; return null; });
if (!v) { box.innerHTML = `<div class="note">${esc(err || tr(tot ? 'لا يوجد إيصال بهذا الرقم وهذا الإجمالي' : 'لا توجد فاتورة بهذا الرقم في فروعك. إن كان البيع من فرع آخر فاكتب إجمالي الإيصال ثم ابحث'))}</div>`;
if (!tot && !err) { $('#prt', d).hidden = false; $('#prtot', d).focus(); } return; }
box.innerHTML = `<div class="small muted">${esc(v.other ? tr('بيع من فرع آخر') : uT(v.party) || '')} · ${fdate(v.date)} · ${money(v.total)}</div><fieldset id="prfm" style="border:0;padding:0;margin:0"><div class="tw"><table class="lines"><thead><tr><th>${esc(tr('الصنف'))}</th><th>${esc(tr('المتاح للإرجاع'))}</th><th>${esc(tr('الكمية'))}</th></tr></thead><tbody>
      ${(v.lines || []).filter(l => n0(l.left) > 0).map(l => `<tr><td>${esc(uT(l.item) || '')}<div class="small muted num">${moneyP(l.price)}</div></td><td class="num">${qtyTxt(l.left)}</td><td><input name="q_${l.line}" type="number" min="0" step="0.001" max="${l.left}" value="0" style="width:90px"></td></tr>`).join('')}</tbody></table></div>
      <div class="fg">${field('السبب', inp('r', '', 'required minlength="3"'), 'wide')}${field('الرد للعميل', `<select name="m">${opt('cash', tr('نقدا من الدرج'))}${opt('card', tr('إلى البطاقة'))}${opt('none', tr('بلا رد (يبقى رصيدا للعميل)'))}</select>`)}
      <label class="row" style="gap:6px"><input type="checkbox" name="x"> ${esc(tr('استبدال: أبيعه صنفا آخر بعد الرد'))}</label>${need ? field('رمز المشرف', '<input name="pin" type="password" inputmode="numeric" autocomplete="off" maxlength="8" required>') : ''}</div>
      <div id="pre"></div><button type="button" class="btn pri" id="prgo">${esc(tr('تسجيل المرتجع'))}</button></fieldset>`;
$('#prgo', d).onclick = async () => { const f = formData($('#prfm', d)), ls = (v.lines || []).map(l => ({ line: l.line, qty: +(f['q_' + l.line] || 0) })).filter(x => x.qty > 0);
if (!ls.length) return showErr($('#pre', d), tr('أدخل كمية لبند واحد على الأقل'));
try { await busy($('#prgo', d), async () => { const x = await db.rpc('pos_return', { p_company: S.cid, p_shift: shift.id, p_invoice: v.id, p_lines: ls, p_refund: f.m, p_reason: f.r, p_pin: f.pin || null, p_exchange: !!f.x, p_no: v.no, p_total: v.other ? tot : null });
if (x && x.error) throw new Error(x.error);
d.close(); toast(tr('سُجّل المرتجع') + ' ' + (x.no || '') + (n0(x.refund) ? ' · ' + tr('الرد') + ' ' + money(x.refund) : ''));
if (f.x && n0(x.refund)) toast(tr('اقبض المبلغ في البيع الجديد'));
await posReturnSlip(x.note, n0(x.refund), f.m, v.no).catch(e => toast(e.message));   
route(); }); } catch (er) { showErr($('#pre', d), er); } };
};
$('#prf', d).onclick = find; [$('#prn', d), $('#prtot', d)].forEach(x => x.onkeydown = e => { if (e.key === 'Enter') { e.preventDefault(); find(); } }); $('#prn', d).focus();
}
async function pagedExport(rpc, args, cols, name) {
const r = await db.rpc(rpc, Object.assign({}, args, { p_off: 0, p_lim: 500 })); let rows = r.rows || [];
for (let o = 500; o < Math.min(r.total, 5000); o += 500) rows = rows.concat((await db.rpc(rpc, Object.assign({}, args, { p_off: o, p_lim: 500 }))).rows || []);
const w = document.createElement('div'); w.innerHTML = tbl(cols, rows, { page: false }); exportMenu(w, name, name);
}
async function crmDupesDlg() {
const g = await db.rpc('crm_dupes', { p_company: S.cid });
const BY = { phone: 'الجوال', email: 'البريد', name: 'اسم الجهة' };
const d = modal(tr('فرص مكررة'), g.length ? g.map((x, i) => `<div class="card" style="padding:10px"><b>${esc(tr(BY[x.by]))}</b>: <span class="num" dir="ltr">${esc(x.key)}</span>
      ${x.leads.map((l, j) => `<div class="row" style="justify-content:space-between;gap:6px;margin-top:4px"><a href="#/crm/${l.id}"><span class="num">${esc(l.no)}</span> ${esc(uT(l.title))}</a>${j ? `<button type="button" class="btn sm" data-mg="${i}:${j}">${esc(tr('دمج في الأقدم'))}</button>` : `<span class="badge ok">${esc(tr('الأقدم'))}</span>`}</div>`).join('')}</div>`).join('')
: `<div class="empty">${esc(tr('لا توجد فرص مكررة'))}</div>`, { ok: null, wide: true });
$$('[data-mg]', d).forEach(b => b.onclick = async () => { const [i, j] = b.dataset.mg.split(':').map(Number); try { await busy(b, () => db.rpc('crm_merge', { p_keep: g[i].leads[0].id, p_dup: g[i].leads[j].id })); toast(tr('دُمجت')); d.close(); route(); } catch (e) { toast(e.message); } });
}
