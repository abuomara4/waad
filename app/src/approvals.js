'use strict';
/* ===== «مسارات الاعتماد» (0228): one approval engine for financial documents. The server refuses a document above a rule's amount
   (WAAD_APPR); apprCatch() then sends the same call for approval. #/docappr: my inbox, my requests (issue after approval),
   the log and the rules (owner/admin). ===== */
const AP_TYPES = { sales_invoice: 'فاتورة مبيعات', sales_order: 'أمر بيع', quote: 'عرض سعر', credit_note: 'إشعار دائن', payment_out: 'سند صرف',
  journal: 'قيد يومية يدوي', purchase_order: 'أمر شراء', purchase_bill: 'فاتورة مشتريات' };
const AP_ST = { pending: 'بانتظار الاعتماد', approved: 'معتمد، جاهز للإصدار', rejected: 'مرفوض', cancelled: 'ملغى', done: 'صدر المستند' };
const AP_ROLES = ['owner', 'admin', 'finance', 'accountant', 'hr', 'sales', 'purch', 'storekeeper'];
const apBadge = r => `<span class="badge ${r.status === 'done' || r.status === 'approved' ? 'ok' : r.status === 'rejected' ? 'bad' : r.status === 'pending' ? 'wait' : ''}">${esc(tr(AP_ST[r.status]))}</span>`;
const apStep = (s, mem) => s.role ? tr(ROLES[s.role] || s.role) : ((mem || []).find(m => m.user_id === s.user) || {}).name || tr('شخص محدد');

// the server refused a document for lack of approval: send the same call for approval and tell the user
async function apprCatch(e, fn, args) {
  if (!e || !/WAAD_APPR/.test(e.message || '') || fn === 'appr_submit' || DEMO) throw e;
  const { p_company, ...rest } = args || {};
  const r = await db.rpc('appr_submit', { p_company: p_company || S.cid, p_rpc: fn, p_args: rest });
  const msg = tr('يتجاوز هذا المستند حد الاعتماد، فأُرسل للاعتماد برقم') + ' ' + r.no + ' (' + tr(AP_TYPES[r.type] || r.type) + ' · ' + money(r.amount) + '). ' + tr('بعد اعتماده تصدره من «مسارات الاعتماد».');
  toast(msg); throw new ApiError(msg, 409, 'WAAD_APPR');
}

async function apMembers() {
  const [mem, em] = await Promise.all([db.get('members', { company_id: 'eq.' + S.cid, select: 'user_id,employee_id,role' }), employeesMap()]);
  return mem.map(m => ({ user_id: m.user_id, role: m.role, name: (m.employee_id && em[m.employee_id] ? em[m.employee_id].full_name : m.user_id.slice(0, 8)) }));
}
function apView(r, mem, acts) {
  const steps = r.steps.map((s, i) => { const a = acts.filter(x => x.step === i).pop();
    return `<div class="small" style="padding:5px 0;border-bottom:1px solid var(--line)"><b class="num">${i + 1}.</b> ${esc(s.label || '')} ${esc(apStep(s, mem))} — ${a ? `<span class="badge ${a.ok ? 'ok' : 'bad'}">${esc(tr(a.ok ? 'اعتمد' : 'رفض'))}</span> ${esc(a.actor_name || '')} <span class="num">${esc(String(a.at).slice(0, 16).replace('T', ' '))}</span>${a.note ? ' · ' + esc(a.note) : ''}` : r.status === 'pending' && i === r.step ? `<span class="badge wait">${esc(tr('عنده الآن'))}</span>` : '—'}</div>`; }).join('');
  return `<p class="small muted" style="margin-top:0">${esc(tr(AP_TYPES[r.doc_type] || r.doc_type))} · <b class="num">${money(r.amount)}</b> · ${esc(tr('طلبه'))} ${esc(r.maker_name || '')} · ${apBadge(r)}</p>${r.title ? `<p>${esc(r.title)}</p>` : ''}<h3>${esc(tr('خطوات الاعتماد'))}</h3>${steps}`;
}

