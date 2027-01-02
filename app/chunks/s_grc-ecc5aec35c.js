void 's';
const GCAL_K = { meeting: 'اجتماع', report: 'تقرير', disclosure: 'إفصاح', evaluation: 'تقييم', assembly: 'جمعية عامة', other: 'أخرى' };
async function grcEvidenceGet(id) {
try { const f = await fileBytes('audit_evidence', id); govSave(f.u, f.name, f.mime);
} catch (e) { toast(e.message); }
}
const GRC_AUD = new Set(['plan', 'charter', 'eng', 'find', 'lists', 'hours', 'ccm', 'creport']), GRC_BOTH = new Set(['dash', 'team']);
VIEWS['#/grc'] = (page, arg, q) => grcView(page, arg, q, 'risk');
VIEWS['#/iaudit'] = (page, arg, q) => grcView(page, arg, q, 'audit');
async function grcView(page, arg, q, sect) {
const direct = !!(S.ta && S.ta.direct);   
const only = direct || grcCasesOnly();
if (!grcOnP() && (!only || sect === 'audit')) { page.innerHTML = tierNote('riyada'); return; }
if (!grcAny() && !only) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة لفرق المخاطر والالتزام والتدقيق الداخلي.'))} <a href="#/mygrc">${esc(tr('مهامي في الحوكمة والالتزام'))}</a></div>`; return; }
const t0 = q && q.get && q.get('t'); if (t0 && !GRC_BOTH.has(t0)) sect = GRC_AUD.has(t0) ? 'audit' : 'risk';
const tab = !grcAny() ? 'cases' : t0 === 'reg' ? 'risk' : t0 || (sect === 'audit' ? 'plan' : 'dash'), base = sect === 'audit' ? '#/iaudit' : '#/grc';
GRC_US = await memberNames();
const owner = has('owner'), adm = has('owner', 'admin'), named = owner && !grcIs('cases') ? await db.get('grc_team', { company_id: 'eq.' + S.cid, area: 'eq.cases', select: 'user_id' }).catch(() => []) : [];
const canCases = direct || grcIs('cases') || (owner && !named.length);   
const TABS0 = !grcAny() ? [['cases', 'البلاغات']] : [['dash', grcAC('اللوحة وتقرير لجنة المراجعة')], ['creport', grcAC('تقارير لجنة المراجعة')], ['find', 'كل الملاحظات'], ['risk', 'سجل المخاطر وشهيتها'], ['losses', 'الحوادث والخسائر'], ['controls', 'الضوابط واختبارها'], ['csa', 'التقييم الذاتي للضوابط'], ['oblig', 'الالتزامات التنظيمية'], ['plan', 'خطة التدقيق السنوية'], ['charter', 'ميثاق التدقيق والجودة'],
['eng', 'ملف عمل التدقيق'], ['lists', 'قوائم التدقيق'], ['hours', 'ساعات المدققين'], ['ccm', 'المراقبة المستمرة'], ['pdpl', 'حماية البيانات الشخصية'], ['bcm', 'استمرارية الأعمال'], ['vendors', 'مخاطر الموردين'], ['ai', 'أنظمة الذكاء الاصطناعي'], ['ethics', 'الهدايا وتعارض المصالح'],
...(canCases ? [['cases', 'البلاغات']] : []), ...(adm ? [['team', 'الفرق والإعدادات']] : [])];
const TABS = !grcAny() ? TABS0 : TABS0.filter(([k]) => GRC_BOTH.has(k) || (sect === 'audit') === GRC_AUD.has(k));
page.innerHTML = `<div class="head"><div><h1>${esc(tr(sect === 'audit' ? 'التدقيق الداخلي' : 'المخاطر والالتزام'))}</h1><div class="muted">${esc(tr(sect === 'audit' ? 'خطة التدقيق السنوية وميثاقه، وملفات المهام وأوراق العمل والعينات، والملاحظات ومتابعتها، والمراقبة المستمرة، وتقارير اللجنة.' : 'سجل المخاطر وشهيتها، والحوادث والخسائر، والضوابط، والالتزامات التنظيمية، وحماية البيانات، واستمرارية الأعمال، والموردون، والبلاغات السرية.'))}</div></div>
      <div class="row">${grcAny() ? `<button type="button" class="btn" id="grclog">${esc(tr('سجل التغييرات'))}</button>` : ''}<a class="btn" href="#/mygrc">${esc(tr('مهامي في الحوكمة والالتزام'))}</a></div></div>
    <nav class="tabs ctabs" style="margin-bottom:12px;flex-wrap:wrap">${TABS.map(([k, t]) => `<a href="${base}?t=${k}" class="${k === tab ? 'on' : ''}">${esc(tr(t))}</a>`).join('')}</nav><div id="grcb"></div>`;
if ($('#grclog', page)) $('#grclog', page).onclick = () => areaLog('grc');
const box = $('#grcb', page), fn = GRC_TABS[tab];
if (!fn) return;

if (sect === 'audit' && !GRC_BOTH.has(tab) && !grcIs('audit') && (await db.get('grc_team', { company_id: 'eq.' + S.cid, area: 'eq.audit', select: 'user_id', limit: 1 }).catch(() => [])).length)
roGate(page, false, 'تطلع على سجلات التدقيق الداخلي دون تعديل: يكتبها فريق التدقيق الذي عيّنه المالك.', null);
try { await fn(box, q); } catch (e) { box.innerHTML = `<div class="err">${esc(e.message)}</div>`; }
}
async function grcCaseDlg(id) {
let c; try { c = await db.rpc('wb_case', { p_id: id }); c.prot = await db.rpc('wb_protected_of', { p_id: id }).catch(() => null); } catch (e) { toast(e.message); return; }
const me = S.session.user.id;
const d = modal(c.no + ' · ' + uT(c.subject), `<p class="small">${lab(WB_CAT, c.category)} · ${lab(WB_RT, c.reporter_type)} · ${esc(tr('استُلم'))} <span class="num">${esc(c.created_on)}</span> · ${esc(tr('هدف الاستلام'))} <span class="num">${esc(c.due_ack)}</span> · ${esc(tr('هدف المعالجة'))} <span class="num">${esc(c.due_resolve)}</span></p>
    ${c.anonymous ? `<p class="small">${bdg('دون اسم')}</p>` : `<p class="small"><b>${esc(tr('المبلّغ'))}:</b> ${esc(uT(c.contact_name) || '')} · <span dir="ltr">${esc(uT(c.contact) || '')}</span></p>`}
    <div class="card" style="white-space:pre-wrap">${esc(uT(c.body))}</div>
    <p class="small">${c.occurred ? esc(tr('متى')) + ': ' + esc(c.occurred) + ' · ' : ''}${c.place ? esc(tr('أين')) + ': ' + esc(uN(c.place)) + ' · ' : ''}${c.people ? esc(tr('الأشخاص المعنيون')) + ': ' + esc(c.people) : ''}</p>
    ${(c.files || []).map(f => `<button type="button" class="btn sm" data-wbf="${f.id}">📎 ${esc(uN(f.name))}</button>`).join(' ')}
    ${(c.exclusions || []).filter(x => x.status === 'pending').map(x => `<div class="note small">${esc(tr('طلب استبعاد معالج'))}: <b>${esc(uN(x.name) || '')}</b> · ${esc(uN(x.reason))} (${esc(x.by || '')}) ${esc(tr('بانتظار قرار المالك أو العضو المستقل في المجلس'))}</div>`).join('')}
    ${c.retaliation ? `<div class="note small">${esc(tr('ذكر المبلّغ أنه تعرض لانتقام بسبب بلاغه.'))}</div>` : ''}
    <h3 style="font-size:15px">${esc(tr('المحادثة مع المبلّغ'))}</h3>${(c.messages || []).map(m => `<div class="small" style="padding:6px 8px;margin:4px 0;border-radius:8px;background:${m.side === 'handler' ? 'var(--soft,#eef)' : 'var(--line,#eee)'}"><b>${esc(tr(m.side === 'handler' ? 'المعالج' : 'المبلّغ'))}</b> <span class="muted num">${esc(m.on)}</span><div style="white-space:pre-wrap">${esc(uT(m.body))}</div></div>`).join('') || `<p class="muted small">${esc(tr('لا توجد رسائل'))}</p>`}
    <div class="row" style="gap:6px;margin-top:6px"><textarea id="gwa" rows="2" maxlength="4000" placeholder="${esc(tr('رد يراه المبلّغ برمزه السري'))}" style="flex:1"></textarea>${grcBtn('gwas', 'إرسال', 1)}</div>
    <h3 style="font-size:15px">${esc(tr('ملاحظات التحقيق الداخلية'))}</h3>${(c.notes || []).map(n => `<div class="small" style="border-bottom:1px solid var(--line);padding:4px 0"><b>${esc(n.by || '')}</b> <span class="muted num">${fdate(n.at)}</span><div style="white-space:pre-wrap">${esc(uT(n.body))}</div></div>`).join('') || `<p class="muted small">${esc(tr('لا توجد ملاحظات'))}</p>`}
    <div class="row" style="gap:6px;margin-top:6px"><textarea id="gwn" rows="2" maxlength="4000" placeholder="${esc(tr('لا يراها المبلّغ'))}" style="flex:1"></textarea>${grcBtn('gwns', 'حفظ')}</div>
    <details class="small" style="margin:8px 0"><summary>${esc(tr('حماية المبلّغ من الانتقام'))}${c.prot ? ': <b>' + esc(uN(c.prot)) + '</b>' : ''}</summary><p class="muted">${esc(tr('اكتب الرقم الوظيفي للمبلّغ المحمي، فينبهك وعد إذا فُتح عليه جزاء أو انتهت خدمته بعد البلاغ. لا يظهر ذلك لغير معالجي هذا البلاغ.'))}</p><div class="row" style="gap:6px"><input id="gwp" maxlength="30" aria-label="${esc(tr('الرقم الوظيفي'))}" placeholder="${esc(tr('الرقم الوظيفي'))}" style="max-width:180px">${grcBtn('gwps', 'حفظ')}</div></details>
    <h3 style="font-size:15px">${esc(tr('القرار'))}</h3><div class="fg">${field('الحالة', `<select id="gwst">${Object.entries(WB_ST).map(([k, v]) => opt(k, tr(v), c.status)).join('')}</select>`)}
      ${field('الخطورة', `<select id="gwsv"><option value="">—</option>${Object.entries(LMH).map(([k, v]) => opt(k, tr(v), c.severity || '')).join('')}</select>`)}
      ${field('المعالج', `<select id="gwh">${none(c.handler_user || '')}${(c.handlers || []).map(h => opt(h.user_id, uN(h.name) || '', c.handler_user || '')).join('')}</select>`)}
      ${field('نتيجة المعالجة', `<textarea id="gwo" rows="2" maxlength="4000">${esc(c.outcome || '')}</textarea>`, 'wide')}</div>
    <div class="row" style="gap:6px;flex-wrap:wrap">${grcBtn('gwup', 'حفظ القرار', 1)}${c.route === 'independent' ? '' : grcBtn('gwx', 'أتنحى عن هذا البلاغ (تعارض مصالح)')}
      <select id="gwxo" ${c.route === 'independent' ? 'hidden' : ''} style="width:auto"><option value="">${esc(tr('استبعاد معالج معني بالبلاغ'))}</option>${(c.handlers || []).filter(h => h.user_id !== me).map(h => opt(h.user_id, uN(h.name) || '', '')).join('')}</select></div>`, { wide: true });
const again = () => { d.close(); grcCaseDlg(id); }, act = (b, fn) => busy(b, async () => { try { await fn(); again(); } catch (e) { toast(e.message); } });
$('#gwas', d).onclick = () => act($('#gwas', d), () => db.rpc('wb_answer', { p_id: id, p_body: $('#gwa', d).value }));
$('#gwps', d).onclick = () => act($('#gwps', d), () => db.rpc('wb_protect', { p_id: id, p_emp_no: $('#gwp', d).value }));
$('#gwns', d).onclick = () => act($('#gwns', d), () => db.rpc('wb_note', { p_id: id, p_body: $('#gwn', d).value }));
$('#gwup', d).onclick = () => act($('#gwup', d), async () => { const h = $('#gwh', d).value; if (h && h !== c.handler_user) await db.rpc('wb_assign', { p_id: id, p_user: h });
await db.rpc('wb_update', { p_id: id, p_status: $('#gwst', d).value, p_severity: $('#gwsv', d).value || null, p_outcome: $('#gwo', d).value }); });
$$('[data-wbf]', d).forEach(b => b.onclick = () => busy(b, async () => { try { const f = await db.rpc('wb_file', { p_file: b.dataset.wbf }), bin = atob(f.data), u = new Uint8Array(bin.length); for (let i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i); govSave(u, f.name, f.mime); } catch (e) { toast(e.message); } }));
$$('[data-wxd]', d).forEach(b => b.onclick = () => act(b, () => db.rpc('wb_exclude_decide', { p_id: b.dataset.wxd, p_ok: !!b.dataset.ok })));
if ($('#gwx', d)) $('#gwx', d).onclick = () => { if (confirm(tr('لن ترى هذا البلاغ بعد التنحي. متابعة؟'))) busy($('#gwx', d), async () => { try { await db.rpc('wb_exclude', { p_id: id, p_user: null }); d.close(); route(); } catch (e) { toast(e.message); } }); };
$('#gwxo', d).onchange = e => { const u = e.target.value; const r = u && prompt(tr('سبب الاستبعاد (يقرره المالك أو العضو المستقل في المجلس)')); if (r) act($('#gwx', d), async () => { await db.rpc('wb_exclude', { p_id: id, p_user: u, p_reason: r }); toast(tr('بانتظار موافقة معالج آخر')); }); };
}
VIEWS['#/mygrc'] = async page => {
if (!grcOnP()) { const g = (await db.get('grc_settings', { company_id: 'eq.' + S.cid, select: 'wb_enabled,wb_token' }).catch(() => []))[0] || {};
page.innerHTML = `${tierNote('riyada')}${g.wb_enabled && g.wb_token ? `<div class="note">${esc(tr('للإبلاغ عن مخالفة بسرية ودون ذكر اسمك'))}: <a href="#/speakup/${esc(g.wb_token)}">${esc(tr('قناة البلاغات'))}</a></div>` : ''}`; return; }
const y = new Date(today()).getFullYear();
const [mf, bell, gifts, coi, drafts, pex, pols, st] = await Promise.all([db.rpc('my_findings', { p_company: S.cid }), db.rpc('grc_bell', { p_company: S.cid }),
S.emp ? db.get('grc_gifts', { employee_id: 'eq.' + S.emp, order: 'occurred_on.desc' }) : [], S.emp ? db.get('grc_coi', { employee_id: 'eq.' + S.emp, year: 'eq.' + y }) : [],
db.get('policy_drafts', { company_id: 'eq.' + S.cid, status: 'eq.in_review', select: 'id,title,body,change_note,approvers,created_by_name' }).catch(() => []),
db.get('policy_exceptions', { company_id: 'eq.' + S.cid, requested_by: 'eq.' + S.session.user.id, order: 'created_at.desc' }).catch(() => []),
db.get('policies', { company_id: 'eq.' + S.cid, active: 'is.true', select: 'id,title', order: 'title' }).catch(() => []), db.get('grc_settings', { company_id: 'eq.' + S.cid, select: 'wb_enabled,wb_token' }).catch(() => [])]);
const me = S.session.user.id, myDrafts = drafts.filter(d => (d.approvers || []).includes(me)), s = st[0] || {};
const votes = myDrafts.length ? await db.get('policy_draft_votes', { user_id: 'eq.' + me, select: 'draft_id,decision' }).catch(() => []) : [];
page.innerHTML = `<div class="head"><div><h1>${esc(tr('مهامي في الحوكمة والالتزام'))}</h1><div class="muted">${esc(tr('ملاحظات التدقيق المسندة إليك، وطلبات المستندات، والإفصاح عن الهدايا وتعارض المصالح، واعتماد مسودات السياسات.'))}</div></div></div>
    ${s.wb_enabled && s.wb_token ? `<div class="note" style="margin-bottom:12px">${esc(tr('للإبلاغ عن مخالفة بسرية ودون ذكر اسمك'))}: <a href="#/speakup/${esc(s.wb_token)}">${esc(tr('قناة البلاغات'))}</a></div>` : ''}
    ${grcCard('mgf', 'ملاحظات التدقيق المسندة إليك', '', mf.findings.map(f => `<div style="border-bottom:1px solid var(--line);padding:8px 0"><b>${esc(uT(f.title))}</b> · ${lab(LMH, f.rating)} · ${bdg(FND_ST[f.status], f.status === 'verifying' ? 'wait' : '')} · ${esc(tr('الموعد'))} ${fdate(f.due)}${f.due && f.due < today() ? ' ' + bdg('متأخر', 'bad') : ''}
      <div class="small muted">${esc(f.engagement)}</div>${f.detail ? `<div class="small" style="white-space:pre-wrap">${esc(uT(f.detail))}</div>` : ''}${f.recommendation ? `<div class="small"><b>${esc(tr('التوصية'))}:</b> ${esc(f.recommendation)}</div>` : ''}
      ${f.verify_note ? `<div class="small note">${esc(tr('ملاحظة المدقق'))}: ${esc(f.verify_note)}</div>` : ''}${f.ext_status === 'requested' ? `<div class="small">${bdg('طلب تمديد', 'wait')} <span class="num">${esc(f.ext_due)}</span></div>` : ''}
      ${f.status !== 'verifying' ? `<div class="row" style="gap:6px;margin-top:6px;flex-wrap:wrap"><button type="button" class="btn sm pri" data-mfr="${f.id}">${esc(tr('الرد وخطة العمل'))}</button><button type="button" class="btn sm" data-mfe="${f.id}">${esc(tr('إرفاق دليل'))}</button>${f.ext_status !== 'requested' ? `<button type="button" class="btn sm" data-mfx="${f.id}">${esc(tr('طلب تمديد'))}</button>` : ''}</div>` : ''}</div>`).join('') || `<p class="muted small">${esc(tr('لا توجد ملاحظات مسندة إليك'))}</p>`)}
    ${mf.requests.length ? grcCard('mgr', 'طلبات المستندات من المدققين', '', mf.requests.map(r => `<div style="border-bottom:1px solid var(--line);padding:8px 0"><div>${esc(uT(r.text))}</div><div class="small muted">${esc(r.engagement)} · ${esc(tr('الموعد'))} ${fdate(r.due)}</div><button type="button" class="btn sm pri" data-mrr="${r.id}">${esc(tr('الرد'))}</button></div>`).join('')) : ''}
    ${myDrafts.length ? grcCard('mgd', 'مسودات سياسات بانتظار اعتمادك', '', myDrafts.map(d => { const v = votes.find(x => x.draft_id === d.id); return `<div style="border-bottom:1px solid var(--line);padding:8px 0"><b>${esc(uT(d.title))}</b> <span class="small muted">${esc(uT(d.created_by_name) || '')}</span>${d.change_note ? `<div class="small muted">${esc(d.change_note)}</div>` : ''}
      <details class="small"><summary>${esc(tr('النص'))}</summary><div style="white-space:pre-wrap">${esc(uT(d.body))}</div></details>${v ? bdg(v.decision === 'approve' ? 'اعتمدت' : 'رفضت', v.decision === 'approve' ? 'ok' : 'bad') : ''}
      <div class="row" style="gap:6px;margin-top:6px"><button type="button" class="btn sm pri" data-mdv="${d.id}" data-ok="1">${esc(tr('اعتماد'))}</button><button type="button" class="btn sm" data-mdv="${d.id}" data-ok="">${esc(tr('رفض'))}</button></div></div>`; }).join('')) : ''}
    ${S.emp ? grcCard('mgg', 'الهدايا والضيافة', grcBtn('mggn', '+ إفصاح عن هدية', 1), tbl([{ t: 'الرقم', h: g => `<span class="num">${esc(g.no || '')}</span>` }, { t: 'الهدية', h: g => lab(GIFT_D, g.direction) + ' · ' + esc(uT(g.counterparty)) },
{ t: 'القيمة', r: 1, h: g => money(g.value) }, { t: 'الحالة', h: g => lab(GIFT_ST, g.status) + (g.decision_note ? `<div class="small muted">${esc(uN(g.decision_note))}</div>` : '') }], gifts, { empty: 'لم تفصح عن هدايا' })) : ''}
    ${S.emp && (bell.coi_due || coi.length) ? grcCard('mgc', tr('إفصاح تعارض المصالح') + ' ' + y, grcBtn('mgcn', coi.length ? 'تحديث' : 'تقديم الإفصاح', !coi.length), coi.length ? `<p class="small">${coi[0].has_conflict ? bdg('أفصحت عن تعارض', 'wait') : bdg('لا تعارض', 'ok')} <span class="num small muted">${fdate(coi[0].signed_at)}</span></p>` : `<p class="small">${bdg('مطلوب منك هذه السنة لأن وظيفتك من المناصب الحساسة', 'bad')}</p>`) : ''}
    ${grcCard('mgx', 'طلبات الاستثناء من السياسات', grcBtn('mgxn', '+ طلب استثناء'), tbl([{ t: 'السياسة', h: x => esc(uT((pols.find(p => p.id === x.policy_id) || {}).title) || '') + (x.scope ? `<div class="small muted">${esc(uT(x.scope))}</div>` : '') },
{ t: 'المدة', h: x => `<span class="num">${esc(x.valid_from)} – ${esc(x.valid_to)}</span>` }, { t: 'الحالة', h: x => bdg({ requested: 'بانتظار القرار', approved: 'موافق عليه', rejected: 'مرفوض' }[x.status], x.status === 'approved' ? 'ok' : x.status === 'rejected' ? 'bad' : 'wait') + (x.note ? `<div class="small muted">${esc(uN(x.note))}</div>` : '') }], pex, { empty: 'لا توجد طلبات' }))}`;
const F = id => mf.findings.find(f => f.id === id);
$$('[data-mfr]', page).forEach(b => b.onclick = () => { const f = F(b.dataset.mfr);
dlg(uT(f.title), `<div class="fg">${field('خطة العمل', `<textarea name="plan" rows="3" maxlength="4000">${esc(f.action_plan || '')}</textarea>`, 'wide')}${field('رد الإدارة', `<textarea name="resp" rows="2" maxlength="4000">${esc(f.response || '')}</textarea>`, 'wide')}
      ${field('ما تم ودليل المعالجة', `<textarea name="ev" rows="2" maxlength="4000">${esc(f.evidence || '')}</textarea>`, 'wide')}<label class="row" style="gap:8px"><input type="checkbox" name="sub" style="width:auto"> ${esc(tr('عولجت الملاحظة: أطلب التحقق والإغلاق من المدقق'))}</label></div>`,
async x => { await db.rpc('finding_respond', { p_id: f.id, p_plan: x.plan, p_response: x.resp, p_evidence: x.ev, p_submit: !!x.sub }); toast(tr('تم الحفظ')); }, { wide: true }); });
$$('[data-mfe]', page).forEach(b => b.onclick = () => dlg(tr('إرفاق دليل'), `<div class="fg">${field('العنوان', inp('t', '', 'maxlength="200"'))}${field('الملف', '<input type="file" name="f" required>')}</div>`,
async () => { const fl = $('#mform').f.files[0], data = await grcFile(fl); await db.rpc('finding_evidence_add', { p_id: b.dataset.mfe, p_title: $('#mform').t.value, p_name: fl.name, p_mime: fl.type || null, p_data: data }); toast(tr('رُفع المستند')); }));
$$('[data-mfx]', page).forEach(b => b.onclick = () => dlg(tr('طلب تمديد'), `<div class="fg">${field('الموعد الجديد', '<input type="date" name="d" required>')}${field('السبب', '<textarea name="r" rows="2" maxlength="1000" required></textarea>', 'wide')}</div>`,
async x => { await db.rpc('finding_extend', { p_id: b.dataset.mfx, p_due: x.d, p_reason: x.r }); toast(tr('أُرسل الطلب')); }));
$$('[data-mrr]', page).forEach(b => b.onclick = () => dlg(tr('الرد'), `<div class="fg">${field('الرد', '<textarea name="r" rows="3" maxlength="4000"></textarea>', 'wide')}${field('المستند (اختياري)', '<input type="file" name="f">')}</div>`,
async x => { const fl = $('#mform').f.files[0], data = fl ? await grcFile(fl) : null; await db.rpc('doc_request_reply', { p_id: b.dataset.mrr, p_reply: x.r, p_name: fl ? fl.name : null, p_mime: fl ? fl.type || null : null, p_data: data }); toast(tr('أُرسل')); }));
$$('[data-mdv]', page).forEach(b => b.onclick = () => { const ok = !!b.dataset.ok;
dlg(tr(ok ? 'اعتماد' : 'رفض'), `<div class="fg">${field('ملاحظة', `<textarea name="n" rows="2" maxlength="2000" ${ok ? '' : 'required'}></textarea>`, 'wide')}</div>`, async x => { const r = await db.rpc('policy_draft_vote', { p_draft: b.dataset.mdv, p_ok: ok, p_note: x.n }); toast(tr(r === 'approved' ? 'اكتمل اعتماد المسودة' : 'سُجّل قرارك')); }); });
if ($('#mggn', page)) $('#mggn', page).onclick = () => dlg(tr('إفصاح عن هدية'), `<div class="fg">${field('النوع', `<select name="d">${Object.entries(GIFT_D).map(([k, v]) => opt(k, tr(v), 'received')).join('')}</select>`)}
      ${field('الجهة أو الشخص', inp('c', '', 'maxlength="200" required'))}${field('الوصف', '<textarea name="ds" rows="2" maxlength="1000" required></textarea>', 'wide')}${field('القيمة التقديرية', '<input type="number" name="v" min="0" step="any" value="0">')}
      ${field('التاريخ', `<input type="date" name="o" value="${today()}" required>`)}</div>`,
async x => { const n = await db.rpc('gift_declare', { p_company: S.cid, p: { direction: x.d, counterparty: x.c, description: x.ds, value: x.v, occurred_on: x.o } }); toast(tr('سُجّل الإفصاح') + ' ' + n); });
if ($('#mgcn', page)) $('#mgcn', page).onclick = () => { const c = coi[0];
dlg(tr('إفصاح تعارض المصالح') + ' ' + y, `<div class="fg"><label class="row" style="gap:8px"><input type="radio" name="c" value="no" style="width:auto" ${c && !c.has_conflict ? 'checked' : ''}> ${esc(tr('أقر بعدم وجود أي مصلحة تتعارض مع عملي'))}</label>
      <label class="row" style="gap:8px"><input type="radio" name="c" value="yes" style="width:auto" ${c && c.has_conflict ? 'checked' : ''}> ${esc(tr('توجد مصلحة أفصح عنها'))}</label>
      ${field('تفاصيل التعارض', `<textarea name="det" rows="3" maxlength="4000">${esc(c ? c.details || '' : '')}</textarea>`, 'wide')}${field('الأطراف ذات العلاقة (شركات أو أقارب يتعاملون مع المنشأة)', `<textarea name="rel" rows="2" maxlength="2000">${esc(c ? c.related || '' : '')}</textarea>`, 'wide')}</div>`,
async () => { const Fm = $('#mform'); await db.rpc('coi_declare', { p_company: S.cid, p_conflict: coiPick(Fm), p_details: Fm.det.value, p_related: Fm.rel.value }); toast(tr('سُجّل الإفصاح')); }, { ok: tr('توقيع وإرسال'), wide: true }); };
$('#mgxn', page).onclick = () => policyExceptionForm(pols);
await myGrc7(page);   
if (typeof myGrc8 === 'function') await myGrc8(page);   
{ const el = document.createElement('div'); page.append(el); await VIEWS['#/aireg'](el, 'mine').catch(e => { el.innerHTML = `<div class="err">${esc(e.message)}</div>`; }); }   
};
async function wbClean(f) {
if (f.size > 12 * 1048576) throw new Error(tr('الملف كبير'));
if (/^image\//.test(f.type)) { const u = URL.createObjectURL(f); try { const im = new Image(); im.src = u; await im.decode(); const k = Math.min(1, 2000 / Math.max(im.naturalWidth, im.naturalHeight)), c = document.createElement('canvas'); c.width = Math.round(im.naturalWidth * k); c.height = Math.round(im.naturalHeight * k); const g = c.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, c.width, c.height); g.drawImage(im, 0, 0, c.width, c.height);
return { name: tr('صورة') + '.jpg', mime: 'image/jpeg', data: c.toDataURL('image/jpeg', 0.85).split(',')[1] }; } finally { URL.revokeObjectURL(u); } }
if (f.type !== 'application/pdf' || f.size > 3 * 1048576) throw new Error(tr('ملف PDF حتى 3 ميجابايت'));
return { name: tr('مستند') + '.pdf', mime: 'application/pdf', data: await blobB64(f) };
}
async function policyAckDo(p, done) {
if (!p.quiz || !p.quiz.length) { await db.rpc('policy_ack', { p_policy: p.id, p_answers: null }); done(); return; }
dlg(tr('اختبار فهم السياسة'), `<div class="fg">${p.quiz.map((qq, i) => `<div class="wide"><b>${i + 1}. ${esc(qq.q)}</b>${qq.options.map((o, j) => `<label class="row small" style="gap:8px"><input type="radio" name="q${i}" value="${j}" style="width:auto" required> ${esc(o)}</label>`).join('')}</div>`).join('')}</div>`,
async f => { const ans = p.quiz.map((qq, i) => f['q' + i] == null || f['q' + i] === '' ? null : String(f['q' + i])); const r = await db.rpc('policy_ack', { p_policy: p.id, p_answers: ans }); toast(tr('اجتزت الاختبار') + (r && r.score != null ? ' ' + r.score + '%' : '')); done(); }, { ok: tr('إرسال الإجابات والإقرار'), wide: true });
}
async function policyHistoryDlg(p) {
let h; try { h = await db.rpc('policy_history', { p_policy: p.id }); } catch (e) { toast(e.message); return; }
modal(tr('سجل إصدارات السياسة') + ' · ' + uT(p.title), `${(h.versions || []).map(v => `<details style="border-bottom:1px solid var(--line);padding:6px 0" ${v.version === h.current ? 'open' : ''}><summary>${esc(tr('الإصدار'))} <b class="num">${v.version}</b> ${v.status === 'current' ? bdg('الحالي', 'ok') : bdg('سابق')}
      <span class="small muted num">${fdate(v.published_at)}</span> · ${esc(tr('أقر به'))} <b class="num">${v.acks}</b>${v.approved_by ? ' · ' + esc(tr('اعتمده')) + ' ' + esc(v.approved_by) : ''}</summary>${v.note ? `<p class="small muted">${esc(uN(v.note))}</p>` : ''}<div class="small" style="white-space:pre-wrap">${esc(uT(v.body))}</div></details>`).join('')}
    <h3 style="font-size:15px">${esc(tr('الإقرارات بكل إصدار'))}</h3>${tbl([{ t: 'الموظف', h: a => esc(uT(a.emp)) + ` <span class="small muted num">${esc(a.emp_no || '')}</span>` }, { t: 'الإصدار', r: 1, h: a => String(a.version) }, { t: 'السنة', r: 1, h: a => a.year ? String(a.year) : '—' },
{ t: 'التاريخ', h: a => fdate(a.at) }, { t: 'الاختبار', r: 1, h: a => a.score == null ? '—' : a.score + '%' }], h.acks || [], { empty: 'لا توجد إقرارات' })}`, { wide: true });
}
async function policySettingsDlg(p) {
const [deps, keys] = await Promise.all([db.get('departments', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => []), db.get('policy_quiz_keys', { policy_id: 'eq.' + p.id }).catch(() => [])]);
const key = (keys[0] || {}).answers || [], qs0 = (p.quiz || []).map((qq, i) => qq.q + '\n' + qq.options.map((o, j) => (key[i] === j ? '* ' : '') + o).join('\n')).join('\n\n');
dlg(tr('الاستهداف والاختبار') + ' · ' + uT(p.title), `<div class="fg"><div class="wide"><b>${esc(tr('الإدارات المستهدفة (بلا اختيار = كل الموظفين)'))}</b><div class="row" style="gap:10px;flex-wrap:wrap">${deps.map(dp => `<label class="small"><input type="checkbox" name="d_${dp.id}" style="width:auto" ${(p.target_depts || []).includes(dp.id) ? 'checked' : ''}> ${esc(uN(dp.name))}</label>`).join('') || esc(tr('لا توجد إدارات'))}</div></div>
      <label class="row wide" style="gap:8px"><input type="checkbox" name="y" style="width:auto" ${p.ack_yearly ? 'checked' : ''}> ${esc(tr('يُطلب الإقرار كل سنة (مثل مدونة السلوك)'))}</label>
      ${field('اختبار الفهم (سؤال في أول سطر ثم الخيارات، وضع * قبل الإجابة الصحيحة، وسطر فارغ بين الأسئلة)', `<textarea name="q" rows="8" maxlength="6000">${esc(qs0)}</textarea>`, 'wide')}</div>
    <p class="small muted">${esc(tr('حتى 10 أسئلة، ويلزم 80% للإقرار. الإجابات الصحيحة لا تصل إلى الموظفين.'))}</p>`,
async f => { const ds = deps.filter(dp => f['d_' + dp.id]).map(dp => dp.id);
const quiz = String(f.q || '').split(/\n\s*\n/).map(b => b.split('\n').map(x => x.trim()).filter(Boolean)).filter(b => b.length).map(b => { const opts = b.slice(1); const ans = opts.findIndex(o => o.startsWith('*'));
return { q: b[0], options: opts.map(o => o.replace(/^\*\s*/, '')), answer: ans }; });
if (quiz.some(qq => qq.answer < 0)) throw new Error(tr('حدد الإجابة الصحيحة لكل سؤال'));
await db.rpc('policy_settings_set', { p_policy: p.id, p_depts: ds, p_yearly: !!f.y, p_quiz: quiz }); toast(tr('تم الحفظ')); }, { wide: true });
}
async function policyDraftsDlg(pols, seed) {   
const [ds, vs] = await Promise.all([db.get('policy_drafts', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), db.get('policy_draft_votes', { company_id: 'eq.' + S.cid })]);
GRC_US = GRC_US.length ? GRC_US : await memberNames();
const D_ST = { draft: 'مسودة', in_review: 'قيد الاعتماد', approved: 'معتمدة، جاهزة للنشر', rejected: 'مرفوضة', published: 'منشورة' };
const d = modal(tr('مسودات السياسات'), `<p class="small muted">${esc(tr('تُصاغ السياسة أو تعديلها كمسودة، ثم يعتمدها كل المعتمدين المختارين، ثم تُنشر إصدارا جديدا. تبقى الإقرارات السابقة محفوظة مع إصدارها.'))}</p>
    ${tbl([{ t: 'المسودة', h: x => esc(uT(x.title)) + `<div class="small muted">${x.policy_id ? esc(tr('تعديل')) + ': ' + esc(uT((pols.find(p => p.id === x.policy_id) || {}).title) || '') : esc(tr('سياسة جديدة'))}</div>` },
{ t: 'المعتمدون', h: x => (x.approvers || []).map(u => { const v = vs.find(z => z.draft_id === x.id && z.user_id === u); return esc(uName(u) || '') + (v ? ' ' + (v.decision === 'approve' ? '✓' : '✗') : ''); }).join('، ') || '—' },
{ t: 'الحالة', h: x => bdg(D_ST[x.status], x.status === 'approved' ? 'ok' : x.status === 'rejected' ? 'bad' : 'wait') }], ds, { onRow: true, empty: 'لا توجد مسودات' })}
    <div class="row" style="margin-top:8px">${grcBtn('pdn', '+ مسودة', 1)} ${grcBtn('pdai', 'قالب: سياسة استخدام الذكاء الاصطناعي')}</div>`, { wide: true });
const form = (x, sd) => { d.close(); const v = x || sd || {};
dlg(x ? uT(x.title) : tr('مسودة سياسة'), `<div class="fg">${field('السياسة', `<select name="p">${none(v.policy_id || '', tr('سياسة جديدة'))}${pols.map(p => opt(p.id, uT(p.title), v.policy_id || '')).join('')}</select>`)}
        ${field('العنوان', inp('title', v.title || '', 'required maxlength="200"'))}${field('العنوان بالإنجليزية', inp('title_en', v.title_en || '', 'dir="ltr" maxlength="200"'))}
        ${field('النص', `<textarea name="body" rows="8">${esc(v.body || '')}</textarea>`, 'wide')}${field('النص بالإنجليزية (اختياري)', `<textarea name="body_en" rows="4" dir="ltr">${esc(v.body_en || '')}</textarea>`, 'wide')}
        ${field('ما الذي تغيّر', `<textarea name="note" rows="2" maxlength="2000">${esc(v.change_note || '')}</textarea>`, 'wide')}
        ${x && x.status !== 'published' ? `<div class="wide"><b>${esc(tr('المعتمدون'))}</b><div class="row" style="gap:10px;flex-wrap:wrap">${GRC_US.map(u => `<label class="small"><input type="checkbox" name="a_${u.user_id}" style="width:auto" ${(x.approvers || []).includes(u.user_id) ? 'checked' : ''}> ${esc(uN(u.name))}</label>`).join('')}</div></div>
          <label class="row wide" style="gap:8px"><input type="checkbox" name="send" style="width:auto"> ${esc(tr('إرسال للمعتمدين'))}</label>` : ''}
        ${x && x.status === 'approved' ? `<label class="row wide" style="gap:8px"><input type="checkbox" name="pub" style="width:auto"> ${esc(tr('نشر المسودة إصدارا جديدا'))}</label>` : ''}</div>`,
async f => { if (x && x.status === 'approved' && f.pub) { await db.rpc('policy_draft_publish', { p_draft: x.id }); toast(tr('نُشرت السياسة')); return; }
const id = await db.rpc('policy_draft_save', { p_company: S.cid, p_draft: x ? x.id : null, p_policy: blank(f.p), p_title: f.title, p_title_en: blank(f.title_en), p_body: f.body, p_body_en: blank(f.body_en), p_note: blank(f.note) });
if (f.send) await db.rpc('policy_draft_submit', { p_draft: id, p_approvers: GRC_US.filter(u => f['a_' + u.user_id]).map(u => u.user_id) }); toast(tr('تم الحفظ')); }, { wide: true }); };
$('#pdn', d).onclick = () => form(null); on7(d, '#pdai', () => form(null, AI_POLICY)); if (seed) return form(null, seed);
bindRows(d, ds, x => x.status === 'published' ? null : form(x));
}
async function policyExceptionsDlg(pols) {
const [xs, em] = await Promise.all([db.get('policy_exceptions', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), namesMap()]);
const d = modal(tr('الاستثناءات من السياسات'), tbl([{ t: 'السياسة', h: x => esc(uT((pols.find(p => p.id === x.policy_id) || {}).title) || '') + (x.scope ? `<div class="small muted">${esc(uT(x.scope))}</div>` : '') },
{ t: 'الموظف', h: x => esc(x.employee_id && em[x.employee_id] ? uT(em[x.employee_id].full_name) : x.requested_by_name || '') }, { t: 'السبب', h: x => esc(uN(x.reason)) }, { t: 'المدة', h: x => `<span class="num">${esc(x.valid_from)} – ${esc(x.valid_to)}</span>` },
{ t: 'القرار', h: x => x.status === 'requested' ? `<button type="button" class="btn sm pri" data-pxa="${x.id}">${esc(tr('موافقة'))}</button> <button type="button" class="btn sm" data-pxr="${x.id}">${esc(tr('رفض'))}</button>` : bdg(x.status === 'approved' ? 'موافق عليه' : 'مرفوض', x.status === 'approved' ? (x.valid_to < today() ? '' : 'ok') : 'bad') + (x.decided_by_name ? `<div class="small muted">${esc(uT(x.decided_by_name))}</div>` : '') }],
xs, { empty: 'لا توجد طلبات' }), { wide: true });
const dec = ok => b => b.onclick = () => { const n = ok ? null : prompt(tr('سبب الرفض')); if (!ok && !n) return; busy(b, async () => { try { await db.rpc('policy_exception_decide', { p_id: b.dataset.pxa || b.dataset.pxr, p_ok: ok, p_note: n }); d.close(); policyExceptionsDlg(pols); } catch (e) { toast(e.message); } }); };
$$('[data-pxa]', d).forEach(dec(true)); $$('[data-pxr]', d).forEach(dec(false));
}
async function govMinutesTab(box, bodies) {
const ms = await db.get('gov_meetings', { company_id: 'eq.' + S.cid, status: 'eq.held', order: 'at.desc', limit: 100 }), bn = id => (bodies.find(b => b.id === id) || {}).name || '—';
box.innerHTML = grcCard('gmm', 'اعتماد المحاضر', '', tbl([{ t: 'الاجتماع', h: m => `<span class="num">${esc(m.no || '')}</span> <b>${esc(bn(m.body_id))}</b> <span class="num small">${esc(atLocal(m.at).replace('T', ' '))}</span>` },
{ t: 'المحضر', h: m => m.minutes ? bdg(...MIN_ST[m.minutes_status || 'draft']) + (m.minutes_round ? ` <span class="small muted">${esc(tr('الجولة'))} <span class="num">${m.minutes_round}</span></span>` : '') : bdg('لم يُكتب', 'bad') }], ms, { onRow: true, empty: 'لا توجد اجتماعات منعقدة' })
+ `<p class="small muted">${esc(tr('يُعرض المحضر على الأعضاء فيعلّقون ويعتمدون ويوقّعون من بوابة المجلس أو رابطهم الخاص. تعديل النص أو الحضور أو القرارات أثناء العرض يعيده مسودة، وبعد الاعتماد النهائي يُقفل، والتصحيح بإصدار جديد مرتبط به.'))}</p>`);
bindRows($('#gmm', box), ms, m => { location.hash = '#/gov?t=meeting&id=' + m.id; });   
}
async function govCalendarTab(box, bodies) {
const y = new Date(today()).getFullYear(), [cal, done, al] = await Promise.all([db.get('gov_calendar', { company_id: 'eq.' + S.cid, order: 'month,day.nullsfirst' }), db.get('gov_calendar_done', { company_id: 'eq.' + S.cid, year: 'eq.' + y }),
db.rpc('gov_extra_alerts', { p_company: S.cid })]);
const bn = id => (bodies.find(b => b.id === id) || {}).name || '—', today0 = today();
box.innerHTML = ((al.members_ending || []).length ? grcCard('gcae', 'عضويات تنتهي خلال 60 يوما', '', al.members_ending.map(x => `<div class="small">${esc(uN(x.name))} · ${esc(uT(x.body))} · <span class="num">${esc(x.until)}</span></div>`).join('')) : '')
+ grcCard('gca', tr('التقويم السنوي للمجلس واللجان') + ' ' + y, grcBtn('gcan', '+ بند', 1), tbl([{ t: 'الشهر', r: 1, h: c => String(c.month) + (c.day ? '/' + c.day : '') }, { t: 'البند', h: c => esc(uT(c.title)) + `<div class="small muted">${lab(GCAL_K, c.kind)}${c.body_id ? ' · ' + esc(bn(c.body_id)) : ''}${c.owner_name ? ' · ' + esc(uN(c.owner_name)) : ''}</div>` },
{ t: tr('السنة') + ' ' + y, h: c => { const dn = done.find(x => x.calendar_id === c.id); return dn ? bdg('تم', 'ok') + ` <span class="small muted num">${esc(dn.done_on)}</span>` : `<button type="button" class="btn sm" data-gcd="${c.id}">${esc(tr('تم'))}</button>` + (c.month < +today0.slice(5, 7) ? ' ' + bdg('متأخر', 'bad') : ''); } }],
cal.filter(c => c.active), { onRow: true, empty: 'أضف الاجتماعات الدورية والتقارير والإفصاحات المطلوبة خلال السنة' }) + `<p class="small muted">${esc(tr('وعد لا يحدد عدد الاجتماعات الإلزامية ولا مواعيدها: أدخلها من نظام الشركات ولوائح الجهة المنظمة لنشاطك ونظام المنشأة الأساس.'))}</p>`)
+ grcCard('gch', 'مواثيق المجالس واللجان', '', tbl([{ t: 'المجلس أو اللجنة', h: b => esc(uN(b.name)) }, { t: 'الإصدار', r: 1, h: b => String(b.charter_version || 0) },
{ t: 'الاعتماد', h: b => b.charter ? (b.charter_approved_on ? bdg('معتمد', 'ok') + ` <span class="small num">${esc(b.charter_approved_on)}</span>` : bdg('بانتظار الاعتماد', 'wait')) : bdg('لا يوجد ميثاق', 'bad') },
{ t: 'المراجعة', h: b => fdate(b.charter_review_on) + (b.charter_review_on && b.charter_review_on <= today0 ? ' ' + bdg('حان', 'bad') : '') }], bodies, { onRow: true, empty: 'لا توجد مجالس أو لجان' }));
const cForm = c => grcForm('gov_calendar', 'بند التقويم', [['title', 'البند', 'text', { req: 1, wide: 1 }], ['kind', 'النوع', 'sel', { m: GCAL_K, def: 'meeting' }], ['body_id', 'المجلس أو اللجنة', 'opt', { m: Object.fromEntries(bodies.map(b => [b.id, b.name])) }],
['month', 'الشهر', 'num', { min: 1, mx: 12, req: 1 }], ['day', 'اليوم', 'num', { min: 1, mx: 31 }], ['owner_name', 'المسؤول', 'text', { max: 150 }], ['notes', 'ملاحظات', 'area', { max: 1000 }], ['active', 'نشط', 'chk', { def: true }]], c);
$('#gcan', box).onclick = () => cForm(null);
bindRows($('#gca', box), cal.filter(c => c.active), cForm);
$$('[data-gcd]', box).forEach(b => b.onclick = e => { e.stopPropagation(); busy(b, async () => { try { await db.ins('gov_calendar_done', { calendar_id: b.dataset.gcd, company_id: S.cid, year: y }); route(); } catch (er) { toast(er.message); } }); });
bindRows($('#gch', box), bodies, b => { const d = grcForm('gov_bodies', 'الميثاق', [['charter', 'نص الميثاق', 'area', { max: 20000, rows: 10 }], ['charter_review_on', 'موعد المراجعة', 'date']], b, { note: 'تغيير النص يرفع رقم الإصدار ويلغي الاعتماد السابق.' });
if (b.charter && !b.charter_approved_on) $('#mform .fg', d).insertAdjacentHTML('afterend', `<div class="row">${grcBtn('gcha', 'اعتماد الميثاق الحالي', 1)}</div>`);
const a = $('#gcha', d); if (a) a.onclick = () => busy(a, async () => { try { await db.rpc('gov_charter_approve', { p_body: b.id }); d.close(); route(); } catch (e) { toast(e.message); } }); });
}
async function boardMinutesCard(el) {
if (!el) return;
const ms = await db.rpc('my_minutes', { p_company: S.cid }).catch(() => []);
if (!ms.length) return;
el.innerHTML = grcCard('bmm', 'محاضر بانتظار اعتمادك وتوقيعك', '', ms.map(m => `<div style="border-bottom:1px solid var(--line);padding:8px 0"><b>${esc(uT(m.body))}</b> · <span class="num">${esc(atLocal(m.at).replace('T', ' '))}</span> ${m.signed ? bdg('وقّعت', 'ok') : m.approved ? bdg('اعتمدت', 'ok') : ''}
    <div class="row" style="gap:6px;margin-top:6px">${m.signed ? '' : `<button type="button" class="btn sm pri" data-bma="${m.id}" data-a="sign">${esc(tr('قراءة وتوقيع'))}</button>`}<button type="button" class="btn sm" data-bma="${m.id}" data-a="comment">${esc(tr('ملاحظة'))}</button></div></div>`).join(''));
minutesBind(el, '[data-bma]', 'bma', ms, (id, a, n, nm, sg) => db.rpc('gov_minutes_act', { p_meeting: id, p_action: a, p_note: n, p_name: nm, p_sign: sg }), route);
}
