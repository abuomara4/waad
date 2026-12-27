void 's';
async function recipientsBox(box) {
if (!box) return;
let list = [];
let sug = [], own = [];
try { [list, sug, own] = await Promise.all([db.rpc('report_recipients_list', { p_company: S.cid }), db.rpc('report_managers_suggest', { p_company: S.cid }).catch(() => []), db.rpc('report_own_depts', { p_company: S.cid }).catch(() => [])]); } catch (e) { box.innerHTML = `<div class="err">${esc(e.message)}</div>`; return; }
const on = list.filter(r => r.active);

own = own || []; const SEC = [...RPT_SEC, ...own.map(o => [o.k, (LANG === 'en' && o.name_en) || uN(o.name)])]; sug = [...(sug || []), ...own.filter(o => o.head).map(o => ({ section: o.k, user_id: o.head }))];



const UND = { purch: 'fin', stock: 'fin', recruit: 'hr', train: 'hr' }, under = k => !!UND[k], ORD = ['hr', 'recruit', 'train', 'fin', 'purch', 'stock'], ordOf = k => (ORD.indexOf(k) + 1) || 9;
const dps = [...SEC].sort((a, b) => ordOf(a[0]) - ordOf(b[0])).filter(([k]) => k !== 'exec' && k !== 'forecast' && (!RPT_MOD[k] || modOn(RPT_MOD[k]))), whoGets = k => on.filter(r => (r.sections || []).includes(k)), whoSug = k => { const g = sug.find(x => x.section === k); return g && list.find(r => r.user_id === g.user_id); };
const free = dps.filter(([k]) => !whoGets(k).length && whoSug(k));
box.innerHTML = `<b>${esc(tr('تقرير كل إدارة لمديرها'))}</b>
    <div class="small muted" style="margin:2px 0 8px">${esc(tr('حدد من يصله تقرير كل إدارة: تقرير المالية للمدير المالي، والموارد البشرية لمديرها، وهكذا. يصل كل مدير تقرير إدارته فقط بأرقامها وما يحتاج متابعته فيها. ومن يدير أكثر من إدارة يصله تقرير مستقل لكل واحدة.'))}</div>
    <input type="search" id="rdsq" placeholder="${esc(tr('ابحث باسم الإدارة'))}" aria-label="${esc(tr('ابحث باسم الإدارة'))}" autocomplete="off" style="margin-bottom:8px">
    <div class="tablewrap"><table id="rdept"><thead><tr><th>${esc(tr('الإدارة'))}</th><th>${esc(tr('يصل تقريرها إلى'))}</th><th></th></tr></thead><tbody>${dps.map(([k, t]) => { const g = whoGets(k), s = whoSug(k); return `<tr><td${under(k) ? ' style="padding-inline-start:28px"' : ''}>${under(k) ? '↳ ' : ''}<b>${esc(tr(t))}</b></td>
      <td class="small">${g.length ? g.map(r => `<span data-nt>${esc(r.name)}</span>${r.email ? '' : ' <span class="bad">(' + esc(tr('لا يوجد بريد')) + ')</span>'}`).join(xT('، ', ', ')) : under(k) && whoGets(UND[k]).length ? `<span class="muted">${esc(tr(UND[k] === 'fin' ? 'ضمن تقرير المالية' : 'ضمن تقرير الموارد البشرية'))}</span>` : s ? `<span class="muted">${esc(tr('المقترح'))}: <span data-nt>${esc(s.name)}</span></span>` : `<span class="muted">${esc(tr('لم يُحدد'))}</span>`}</td>
      <td><button type="button" class="btn sm" data-rdep="${k}">${esc(tr(g.length ? 'تعديل' : 'تعيين المستلم'))}</button></td></tr>`; }).join('')}</tbody></table></div>
    ${free.length ? `<button type="button" class="btn sm pri" id="rdsug" style="margin-top:8px">${esc(tr('تعيين المقترحين'))} (${free.length})</button>` : ''}`;
const kbox = ks => `<h4 style="margin:12px 0 6px">${esc(tr('التقارير التي تصله'))}</h4><div class="row" style="flex-wrap:wrap;gap:6px 14px">${RPT_KS.map(([k, t]) => `<label class="row small" style="gap:5px"><input type="checkbox" data-rdk="${k}" style="width:auto" ${ks.includes(k) ? 'checked' : ''}> ${esc(tr(t))}</label>`).join('')}</div>
      <p class="small muted">${esc(tr('من يصله تقرير آخر من قبل يبقى على مواعيده، وتعدّلها من القائمة التي فوق.'))}</p>`, RDK = ['day', 'week', 'month'], kval = d => $$('[data-rdk]', d).filter(x => x.checked).map(x => x.dataset.rdk);
$('#rdsq', box).oninput = e => $$('#rdept tbody tr', box).forEach(x => { x.hidden = !arHit(x.textContent, e.target.value); });
$$('[data-rdep]', box).forEach(b => b.onclick = () => {
const k = b.dataset.rdep, cur = whoGets(k).map(r => r.user_id), s = whoSug(k), pick = new Set(cur.length ? cur : s ? [s.user_id] : []);
const ord = [...list].sort((x, y) => pick.has(y.user_id) - pick.has(x.user_id) || (x.role === 'employee') - (y.role === 'employee') || String(x.name).localeCompare(String(y.name)));
const d = modal(tr('تقرير') + ' ' + tr(SEC.find(x => x[0] === k)[1]), `<input type="search" id="rdq" placeholder="${esc(tr('ابحث بالاسم'))}" aria-label="${esc(tr('ابحث بالاسم'))}"><div id="rdl" style="max-height:260px;overflow:auto;margin-top:8px"></div>
      ${k === 'legal' || k === 'grc' || k === 'it' ? `<p class="small muted">${esc(tr('أعداد فقط: لا تظهر القضايا السرية ولا البلاغات.'))}</p>` : ''}<div id="rdw"></div>${kbox(RDK)}`, { onOk: async () => {
await warn(); c96Agree(d);
await db.rpc('report_section_assign', { p_company: S.cid, p_section: k, p_users: [...pick], p_kinds: kval(d) }); toast(tr('تم الحفظ')); recipientsBox(box); if (box.onsaved) box.onsaved(); } });

const warn = async () => { const out = []; for (const u of pick) if (!cur.includes(u) && await c96Outside(u, k)) out.push(u); const w = $('#rdw', d), was = w.dataset.o === out.join() && ($('#rtok', d) || {}).checked; w.dataset.o = out.join();
w.innerHTML = out.length ? c96Warn([tr(SEC.find(x => x[0] === k)[1])], out.map(u => (list.find(r => r.user_id === u) || {}).name || '—'), was) : ''; };
const draw = () => { const q = $('#rdq', d).value, hit = ord.filter(r => arHit(r.name, q));
$('#rdl', d).innerHTML = hit.slice(0, 60).map(r => `<label class="row small" style="gap:8px;padding:5px 0"><input type="checkbox" data-rdu="${r.user_id}" style="width:auto" ${pick.has(r.user_id) ? 'checked' : ''}> <span><b data-nt>${esc(r.name)}</b> <span class="muted">${esc(tr(ROLES[r.role] || r.role))}${r.email ? '' : ' · <span class="bad">' + esc(tr('لا يوجد بريد')) + '</span>'}</span></span></label>`).join('')
|| `<p class="small muted">${esc(tr('لا توجد نتائج'))}</p>`; $$('[data-rdu]', d).forEach(c => c.onchange = () => { if (c.checked) pick.add(c.dataset.rdu); else pick.delete(c.dataset.rdu); warn().catch(e => toast(e.message)); }); };
$('#rdq', d).oninput = draw; draw(); warn().catch(e => toast(e.message)); });
if ($('#rdsug', box)) $('#rdsug', box).onclick = async () => {
const far = []; try { for (const [k] of free) if (await c96Outside(whoSug(k).user_id, k)) far.push(k); } catch (e) { toast(e.message); return; }
const d = modal(tr('تعيين المقترحين'), `<p class="small muted" style="margin-top:0">${esc(tr('اقترحهم وعد من رؤساء الأقسام والأدوار وفرق العمل. راجعهم قبل الحفظ.'))}</p>${free.map(([k, t]) => { const s = whoSug(k); return `<label class="row small" style="gap:8px;padding:5px 0"><input type="checkbox" data-rds="${k}" style="width:auto" checked> <span><b>${esc(tr(t))}</b> ← <span data-nt>${esc(s.name)}</span>${s.email ? '' : ' <span class="bad">(' + esc(tr('لا يوجد بريد')) + ')</span>'}</span></label>`; }).join('')}<div id="rdw"></div>${kbox(RDK)}`, { onOk: async () => {
farBox(); c96Agree(d); const ks = kval(d); for (const c of $$('[data-rds]', d).filter(x => x.checked)) await db.rpc('report_section_assign', { p_company: S.cid, p_section: c.dataset.rds, p_users: [whoSug(c.dataset.rds).user_id], p_kinds: ks });
toast(tr('تم الحفظ')); recipientsBox(box); if (box.onsaved) box.onsaved(); } });
const farBox = () => { const f = $$('[data-rds]', d).filter(x => x.checked && far.includes(x.dataset.rds)).map(x => x.dataset.rds), w = $('#rdw', d), was = w.dataset.o === f.join() && ($('#rtok', d) || {}).checked; w.dataset.o = f.join();
w.innerHTML = c96Warn(f.map(k => tr(SEC.find(x => x[0] === k)[1])), f.length ? [...new Set(f.map(k => whoSug(k).name))] : null, was); };
$$('[data-rds]', d).forEach(x => x.onchange = farBox); farBox(); };
}
