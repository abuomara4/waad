void 's';
const RN_MODS = { hr: 'الموارد البشرية', finance: 'المالية', sales: 'المبيعات', purch: 'المشتريات', stock: 'المخزون', proj: 'المشاريع' };
const RN_ITEMS = [['payroll_runs', 'مسيرات رواتب معتمدة', 'hr'], ['payslips', 'قسائم رواتب صدرت', 'hr'], ['wps_files', 'ملفات بنك وحماية أجور نُزّلت', 'hr'],
['leaves', 'إجازات اعتُمدت إلكترونيا', 'hr'], ['requests', 'طلبات بُتّ فيها إلكترونيا', 'hr'], ['attendance', 'أيام حضور سُجّلت', 'hr'],
['self_users', 'موظفون دخلوا بأنفسهم', 'hr'], ['docs_tracked', 'مستندات تابعناها حتى انتهائها', 'hr'], ['joined', 'موظفون انضموا', 'hr'],
['invoices', 'فواتير مبيعات', 'sales'], ['einvoices', 'فواتير أُبلغت لهيئة الزكاة', 'sales'], ['bills', 'فواتير مشتريات', 'purch'], ['journals', 'قيود محاسبية', 'finance']];
const RN_FACT = { payslips: 'قسيمة راتب', wps_files: 'ملف بنك', requests: 'طلب', attendance: 'يوم حضور', invoices: 'فاتورة مبيعات', einvoices: 'فاتورة إلكترونية', bills: 'فاتورة مشتريات', journals: 'قيد محاسبي' };
const RN_IDEA = { new: ['جديد', 'info'], planned: ['في الخطة', 'wait'], doing: ['قيد التنفيذ', 'wait'], done: ['نُفّذ', 'ok'], declined: ['ليس الآن', ''] };
const rnPlus = (d, n) => new Date(new Date(d + 'T12:00:00Z').getTime() + n * 864e5).toISOString().slice(0, 10);
VIEWS['#/yearreview'] = async (page, arg, q) => {
if (!has('owner', 'admin')) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة لمالك المنشأة والمدير'))}</div>`; return; }
const to = (q && q.get('to')) || today(), from = (q && q.get('from')) || rnPlus(to, -365);
const r = await db.rpc('year_review', { p_company: S.cid, p_from: from, p_to: to });
const fx = r.factors || {}, rn = S.renew || {}, mods = r.modules || [];
const shown = RN_ITEMS.filter(([k, , m]) => mods.includes(m) && n0(r[k]) > 0);
const unused = mods.filter(m => RN_MODS[m] && !RN_ITEMS.some(([k, , mm]) => mm === m && n0(r[k]) > 0) && !(m === 'stock' || m === 'proj'));
const facts = Object.keys(fx).filter(k => RN_FACT[k]);
const renewBtn = !IN_APP && !(S.company && S.company.sandbox_of) && (rn.phase && rn.phase !== 'live' || (rn.days != null && rn.days <= 60));
page.innerHTML = `<div class="head"><div><h1>${esc(tr('حصاد السنة'))}</h1><div class="muted">${esc(tr('ما أنجزته منشأتك في وعد، من بياناتها فقط'))}</div></div>
      <div class="row" style="gap:6px;flex-wrap:wrap"><button type="button" class="btn" id="yrp">${esc(tr('طباعة'))}</button>${renewBtn ? `<button type="button" class="btn pri" id="yrpay">${esc(tr(S.sub && S.sub.status === 'trial' ? 'اشترك الآن' : 'جدّد الاشتراك'))}</button>` : ''}</div></div>
    <form class="row card" id="yrf" style="gap:8px;flex-wrap:wrap;align-items:end">${field('من', `<input type="date" name="from" value="${esc(from)}">`)}${field('إلى', `<input type="date" name="to" value="${esc(to)}">`)}<button class="btn">${esc(tr('عرض'))}</button></form>
    <div id="yrbody"><h2>${esc(r.company || '')} · <span class="num">${esc(from)}</span> — <span class="num">${esc(to)}</span></h2>
    <div class="card" style="border-inline-start:4px solid var(--acc,#0b6)"><div class="muted small">${esc(tr('وقت تقديري وفّره وعد'))} <span class="badge wait">${esc(tr('تقدير'))}</span></div>
      <div class="v numt" style="font-size:30px;font-weight:700">${esc(Number(r.hours || 0).toLocaleString('en-US'))} ${esc(tr('ساعة'))}</div>
      <p class="small muted">${esc(tr('طريقة الحساب: عدد كل عملية × دقائق تقديرية للعملية الواحدة ÷ 60. الدقائق افتراضية من وعد ويغيّرها المالك، وليست قياسا لوقت منشأتك.'))}</p>
      <div class="tw"><table><thead><tr><th>${esc(tr('العملية'))}</th><th class="r">${esc(tr('العدد'))}</th><th class="r">${esc(tr('دقائق للعملية'))}</th><th class="r">${esc(tr('الساعات'))}</th></tr></thead><tbody>
      ${facts.map(k => `<tr><td>${esc(tr(RN_FACT[k]))}</td><td class="r num">${n0(r[k]).toLocaleString('en-US')}</td><td class="r">${has('owner') ? `<input type="number" min="0" max="240" step="0.5" data-fx="${k}" value="${esc(fx[k])}" style="width:80px">` : `<span class="num">${esc(fx[k])}</span>`}</td><td class="r num">${(Math.round(n0(r[k]) * n0(fx[k]) / 6) / 10).toLocaleString('en-US')}</td></tr>`).join('')}</tbody></table></div>
      ${has('owner') ? `<button type="button" class="btn sm" id="yrfx">${esc(tr('احفظ الدقائق'))}</button>` : ''}</div>
    ${shown.length ? `<div class="grid" style="margin-top:12px">${shown.map(([k, t]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${n0(r[k]).toLocaleString('en-US')}</div></div>`).join('')}
      <div class="card kpi"><div class="muted small">${esc(tr('الموظفون اليوم'))}</div><div class="v num">${n0(r.employees).toLocaleString('en-US')}</div></div></div>`
: `<div class="empty">${esc(tr('لا توجد عمليات مسجلة في هذه الفترة بعد'))}</div>`}
    ${unused.length ? `<div class="note warn" style="margin-top:12px"><b>${esc(tr('في باقتك ولم تستعمله بعد'))}:</b> ${unused.map(m => esc(tr(RN_MODS[m]))).join('، ')} · <a href="#/guide">${esc(tr('دليل الاستخدام'))}</a> · <a href="#/support">${esc(tr('اطلب جلسة تعريف'))}</a></div>` : ''}
    <p class="muted small">${esc(tr('الأرقام من سجلات منشأتك فقط. لا نذكر مبالغ مخالفات أو رسوم تجنبتها لأن ذلك يحتاج مصدرا رسميا لكل حالة.'))}</p></div>`;
$('#yrf', page).onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target); location.hash = '#/yearreview?from=' + (f.from || from) + '&to=' + (f.to || to); };
$('#yrp', page).onclick = () => printBlock($('#yrbody', page), tr('حصاد السنة'));
if ($('#yrpay', page)) $('#yrpay', page).onclick = () => cardPayOpen();
if ($('#yrfx', page)) $('#yrfx', page).onclick = ev => busy(ev.target, async () => { const v = {};
$$('[data-fx]', page).forEach(x => { if (x.value !== '') v[x.dataset.fx] = +x.value; });
try { await db.rpc('renewal_factors_set', { p_company: S.cid, p_factors: v }); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } });
};
VIEWS['#/ideas'] = async page => {
if (!has('owner', 'admin', 'hr', 'finance')) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة لمالك المنشأة والمدير'))}</div>`; return; }
const rows = await db.rpc('waad_ideas_list', { p_company: S.cid });
page.innerHTML = `${supTabs('#/ideas')}<div class="head"><div><h1>${esc(tr('اقترح ميزة'))}</h1><div class="muted">${esc(tr('اقتراحك يصل لفريق وعد، وصوّت لما تحتاجه منشأتك. نُبلغك عند التنفيذ.'))}</div></div>
      <button type="button" class="btn pri" id="idnew">${esc(tr('اقتراح جديد'))}</button></div>
    <div class="card">${tbl([{ t: 'الاقتراح', h: x => `<b>${esc(uT(x.title))}</b>${x.mine ? ` <span class="badge info">${esc(tr('اقتراح منشأتك'))}</span>` : ''}${x.body ? `<div class="small muted" data-nt>${esc(x.body)}</div>` : ''}${x.reply ? `<div class="small">${esc(tr('رد فريق وعد'))}: <span data-nt>${esc(x.reply)}</span></div>` : ''}` },
{ t: 'الحالة', h: x => `<span class="badge ${(RN_IDEA[x.status] || [])[1] || ''}">${esc(tr((RN_IDEA[x.status] || [x.status])[0]))}</span>` },
{ t: 'الأصوات', r: 1, h: x => `<span class="num">${x.votes}</span>` },
{ t: '', h: x => ['done', 'declined'].includes(x.status) ? '' : `<button type="button" class="btn sm${x.voted ? ' pri' : ''}" data-vote="${esc(x.id)}" data-on="${x.voted ? '0' : '1'}">${esc(tr(x.voted ? 'صوّتّ ✓' : 'أؤيد'))}</button>` }],
rows, { empty: 'لا توجد اقتراحات بعد، كن أول من يقترح' })}</div>
    <p class="muted small">${esc(tr('يظهر للمنشآت الأخرى ما ينشره فريق وعد فقط، بصياغته ودون تفاصيل منشأتك.'))}</p>`;
$('#idnew', page).onclick = () => modal(tr('اقتراح جديد'), field('العنوان', inp('title', '', 'required maxlength="120" minlength="5"')) + field('التفاصيل', `<textarea name="body" rows="4" maxlength="2000"></textarea>`),
{ ok: tr('إرسال'), onOk: async f => { if (String(f.title || '').trim().length < 5) throw new Error(tr('اكتب عنوانا أوضح'));
await db.rpc('waad_idea_add', { p_company: S.cid, p_title: f.title, p_body: f.body || null }); toast(tr('شكرا لك، وصل اقتراحك')); route(); } });
$$('[data-vote]', page).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('waad_idea_vote', { p_company: S.cid, p_idea: b.dataset.vote, p_on: b.dataset.on === '1' }); route(); } catch (e) { toast(e.message); } }));
};
const RN_INST = { paid: ['مدفوع', 'ok'], upcoming: ['قادم', ''], due: ['مستحق', 'info'], grace: ['فترة سماح', 'wait'], late: ['متأخر', 'bad'] };
async function instCard(el) {
let d; try { d = await db.rpc('my_instalments', { p_company: S.cid }); } catch (e) { el.remove(); return; }
if (!el.isConnected) return;
if (!d || d.mode !== 'instalments' || !(d.rows || []).length) { el.remove(); return; }
const nx = d.next;
el.innerHTML = `<h2>${esc(tr('أقساط الاشتراك'))}</h2>
    <p class="muted small" style="margin-top:0">${esc(tr('اشتراك سنوي يُدفع بأقساط شهرية حسب الاتفاقية الموقعة'))}: <span class="num">${esc(d.contract_start)}</span> ← <span class="num">${esc(d.contract_end)}</span>.
      ${esc(tr('إذا تأخر قسط تبدأ فترة سماح'))} <span class="num">${d.grace_days}</span> ${esc(tr('يوما بكامل الصلاحيات، ثم يصبح النظام للقراءة فقط حتى السداد، وتبقى أقساط السنة المتبقية مستحقة.'))}</p>
    ${nx ? `<p><b>${esc(tr('القسط القادم'))}</b>: ${money(nx.amount)} · <span class="num">${esc(nx.due_on)}</span> <span class="badge ${(RN_INST[nx.state] || [])[1] || ''}">${esc(tr((RN_INST[nx.state] || [nx.state])[0]))}</span></p>` : `<p class="ok">${esc(tr('دُفعت كل أقساط هذه السنة'))}</p>`}
    ${tbl([{ t: 'القسط', h: x => `<span class="num">${x.n}</span>` }, { t: 'تاريخ الاستحقاق', h: x => `<span class="num">${esc(x.due_on)}</span>` }, { t: 'المبلغ', r: 1, h: x => money(x.amount) },
{ t: 'تاريخ الدفع', h: x => x.paid_on ? `<span class="num">${esc(x.paid_on)}</span>` : '—' },
{ t: 'الحالة', h: x => `<span class="badge ${(RN_INST[x.state] || [])[1] || ''}">${esc(tr((RN_INST[x.state] || [x.state])[0]))}</span>` }], d.rows, { search: false, page: false })}
    <p class="small" style="margin-bottom:0">${esc(tr('المدفوع'))}: <b>${money(d.paid)}</b> · ${esc(tr('المتبقي من السنة'))}: <b>${money(d.remaining)}</b></p>`;
}