VIEWS['#/docappr'] = async (page, arg, q) => {
  const admin = has('owner', 'admin'), tab = (q && q.get && q.get('t')) || 'inbox';
  const TABS = [['inbox', 'بانتظار اعتمادي'], ['mine', 'طلباتي'], ['log', 'السجل'], ['rules', 'قواعد الاعتماد']];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مسارات الاعتماد'))}</h1><div class="muted">${esc(tr('المستند الذي يتجاوز حد الاعتماد لا يصدر حتى يعتمده كل من في مساره، بالترتيب. يرسله النظام للاعتماد تلقائيا عند حفظه.'))}</div></div></div>
    <nav class="tabs ctabs" style="margin-bottom:12px;flex-wrap:wrap">${TABS.map(([k, t]) => `<a href="#/docappr?t=${k}" class="${k === tab ? 'on' : ''}">${esc(tr(t))}</a>`).join('')}</nav><div id="apbody"></div>`;
  const box = $('#apbody', page), mem = await apMembers();
  const open = async (r, actions) => { const acts = await db.get('appr_actions', { request_id: 'eq.' + r.id, order: 'at' }).catch(() => []);
    modal(r.no, apView(r, mem, acts) + (actions || ''), { wide: true, ok: null });
    const d = $('#dlg');
    const ok = $('#apok', d), no = $('#apno', d), ex = $('#apex', d), cn = $('#apcn', d);
    if (ok) ok.onclick = async () => { try { const s = await db.rpc('appr_act', { p_id: r.id, p_ok: true, p_note: blank($('#apnote', d).value.trim()) }); toast(tr(s === 'approved' ? 'اكتمل الاعتماد' : 'اعتمدت، وانتقل للخطوة التالية')); d.close(); route(); } catch (e) { toast(e.message); } };
    if (no) no.onclick = async () => { try { await db.rpc('appr_act', { p_id: r.id, p_ok: false, p_note: $('#apnote', d).value.trim() }); toast(tr('رُفض الطلب')); d.close(); route(); } catch (e) { toast(e.message); } };
    if (ex) ex.onclick = async () => { try { await db.rpc('appr_execute', { p_id: r.id }); toast(tr('صدر المستند')); d.close(); route(); } catch (e) { toast(e.message); } };
    if (cn) cn.onclick = async () => { try { await db.rpc('appr_cancel', { p_id: r.id }); toast(tr('أُلغي الطلب')); d.close(); route(); } catch (e) { toast(e.message); } }; };
  const cols = [{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'المستند', h: r => esc(tr(AP_TYPES[r.doc_type || r.type] || '')) + (r.title ? `<div class="small muted">${esc(r.title)}</div>` : '') },
    { t: 'المبلغ', r: 1, h: r => money(r.amount) }, { t: 'طلبه', h: r => esc(r.maker_name || r.maker || '') }];

  if (tab === 'inbox') {
    const rows = await db.rpc('appr_inbox', { p_company: S.cid });
    box.innerHTML = `<div class="card">${tbl(cols.concat([{ t: 'الخطوة', h: r => `<span class="num">${r.step} / ${r.steps}</span>` }]), rows, { onRow: true, empty: 'لا شيء بانتظار اعتمادك' })}</div>`;
    bindRows(box, rows, async x => { const [r] = await db.get('appr_requests', { id: 'eq.' + x.id });
      open(r, `<div class="fg">${field('ملاحظة (مطلوبة عند الرفض)', `<textarea id="apnote" rows="2" maxlength="1000"></textarea>`, 'wide')}</div><div class="row" style="gap:8px"><button type="button" class="btn pri" id="apok">${esc(tr('اعتماد'))}</button><button type="button" class="btn danger" id="apno">${esc(tr('رفض'))}</button></div>`); });
  }
  if (tab === 'mine' || tab === 'log') {
    const rows = await db.get('appr_requests', Object.assign({ company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 300 }, tab === 'mine' ? { maker: 'eq.' + S.session.user.id } : {}));
    box.innerHTML = `<div class="card">${tbl(cols.concat([{ t: 'الحالة', h: apBadge }, { t: 'التاريخ', h: r => `<span class="num">${esc(String(r.created_at).slice(0, 10))}</span>` }]), rows, { onRow: true, empty: 'لا توجد طلبات اعتماد' })}</div>`;
    bindRows(box, rows, r => { const mine = r.maker === S.session.user.id || admin;
      open(r, `<div class="row" style="gap:8px;margin-top:10px">${r.status === 'approved' && mine ? `<button type="button" class="btn pri" id="apex">${esc(tr('إصدار المستند'))}</button>` : ''}${['pending', 'approved'].includes(r.status) && mine ? `<button type="button" class="btn" id="apcn">${esc(tr('إلغاء الطلب'))}</button>` : ''}</div>`); });
  }
  if (tab === 'rules') {
    const rules = await db.get('appr_rules', { company_id: 'eq.' + S.cid, order: 'doc_type,min_amount' });
    const stepSel = (i, s) => `<div class="row" style="gap:6px;margin-bottom:6px"><b class="num">${i + 1}.</b><select name="s${i}" style="width:auto"><option value="">—</option>${AP_ROLES.map(r => opt('role:' + r, tr('كل من دوره') + ' ' + tr(ROLES[r] || r), s && s.role ? 'role:' + s.role : '')).join('')}${mem.filter(m => m.role !== 'employee').map(m => opt('user:' + m.user_id, m.name, s && s.user ? 'user:' + s.user : '')).join('')}</select><input name="l${i}" placeholder="${esc(tr('اسم الخطوة'))}" maxlength="60" value="${esc(s && s.label || '')}" style="width:auto"></div>`;
    const form = r => dlg(r ? tr(AP_TYPES[r.doc_type]) : tr('قاعدة اعتماد'), `<div class="fg">${field('المستند', `<select name="dt">${Object.entries(AP_TYPES).map(([k, v]) => opt(k, tr(v), r ? r.doc_type : 'payment_out')).join('')}</select>`)}
        ${field('يحتاج اعتمادا إذا زاد المبلغ عن', inp('min', r ? r.min_amount : 0, 'type="number" min="0" step="0.01" required'))}
        <div class="wide"><h3>${esc(tr('خطوات الاعتماد بالترتيب'))}</h3>${[0, 1, 2, 3, 4].map(i => stepSel(i, r && r.steps[i])).join('')}<p class="muted small">${esc(tr('لا يعتمد أحد طلبه بنفسه، ولا يعتمد الشخص خطوتين في الطلب نفسه. المالك يستطيع الاعتماد في أي خطوة.'))}</p></div>
        ${r ? field('الحالة', `<select name="act">${opt('true', tr('مفعلة'), String(r.active))}${opt('false', tr('موقوفة'), String(r.active))}</select>`) : ''}${field('ملاحظة', inp('note', r ? r.note || '' : '', 'maxlength="500"'), 'wide')}</div>`,
      async f => { const steps = [0, 1, 2, 3, 4].map(i => f['s' + i] ? Object.assign(f['s' + i].startsWith('role:') ? { role: f['s' + i].slice(5) } : { user: f['s' + i].slice(5) }, f['l' + i] ? { label: f['l' + i].trim() } : {}) : null).filter(Boolean);
        if (!steps.length) throw new Error(tr('اختر خطوة واحدة على الأقل'));
        const row = { doc_type: f.dt, min_amount: +f.min || 0, steps, note: blank(f.note) };
        if (r) await db.upd('appr_rules', { id: 'eq.' + r.id }, Object.assign(row, { active: f.act === 'true' })); else await db.ins('appr_rules', Object.assign(row, { company_id: S.cid })); }, { wide: true });
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('قواعد الاعتماد'))}</h2>${admin ? `<button class="btn pri" id="aprn">${esc(tr('+ قاعدة'))}</button>` : ''}</div>
      <p class="muted small" style="margin-top:0">${esc(tr('عند تجاوز المبلغ تُطبق القاعدة ذات الحد الأعلى. لا تشمل مبيعات نقاط البيع والأرصدة الافتتاحية ودفعات الموردين المجمعة (لها اعتمادها).'))}</p>
      ${tbl([{ t: 'المستند', h: r => esc(tr(AP_TYPES[r.doc_type])) + (r.active ? '' : ` <span class="badge">${esc(tr('موقوفة'))}</span>`) }, { t: 'إذا زاد عن', r: 1, h: r => money(r.min_amount) },
        { t: 'الخطوات', h: r => r.steps.map((s, i) => `<span class="num">${i + 1}.</span> ${esc(s.label ? s.label + ': ' : '')}${esc(apStep(s, mem))}`).join(' ← ') }], rules, { onRow: admin, empty: 'لا توجد قواعد اعتماد' })}</div>`;
    if (admin) { $('#aprn', box).onclick = () => form(null); bindRows(box, rules, form); }
  }
};
