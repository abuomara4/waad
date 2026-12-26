/* ===== eight gaps from the CFO review (0208) =====
   #/contractrev — contract revenue by percentage of completion (IFRS 15, cost-to-cost), reversed the next day like the FX revaluation
   #/ecl         — expected credit losses (IFRS 9, simplified): a provision by age bucket at the company's rates, and bad-debt write-offs
   #/invwd       — inventory written down to net realisable value (IAS 2), and reversed up to what was written down
   #/commissions — sales commission plans, the month's commissions, approval, and sending them to the draft payroll
   #/supscore    — supplier scorecard: on time, quantity, quality, returns, price against the order
   auditorPortal — what an external auditor sees after signing in: the books he was given, read-only, with Excel downloads
   auditorAccessCard — the owner gives and stops that access (inside «المخاطر والالتزام», risk register tab) */

const lastMonthEnd = () => { const d = new Date(); d.setDate(0); return d.toISOString().slice(0, 10); };
const pctTxt = v => v == null ? '—' : `<span class="num">${(+v).toLocaleString('en-US', { maximumFractionDigits: 1 })}%</span>`;

/* ---------- contract revenue over time ---------- */
VIEWS['#/contractrev'] = async page => {
  if (!can('je')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const done = await db.get('contract_rev_runs', { company_id: 'eq.' + S.cid, order: 'date.desc', limit: 24 });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('إيرادات العقود حسب نسبة الإنجاز'))}</h1><div class="muted">${esc(tr('للمشاريع بسعر ثابت أو بالمستخلصات (IFRS 15): الإيراد = قيمة العقد × التكلفة حتى التاريخ ÷ التكلفة التقديرية الكلية. الفرق عن المفوتر يُسجّل أصل عقد أو التزام عقد، ويُعكس في اليوم التالي ويُعاد حسابه كل شهر. العقد الخاسر يُثبت باقي خسارته فورا.'))}</div></div></div>
    <div class="card"><div class="row" style="gap:8px;align-items:flex-end;flex-wrap:wrap">${field('التاريخ', `<input type="date" id="crd" value="${lastMonthEnd()}" max="${today()}">`)}
      <button class="btn" id="crp">${esc(tr('معاينة'))}</button><button class="btn pri" id="crg" disabled>${esc(tr('ترحيل التسوية'))}</button></div>
      <p class="small muted">${esc(tr('التكلفة التقديرية الكلية من «ميزانية التكلفة» في المشروع، ويمكن تعديلها هنا قبل الترحيل.'))}</p><div id="crv"></div></div>
    ${done.length ? `<div class="card"><h2>${esc(tr('عمليات سابقة'))}</h2>${tbl([{ t: 'التاريخ', h: x => fdate(x.date) }, { t: 'المشاريع', r: 1, h: x => x.details.filter(d => !d.skip).length },
      { t: 'صافي التسوية', r: 1, h: x => money(x.details.filter(d => !d.skip).reduce((a, d) => a + n0(d.adj), 0)) }], done)}</div>` : ''}`;
  const est = () => Object.fromEntries($$('[data-est]', page).filter(i => i.value !== '').map(i => [i.dataset.est, +i.value]));
  const show = rows => { const ok = rows.filter(r => !r.skip);
    $('#crv', page).innerHTML = rows.length ? tbl([{ t: 'المشروع', h: r => `<span class="num">${esc(r.no)}</span> ${esc(uN(r.name))}` + (r.skip ? ` <span class="badge wait">${esc(tr('أدخل التكلفة التقديرية'))}</span>` : '') },
      { t: 'قيمة العقد', r: 1, h: r => money(r.contract) }, { t: 'التكلفة التقديرية الكلية', h: r => `<input type="number" min="0" step="0.01" data-est="${r.project}" value="${r.est == null ? '' : r.est}" style="max-width:130px" aria-label="${esc(tr('التكلفة التقديرية الكلية'))}">` },
      { t: 'التكلفة حتى التاريخ', r: 1, h: r => money(r.cost) }, { t: 'نسبة الإنجاز', r: 1, h: r => pctTxt(r.pct) }, { t: 'الإيراد المستحق', r: 1, h: r => r.skip ? '—' : money(r.recognised) },
      { t: 'المفوتر', r: 1, h: r => money(r.billed) }, { t: 'التسوية', r: 1, h: r => r.skip ? '—' : `<b class="${n0(r.adj) >= 0 ? 'ok' : 'bad'}">${money(r.adj)}</b>` },
      { t: 'خسارة متوقعة', r: 1, h: r => n0(r.loss) ? `<span class="bad">${money(r.loss)}</span>` : '—' }], rows)
      + `<p class="small">${esc(tr('أصول العقود (1260)'))} <b class="num">${money(ok.filter(r => r.adj > 0).reduce((a, r) => a + n0(r.adj), 0))}</b> · ${esc(tr('التزامات العقود (2380)'))} <b class="num">${money(-ok.filter(r => r.adj < 0).reduce((a, r) => a + n0(r.adj), 0))}</b></p>`
      : `<p class="muted">${esc(tr('لا توجد مشاريع بسعر ثابت أو بالمستخلصات لها قيمة عقد ومركز تكلفة'))}</p>`;
    $('#crg', page).disabled = !ok.some(r => n0(r.adj) || n0(r.loss)); };
  $('#crp', page).onclick = () => busy($('#crp', page), async () => { try { show(await db.rpc('contract_rev_preview', { p_company: S.cid, p_date: $('#crd', page).value, p_est: est() })); } catch (e) { toast(e.message); } });
  $('#crg', page).onclick = () => busy($('#crg', page), async () => { try { await db.rpc('contract_rev_post', { p_company: S.cid, p_date: $('#crd', page).value, p_est: est() }); toast(tr('رُحّلت التسوية وعكسها')); route(); } catch (e) { toast(e.message); } });
};

/* ---------- expected credit losses and bad-debt write-offs ---------- */
const ECL_B = [['nd', 'غير مستحقة بعد'], ['a1', '1–30 يوما'], ['a2', '31–60 يوما'], ['a3', '61–90 يوما'], ['a4', 'أكثر من 90 يوما']];
VIEWS['#/ecl'] = async page => {
  if (!can('je')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const [runs, invs] = await Promise.all([db.get('ecl_runs', { company_id: 'eq.' + S.cid, order: 'date.desc', limit: 24 }),
    db.get('sales_invoices', { company_id: 'eq.' + S.cid, status: 'eq.posted', due_date: 'lt.' + CPM.addD(today(), -90), select: 'id,no,date,due_date,party_id,total', order: 'due_date' })]);
  const paid = await paidMap(DOCS.sales, invs.map(i => i.id)), pm = {};
  (await db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', select: 'id,name' })).forEach(p => pm[p.id] = p.name);
  const old = invs.map(i => Object.assign(i, { rem: r2(n0(i.total) - n0(paid[i.id])) })).filter(i => i.rem > 0.009);
  const rt = Object.assign({ nd: 1, a1: 3, a2: 10, a3: 25, a4: 50 }, (S.company || {}).ecl_rates || {});
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مخصص خسائر الائتمان المتوقعة'))}</h1><div class="muted">${esc(tr('مخصص على أرصدة العملاء حسب عمر الدين (IFRS 9، الطريقة المبسطة) بنسب تحددها المنشأة من خبرتها في التحصيل. كل ترحيل يجعل المخصص مساويا للمطلوب.'))}</div></div></div>
    <div class="card"><div class="fg">${field('التاريخ', `<input type="date" id="ecd" value="${lastMonthEnd()}" max="${today()}">`)}
      ${ECL_B.map(([k, t]) => field(tr(t) + ' %', `<input type="number" min="0" max="100" step="0.1" data-er="${k}" value="${rt[k]}">`)).join('')}</div>
      <p class="small muted">${esc(tr('النسب سياسة منشأتك: راجعها مع محاسبك أو مدققك سنويا على أساس الديون التي لم تُحصّل فعلا.'))}</p>
      <div class="row" style="gap:8px"><button class="btn" id="ecp">${esc(tr('معاينة'))}</button><button class="btn pri" id="ecg" disabled>${esc(tr('ترحيل المخصص'))}</button></div><div id="ecv" style="margin-top:10px"></div></div>
    <div class="card" id="ecw"><h2>${esc(tr('شطب الديون المعدومة'))}</h2><p class="small muted">${esc(tr('فواتير متأخرة أكثر من 90 يوما. الشطب يقفل الفاتورة على المخصص. تسوية ضريبة القيمة المضافة للدين المعدوم لها شروط في المادة 40 (7) من اللائحة التنفيذية لنظام الضريبة: يقيدها محاسبك عند استيفائها.'))}</p>
      ${tbl([{ t: 'الفاتورة', h: i => `<span class="num">${esc(i.no)}</span>` }, { t: 'العميل', h: i => esc(pm[i.party_id] || '') }, { t: 'الاستحقاق', h: i => fdate(i.due_date) }, { t: 'المتبقي', r: 1, h: i => money(i.rem) },
        { t: '', h: i => `<button class="btn sm" data-wo="${i.id}">${esc(tr('شطب'))}</button>` }], old, { empty: 'لا توجد فواتير متأخرة أكثر من 90 يوما' })}</div>
    ${runs.length ? `<div class="card"><h2>${esc(tr('عمليات سابقة'))}</h2>${tbl([{ t: 'التاريخ', h: x => fdate(x.date) }, { t: 'المطلوب', r: 1, h: x => money(x.required) }, { t: 'قبل', r: 1, h: x => money(x.before) }, { t: 'التسوية', r: 1, h: x => money(x.adj) }], runs)}</div>` : ''}`;
  const rates = () => Object.fromEntries($$('[data-er]', page).map(i => [i.dataset.er, +i.value || 0]));
  $('#ecp', page).onclick = () => busy($('#ecp', page), async () => { try { const x = await db.rpc('ecl_preview', { p_company: S.cid, p_date: $('#ecd', page).value, p_rates: rates() });
    $('#ecv', page).innerHTML = tbl([{ t: 'عمر الدين', h: r => esc(tr(r[1])) }, { t: 'الرصيد', r: 1, h: r => money(x.buckets[r[0]]) }, { t: 'النسبة', r: 1, h: r => pctTxt(x.rates[r[0]]) }, { t: 'المخصص', r: 1, h: r => money(r2(n0(x.buckets[r[0]]) * n0(x.rates[r[0]]) / 100)) }], ECL_B)
      + `<p>${esc(tr('المخصص المطلوب'))} <b class="num">${money(x.required)}</b> · ${esc(tr('الرصيد الحالي'))} <span class="num">${money(x.before)}</span> · ${esc(tr('التسوية'))} <b class="${x.adj >= 0 ? 'bad' : 'ok'}">${money(x.adj)}</b></p>`;
    $('#ecg', page).disabled = !n0(x.adj); } catch (e) { toast(e.message); } });
  $('#ecg', page).onclick = () => busy($('#ecg', page), async () => { try { await db.rpc('ecl_post', { p_company: S.cid, p_date: $('#ecd', page).value, p_rates: rates() }); toast(tr('رُحّل المخصص')); route(); } catch (e) { toast(e.message); } });
  $$('[data-wo]', page).forEach(b => b.onclick = () => { const i = old.find(x => x.id === b.dataset.wo);
    modal(tr('شطب دين معدوم') + ' ' + i.no, `<p>${esc(pm[i.party_id] || '')} · ${esc(tr('المتبقي'))} <b class="num">${money(i.rem)}</b></p>${field('سبب الشطب وما تم من إجراءات التحصيل', '<textarea name="r" rows="3" maxlength="300" required></textarea>')}`,
      { ok: 'شطب', onOk: async f => { await db.rpc('bad_debt_writeoff', { p_company: S.cid, p_invoice: i.id, p_reason: f.r }); toast(tr('شُطب الدين')); route(); } }); });
};

/* ---------- inventory write-down to net realisable value ---------- */
VIEWS['#/invwd'] = async page => {
  if (!can('je')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const [items, st, wd] = await Promise.all([db.get('items', { company_id: 'eq.' + S.cid, type: 'eq.stock', select: 'id,code,name', order: 'code' }), stockLevels(), db.get('inv_writedowns', { company_id: 'eq.' + S.cid, order: 'date.desc' })]);
  const had = {}; wd.forEach(w => had[w.item_id] = r2(n0(had[w.item_id]) + n0(w.amount)));
  const rows = items.filter(i => n0((st[i.id] || {}).qty) > 0 || had[i.id]);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('هبوط قيمة المخزون'))}</h1><div class="muted">${esc(tr('عندما يقل ما يمكن بيع الصنف به (بعد تكاليف البيع) عن تكلفته، تُخفّض قيمته إلى صافي القيمة القابلة للتحقق (IAS 2): مصروف في 5962 مقابل مخصص في 1390. ويُرد التخفيض إذا ارتفعت القيمة، بحد ما خُفّض للصنف.'))}</div></div>
      <button class="btn pri" id="iwg">${esc(tr('ترحيل'))}</button></div>
    <div class="card"><div class="fg">${field('التاريخ', `<input type="date" id="iwd" value="${lastMonthEnd()}" max="${today()}">`)}${field('السبب', '<input id="iwr" maxlength="300" placeholder="' + esc(tr('تقادم، تلف، انخفاض سعر البيع')) + '">')}</div>
      ${tbl([{ t: 'الصنف', h: i => `<span class="num">${esc(i.code)}</span> ${esc(uN(i.name))}` }, { t: 'الكمية', r: 1, h: i => qtyTxt((st[i.id] || {}).qty) }, { t: 'التكلفة', r: 1, h: i => money((st[i.id] || {}).value || 0) },
        { t: 'خُفّض سابقا', r: 1, h: i => had[i.id] ? money(had[i.id]) : '—' }, { t: 'تخفيض (+) أو رد (−)', h: i => `<input type="number" step="0.01" data-wd="${i.id}" style="max-width:130px" aria-label="${esc(tr('المبلغ'))}">` }], rows, { empty: 'لا توجد أصناف في المخزون' })}</div>`;
  $('#iwg', page).onclick = () => busy($('#iwg', page), async () => { const ls = $$('[data-wd]', page).filter(i => n0(i.value)).map(i => ({ item: i.dataset.wd, amount: +i.value, reason: $('#iwr', page).value }));
    if (!ls.length) return toast(tr('أدخل مبلغا لصنف واحد على الأقل'));
    try { await db.rpc('inv_writedown_post', { p_company: S.cid, p_date: $('#iwd', page).value, p_lines: ls }); toast(tr('رُحّل القيد')); route(); } catch (e) { toast(e.message); } });
};

/* ---------- sales commissions ---------- */
VIEWS['#/commissions'] = async page => {
  const mgr = has('owner', 'admin', 'finance'), hr = isHR();
  if (!(can('sales') || mgr || hr)) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const q = new URLSearchParams(location.hash.split('?')[1] || ''), lm = lastMonthEnd().slice(0, 7), m = /^\d{4}-\d{2}$/.test(q.get('m') || '') ? q.get('m') : lm, [y, mo] = m.split('-').map(Number);
  const [plans, rows, em, runs] = await Promise.all([db.get('commission_plans', { company_id: 'eq.' + S.cid, order: 'created_at' }).catch(() => []),
    db.get('commissions', { company_id: 'eq.' + S.cid, year: 'eq.' + y, month: 'eq.' + mo, order: 'amount.desc' }), namesMap(),
    hr ? db.get('payroll_runs', { company_id: 'eq.' + S.cid, status: 'eq.draft', order: 'year.desc,month.desc' }).catch(() => []) : []]);
  const en = id => id ? (em[id] || {}).full_name || '' : tr('كل المندوبين'), tiers = p => p.tiers.map(t => `${esc(tr('من'))} <span class="num">${moneyN(t.from || 0)}</span>: <b class="num">${+t.pct}%</b>`).join(' · ');
  const st = { calculated: ['محسوبة', 'wait'], approved: ['معتمدة', 'ok'], payroll: ['في مسير الرواتب', ''] };
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('عمولات المبيعات'))}</h1><div class="muted">${esc(tr('خطة لكل مندوب (أو واحدة للجميع) على المبيعات المفوترة أو المحصّلة بدون الضريبة، بشرائح: نسبة الشريحة التي يبلغها المندوب تُطبق على مبيعات الشهر كلها. تُحسب، وتعتمدها الإدارة، ثم تُضاف لمسير الرواتب مكافأة.'))}</div></div>
      ${mgr ? `<button class="btn" id="cpn">${esc(tr('+ خطة عمولة'))}</button>` : ''}</div>
    <div class="card" style="margin-bottom:14px" id="cpt"><h2>${esc(tr('خطط العمولة'))}</h2>${tbl([{ t: 'المندوب', h: p => esc(en(p.employee_id)) + (p.active ? '' : ` <span class="badge">${esc(tr('موقوفة'))}</span>`) },
      { t: 'الأساس', h: p => esc(tr(p.basis === 'collected' ? 'المحصّل' : 'المفوتر')) }, { t: 'الشرائح', h: tiers }], plans, { onRow: mgr, empty: 'لا توجد خطط عمولة' })}</div>
    <div class="card"><div class="row" style="gap:8px;align-items:flex-end;flex-wrap:wrap">${field('الشهر', `<input type="month" id="cmm" value="${m}" max="${today().slice(0, 7)}">`)}
      ${mgr || can('sales') ? `<button class="btn" id="cmc">${esc(tr('احسب الشهر'))}</button>` : ''}${mgr ? `<button class="btn pri" id="cma">${esc(tr('اعتماد العمولات'))}</button>` : ''}
      ${hr && runs.length ? `<span class="sp"></span>${field('مسير الرواتب', `<select id="cmr">${runs.map(r => opt(r.id, r.year + '-' + String(r.month).padStart(2, '0'))).join('')}</select>`)}<button class="btn" id="cmp">${esc(tr('أضف المعتمدة للمسير'))}</button>` : ''}</div>
      ${tbl([{ t: 'المندوب', h: c => esc(en(c.employee_id)) }, { t: 'الأساس', h: c => esc(tr(c.basis === 'collected' ? 'المحصّل' : 'المفوتر')) }, { t: 'المبيعات', r: 1, h: c => money(c.base) },
        { t: 'النسبة', r: 1, h: c => pctTxt(c.pct) }, { t: 'العمولة', r: 1, h: c => `<b>${money(c.amount)}</b>` }, { t: 'الحالة', h: c => `<span class="badge ${st[c.status][1]}">${esc(tr(st[c.status][0]))}</span>` }], rows,
        { empty: 'لم تُحسب عمولات هذا الشهر', foot: rows.length ? `<td>${esc(tr('الإجمالي'))}</td><td></td><td class="r num">${money(rows.reduce((a, c) => a + n0(c.base), 0))}</td><td></td><td class="r num">${money(rows.reduce((a, c) => a + n0(c.amount), 0))}</td><td></td>` : '' })}</div>`;
  $('#cmm', page).onchange = e => { location.hash = '#/commissions?m=' + e.target.value; };
  if ($('#cmc', page)) $('#cmc', page).onclick = () => busy($('#cmc', page), async () => { try { const n = await db.rpc('commission_calc', { p_company: S.cid, p_year: y, p_month: mo }); toast(tr('حُسبت عمولات') + ' ' + n); route(); } catch (e) { toast(e.message); } });
  if ($('#cma', page)) $('#cma', page).onclick = () => busy($('#cma', page), async () => { try { const n = await db.rpc('commission_approve', { p_company: S.cid, p_year: y, p_month: mo }); toast(tr('اعتُمدت') + ' ' + n); route(); } catch (e) { toast(e.message); } });
  if ($('#cmp', page)) $('#cmp', page).onclick = () => busy($('#cmp', page), async () => { try { const n = await db.rpc('commission_to_payroll', { p_run: $('#cmr', page).value }); toast(tr('أضيفت للمسير') + ': ' + n); route(); } catch (e) { toast(e.message); } });
  const reps = Object.values(em).filter(e => !e.end_date || e.end_date >= today()).sort((a, b) => String(a.emp_no).localeCompare(String(b.emp_no)));
  const form = p => { const t = (p ? p.tiers : [{ from: 0, pct: 2 }]).concat(Array(4).fill({})).slice(0, 5);
    dlg(p ? tr('خطة عمولة') : tr('خطة عمولة جديدة'), `<div class="fg">${field('المندوب', `<select name="emp"><option value="">${esc(tr('كل المندوبين'))}</option>${reps.map(e => opt(e.id, uT(e.full_name) + ' (' + e.emp_no + ')', p ? p.employee_id || '' : '')).join('')}</select>`)}
      ${field('الأساس', `<select name="basis">${opt('invoiced', tr('المبيعات المفوترة'), p ? p.basis : 'invoiced')}${opt('collected', tr('المبالغ المحصّلة'), p ? p.basis : '')}</select>`)}
      ${p ? field('الحالة', `<select name="act">${opt('true', tr('مفعّلة'), String(p.active))}${opt('false', tr('موقوفة'), String(p.active))}</select>`) : ''}</div>
      <p class="small muted">${esc(tr('الشرائح: من مبلغ مبيعات الشهر، والنسبة. اترك الباقي فارغا.'))}</p>
      ${t.map((x, i) => `<div class="row" style="gap:6px;margin-bottom:6px"><input type="number" min="0" step="0.01" name="f${i}" value="${esc(x.from)}" placeholder="${esc(tr('من مبلغ'))}" aria-label="${esc(tr('من مبلغ'))}" style="max-width:160px"><input type="number" min="0" max="100" step="0.01" name="p${i}" value="${esc(x.pct)}" placeholder="%" aria-label="${esc(tr('النسبة'))}" style="max-width:100px"></div>`).join('')}`,
      async f => { const tiers = [0, 1, 2, 3, 4].filter(i => f['p' + i] !== '').map(i => ({ from: +f['f' + i] || 0, pct: +f['p' + i] })).sort((a, b) => a.from - b.from);
        if (!tiers.length) throw new Error(tr('أدخل شريحة واحدة على الأقل'));
        if (tiers.some(x => x.pct < 0 || x.pct > 100)) throw new Error(tr('النسبة بين 0 و 100'));
        const row = { employee_id: f.emp || null, basis: f.basis, tiers };
        if (p) await db.upd('commission_plans', { id: 'eq.' + p.id }, Object.assign(row, { active: f.act === 'true' })); else await db.ins('commission_plans', Object.assign(row, { company_id: S.cid })); }); };
  if ($('#cpn', page)) $('#cpn', page).onclick = () => form(null);
  if (mgr) bindRows($('#cpt', page), plans, form);
};

/* ---------- supplier scorecard ---------- */
VIEWS['#/supscore'] = async page => {
  if (!can('purch')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const q = new URLSearchParams(location.hash.split('?')[1] || ''), to = q.get('to') || today(), from = q.get('from') || CPM.addD(to, -365);
  const rows = await db.rpc('supplier_scores', { p_company: S.cid, p_from: from, p_to: to });
  const tone = s => s == null ? '' : s >= 85 ? 'ok' : s >= 70 ? 'wait' : 'bad';
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('تقييم الموردين'))}</h1><div class="muted">${esc(tr('من بيانات وعد نفسها: الالتزام بالموعد المتوقع في أمر الشراء، والكمية المستلمة من المطلوبة، ونتيجة فحص الجودة عند الاستلام، والمرتجعات. الدرجة: الموعد 40، الكمية 30، الجودة 20، المرتجعات 10، وما لا بيانات له لا يُحسب.'))}</div></div></div>
    <div class="card"><div class="row" style="gap:8px;align-items:flex-end;flex-wrap:wrap">${field('من', `<input type="date" id="ssf" value="${from}">`)}${field('إلى', `<input type="date" id="sst" value="${to}" max="${today()}">`)}<button class="btn" id="ssg">${esc(tr('عرض'))}</button>
      <button class="btn" id="ssx">${esc(tr('تصدير Excel'))}</button></div>
      <div id="sstb">${tbl([{ t: 'المورد', h: r => `<span data-nt>${esc(r.name)}</span>` }, { t: 'أوامر الشراء', r: 1, h: r => r.pos }, { t: 'القيمة', r: 1, h: r => money(r.value) },
        { t: 'في الموعد', r: 1, h: r => pctTxt(r.on_time) }, { t: 'الكمية المستلمة', r: 1, h: r => pctTxt(r.fill) }, { t: 'الجودة', r: 1, h: r => pctTxt(r.quality) }, { t: 'دون مرتجعات', r: 1, h: r => pctTxt(r.kept) },
        { t: 'فرق السعر عن الأمر', r: 1, h: r => r.price_var == null ? '—' : `<span class="num ${r.price_var > 0 ? 'bad' : ''}">${r.price_var > 0 ? '+' : ''}${r.price_var}%</span>` },
        { t: 'الدرجة', r: 1, h: r => r.score == null ? '—' : `<span class="badge ${tone(r.score)} num">${r.score}</span>` }], rows, { empty: 'لا توجد بيانات موردين في الفترة' })}</div></div>`;
  $('#ssg', page).onclick = () => { location.hash = `#/supscore?from=${$('#ssf', page).value}&to=${$('#sst', page).value}`; };
  $('#ssx', page).onclick = () => tablesXlsx($('#sstb', page), tr('تقييم الموردين'));
};

/* ---------- reserved stock (items screen and a new sales order) ---------- */
async function stockReservedMap() { const m = {};
  (await db.rpc('stock_reserved', { p_company: S.cid }).catch(() => [])).forEach(r => { const x = m[r.item_id] || (m[r.item_id] = { reserved: 0, out: 0 }); x.reserved += n0(r.reserved); x.out += n0(r.out_uninvoiced); });
  return m; }
// a new order asks for more than is available: the lines that do, as text (empty when none)
async function orderOverAvailable(lines) {
  const [st, rs] = await Promise.all([stockLevels(), stockReservedMap()]), need = {};
  lines.forEach(l => { need[l.item] = n0(need[l.item]) + n0(l.qty); });
  return Object.entries(need).filter(([id]) => st[id] !== undefined || rs[id]).map(([id, q]) => { const av = n0((st[id] || {}).qty) - n0((rs[id] || {}).reserved) - n0((rs[id] || {}).out); return [id, q, av]; })
    .filter(([, q, av]) => q > av + 1e-9); }

/* ---------- the external auditor ---------- */
const AUD_R = [['tb', 'ميزان المراجعة'], ['journal', 'دفتر اليومية'], ['sales', 'فواتير المبيعات'], ['purchases', 'فواتير المشتريات'], ['payments', 'سندات القبض والصرف'], ['assets', 'الأصول الثابتة'], ['changes', 'سجل تغييرات البيانات الرئيسية']];
const AUD_COLS = {
  changes: [['at', 'الوقت'], ['by', 'بواسطة'], ['action', 'الإجراء'], ['entity', 'السجل'], ['record', 'الاسم أو الرقم'], ['field', 'الحقل'], ['old', 'قبل'], ['new', 'بعد']],
  tb: [['code', 'الحساب'], ['name', 'اسم الحساب'], ['opening', 'رصيد أول المدة', 1], ['debit', 'مدين', 1], ['credit', 'دائن', 1], ['closing', 'رصيد آخر المدة', 1]],
  journal: [['no', 'رقم القيد'], ['date', 'التاريخ'], ['memo', 'البيان'], ['source', 'المصدر'], ['account', 'الحساب'], ['debit', 'مدين', 1], ['credit', 'دائن', 1]],
  sales: [['no', 'الفاتورة'], ['date', 'التاريخ'], ['customer', 'العميل'], ['subtotal', 'قبل الضريبة', 1], ['vat', 'الضريبة', 1], ['total', 'الإجمالي', 1], ['status', 'الحالة']],
  purchases: [['no', 'الفاتورة'], ['ref', 'رقم المورد'], ['date', 'التاريخ'], ['supplier', 'المورد'], ['subtotal', 'قبل الضريبة', 1], ['vat', 'الضريبة', 1], ['total', 'الإجمالي', 1], ['status', 'الحالة']],
  payments: [['no', 'السند'], ['date', 'التاريخ'], ['direction', 'النوع'], ['party', 'الطرف'], ['amount', 'المبلغ', 1], ['account', 'الحساب'], ['note', 'البيان']],
  assets: [['code', 'الرمز'], ['name', 'الأصل'], ['category', 'الفئة'], ['acquired', 'تاريخ الاقتناء'], ['cost', 'التكلفة', 1], ['salvage', 'القيمة المتبقية', 1], ['life_months', 'العمر بالأشهر', 1], ['status', 'الحالة'], ['disposed_on', 'تاريخ الاستبعاد'], ['disposal_amount', 'مبلغ الاستبعاد', 1]] };
// 0371: what the auditor reads, in words and in Riyadh time, on the screen and in his file
const AUD_V = { status: { posted: 'مُرحّل', void: 'ملغى', draft: 'مسودة', active: 'قائم', disposed: 'مستبعد', sold: 'مباع' }, action: { insert: 'إضافة', update: 'تعديل', delete: 'حذف' }, direction: { in: 'قبض', out: 'صرف' } };
function audVal(k, v) {
  if (v == null) return '';
  if (k === 'at' || /^\d{4}-\d{2}-\d{2}T\d{2}:/.test(String(v))) return saT(v);
  if (k === 'entity') return tblTitle(v); if (k === 'field') return fieldTitle(v);
  if (k === 'source') return typeof SRC !== 'undefined' && SRC[v] ? tr(SRC[v]) : tr('قيد آلي');
  return AUD_V[k] && AUD_V[k][v] ? tr(AUD_V[k][v]) : String(v);
}
function auditorPortal(list) {
  $('#app').innerHTML = `<div class="auth" style="align-items:flex-start"><div class="abox" style="max-width:1100px;width:100%">${brand()}<div class="card"><div class="row" style="justify-content:space-between;align-items:center">
      <h2 style="margin:0">${esc(tr('بوابة المدقق الخارجي'))}</h2><div class="row" style="gap:6px;flex-wrap:wrap"><button type="button" class="btn sm" id="adb">${esc(tr('حذف حسابي'))}</button><button class="btn sm" id="aulo">${esc(tr('تسجيل الخروج'))}</button></div></div>
      <p class="small muted">${esc(tr('قراءة فقط: لا يمكن تعديل أي شيء، وكل اطلاع يُسجّل ويراه مالك المنشأة.'))}</p>
      ${field('المنشأة', `<select id="auc">${list.map(a => opt(a.id, a.company + ' · ' + a.from + ' → ' + a.to)).join('')}</select>`)}
      <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:8px">${AUD_R.map(([k, t]) => `<button class="btn" data-ar="${k}">${esc(tr(t))}</button>`).join('')}</div>
      <div id="auv" style="margin-top:12px"></div></div></div></div>`;
  $('#aulo').onclick = async () => { await authApi.signOut(); authView(); };
  $('#adb').onclick = () => accountDeleteBox(null);   // 0363
  $$('[data-ar]').forEach(b => b.onclick = () => busy(b, async () => { try {
    const x = await db.rpc('auditor_read', { p_access: $('#auc').value, p_what: b.dataset.ar }), cols = AUD_COLS[b.dataset.ar], title = tr(AUD_R.find(r => r[0] === b.dataset.ar)[1]);
    const shown = x.rows.slice(0, 500);
    $('#auv').innerHTML = `<div class="row" style="justify-content:space-between;align-items:center"><b>${esc(title)} · ${esc(x.company)} · <span class="num">${esc(x.from)} → ${esc(x.to)}</span></b>
        <button class="btn sm pri" id="aux">${esc(tr('تنزيل Excel'))}</button></div>
      <p class="small muted">${esc(tr('عدد السطور'))}: <span class="num">${x.rows.length}</span>${x.rows.length > 500 ? ' · ' + esc(tr('يظهر أول 500 هنا، والملف فيه الكل')) : ''}</p>
      ${tbl(cols.map(([k, t, n]) => ({ t, r: n ? 1 : 0, h: r => n ? moneyN(r[k]) : `<span data-nt>${esc(audVal(k, r[k]))}</span>` })), shown)}`;
    $('#aux').onclick = () => anSave(xlsxBook([{ name: title, rows: [cols.map(c => tr(c[1]))].concat(x.rows.map(r => cols.map(([k, , n]) => n ? n0(r[k]) : audVal(k, r[k])))) }]), title + '.xlsx');
  } catch (e) { toast(e.message); } }));
}
// the owner gives the auditor access (inside the internal audit page)
async function auditorAccessCard(box) {
  if (!box) return;
  const [rows, log] = await Promise.all([db.get('audit_access', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), db.get('audit_access_log', { company_id: 'eq.' + S.cid, order: 'at.desc', limit: 200 })]);
  const last = id => (log.find(l => l.access_id === id) || {}).at, n = id => log.filter(l => l.access_id === id).length, now = today();
  box.innerHTML = `<div class="row" style="justify-content:space-between;align-items:center"><h2 style="margin:0">${esc(tr('المدقق الخارجي'))}</h2><button class="btn" id="axn">${esc(tr('+ صلاحية اطلاع'))}</button></div>
    <p class="small muted">${esc(tr('يطلع مدقق الحسابات على ميزان المراجعة ودفتر اليومية والفواتير والسندات والأصول للفترة التي تحددها فقط، قراءة دون تعديل، حتى تاريخ الانتهاء. يسجّل حسابا في وعد بنفس البريد ثم يدخل.'))}</p>
    ${tbl([{ t: 'المدقق', h: a => esc(a.auditor) + `<div class="small muted" dir="ltr">${esc(a.email)}</div>` }, { t: 'الفترة', h: a => `<span class="num">${fdate(a.from_date)} → ${fdate(a.to_date)}</span>` },
      { t: 'تنتهي', h: a => fdate(a.expires_on) }, { t: 'الاطلاع', h: a => n(a.id) ? `<span class="num">${n(a.id)}</span> · ${fdate(saT(last(a.id)).slice(0, 10))}` : '—' },
      { t: 'الحالة', h: a => a.active && a.expires_on >= now ? `<span class="badge ok">${esc(tr('سارية'))}</span>` : `<span class="badge">${esc(tr('منتهية'))}</span>` },
      { t: '', h: a => a.active && a.expires_on >= now ? `<button class="btn sm" data-axs="${a.id}">${esc(tr('إيقاف'))}</button>` : '' }], rows, { empty: 'لم تُمنح صلاحية لأي مدقق' })}`;
  const y = String(new Date().getFullYear() - 1);
  $('#axn', box).onclick = () => modal(tr('صلاحية اطلاع للمدقق الخارجي'), `<div class="fg">${field('المدقق أو المكتب', inp('aud', '', 'maxlength="120" required'))}${field('بريده الإلكتروني', inp('em', '', 'type="email" dir="ltr" required'))}
      ${field('من تاريخ', `<input type="date" name="f" value="${fyStart(fyPrevEnd())}" required>`)}${field('إلى تاريخ', `<input type="date" name="t" value="${fyPrevEnd()}" required>`)}${field('تنتهي الصلاحية في', `<input type="date" name="x" value="${CPM.addD(now, 60)}" min="${now}" required>`)}</div>`,
    { onOk: async f => { if (f.t < f.f) throw new Error(tr('تاريخ النهاية قبل البداية'));
      await db.ins('audit_access', { company_id: S.cid, auditor: f.aud, email: f.em.trim().toLowerCase(), from_date: f.f, to_date: f.t, expires_on: f.x }); toast(tr('مُنحت الصلاحية')); auditorAccessCard(box); } });
  $$('[data-axs]', box).forEach(b => b.onclick = () => busy(b, async () => { const a = rows.find(x => x.id === b.dataset.axs) || {};
    if (!await confirmBox(tr('إيقاف اطلاع المدقق الخارجي'), (a.auditor || '') + ' · ' + tr('لن يفتح السجلات بعد الآن. لإعادته تُمنح صلاحية جديدة.'), tr('إيقاف'))) return;
    await db.upd('audit_access', { id: 'eq.' + b.dataset.axs }, { active: false }); auditorAccessCard(box); }));
}

/* ---------- reference companies (0209): the owner chooses what Waad may say about his company ---------- */
async function referenceCard(el) {
  if (!el) return; const c = S.company || {};
  el.innerHTML = `<h2>${esc(tr('منشأة مرجعية'))}</h2>
    <p class="small muted" style="margin-top:0">${esc(tr('أصحاب المنشآت يسألون: «من يستخدم وعد بحجمي؟». إن رضيت عن وعد، اختر ما تسمح به. لا يُنشر شيء دون موافقتك، وتقدر تلغيها متى شئت. لا يرى فريق وعد بيانات منشأتك، بل أعدادا فقط: الموظفون ومسيرات الرواتب ومدة الاستخدام.'))}</p>
    <label class="row small" style="gap:6px"><input type="checkbox" id="rfc" style="width:auto" ${c.ref_call ? 'checked' : ''}> ${esc(tr('أقبل اتصالا قصيرا من منشأة تفكر في وعد'))}</label>
    <div id="rfcw" ${c.ref_call ? '' : 'hidden'} style="margin:6px 0 6px 0">${field('من يرد على الاتصال ورقمه', `<input id="rfn" maxlength="120" value="${esc(c.ref_contact || '')}" placeholder="${esc(tr('الاسم · 05XXXXXXXX'))}">`)}</div>
    <label class="row small" style="gap:6px"><input type="checkbox" id="rfs" style="width:auto" ${c.ref_story ? 'checked' : ''}> ${esc(tr('أقبل كتابة قصة قصيرة عن تجربتنا، أراجعها قبل النشر'))}</label>
    <label class="row small" style="gap:6px"><input type="checkbox" id="rfl" style="width:auto" ${c.ref_logo ? 'checked' : ''}> ${esc(tr('أقبل ذكر اسم منشأتنا أو شعارها في موقع وعد'))}</label>
    <button class="btn" id="rfsv" style="margin-top:8px">${esc(tr('حفظ'))}</button>`;
  $('#rfc', el).onchange = e => { $('#rfcw', el).hidden = !e.target.checked; };
  $('#rfsv', el).onclick = () => busy($('#rfsv', el), async () => { try {
    const v = { p_company: S.cid, p_call: $('#rfc', el).checked, p_story: $('#rfs', el).checked, p_logo: $('#rfl', el).checked, p_contact: $('#rfn', el).value || null };
    await db.rpc('reference_set', v); Object.assign(S.company, { ref_call: v.p_call, ref_story: v.p_story, ref_logo: v.p_logo, ref_contact: v.p_call ? v.p_contact : null });
    toast(tr(v.p_call || v.p_story || v.p_logo ? 'شكرا لك، سجّلنا موافقتك' : 'أُلغيت الموافقة')); } catch (e) { toast(e.message); } });
}

/* ---------- the Waad team's export requests (0210, NCA CCC 2-2-P-1-9): only the owner's yes lets Waad export, once, within 48 hours ---------- */
async function exportRequestsCard(el) {
  if (!el) return;
  const rows = await db.get('export_requests', { company_id: 'eq.' + S.cid, order: 'requested_at.desc', limit: 10 }).catch(() => []);
  if (!rows.length) { el.hidden = true; return; }
  el.hidden = false;
  const ST = { pending: ['بانتظار ردك', 'wait'], approved: ['وافقت', 'ok'], refused: ['رفضت', 'bad'], used: ['صُدّرت بموافقتك', 'info'], withdrawn: ['سحبه فريق وعد', ''] };
  const pend = rows.filter(r => r.status === 'pending');
  el.innerHTML = `<h2>${esc(tr('طلبات فريق وعد لتصدير بياناتك'))}</h2>
    <p class="small muted" style="margin-top:0">${esc(tr('لا يستطيع فريق وعد تصدير بيانات منشأتك إلا بموافقتك هنا. الموافقة تسمح بتصدير واحد خلال 48 ساعة، ويصلك إيميل بعده. إذا لم تطلب شيئا من فريق وعد فارفض الطلب وراسلنا.'))}</p>
    ${pend.map(r => `<div class="card" style="margin:8px 0;padding:10px"><b>${esc(uN(r.reason))}</b>
      <div class="small muted num">${esc(saT(r.requested_at))}</div>
      <div class="row" style="gap:8px;margin-top:8px"><button class="btn pri sm" data-xok="${r.id}">${esc(tr('أوافق على تصدير واحد'))}</button><button class="btn sm" data-xno="${r.id}">${esc(tr('أرفض'))}</button></div></div>`).join('')}
    ${tbl([{ t: 'السبب', h: r => esc(uN(r.reason)) }, { t: 'التاريخ', h: r => `<span class="num">${esc(saT(r.requested_at).slice(0, 10))}</span>` },
      { t: 'الحالة', h: r => `<span class="badge ${(ST[r.status] || [])[1] || ''}">${esc(tr((ST[r.status] || [r.status])[0]))}</span>` }], rows.filter(r => r.status !== 'pending'), { empty: '—' })}`;
  const decide = (id, ok) => async () => {
    if (!await confirmBox(tr(ok ? 'الموافقة على التصدير' : 'رفض الطلب'), tr(ok ? 'يستطيع فريق وعد تصدير نسخة كاملة من بيانات منشأتك مرة واحدة خلال 48 ساعة. متأكد؟' : 'لن يُصدَّر شيء. متأكد؟'))) return;
    try { await db.rpc('export_request_decide', { p_id: id, p_ok: ok }); toast(tr(ok ? 'تمت الموافقة' : 'رُفض الطلب')); exportRequestsCard(el); } catch (e) { toast(e.message); } };
  el.querySelectorAll('[data-xok]').forEach(b => b.onclick = decide(b.dataset.xok, true));
  el.querySelectorAll('[data-xno]').forEach(b => b.onclick = decide(b.dataset.xno, false));
}

/* ---------- «محاسبك في وعد» (0211): what is due and when, this month's tasks in plain words, and what looks wrong ---------- */
const BK_SRC = { vat: 'اللائحة التنفيذية لنظام ضريبة القيمة المضافة: المواد «الفترة الضريبية» و«سداد الضريبة» و«الإقرارات الضريبية»', zakat: 'اللائحة التنفيذية لجباية الزكاة 1445هـ، المادة 102', wht: WHT_SRC };
const BK_TASK = { drafts: ['اعتمد القيود المعلّقة أو احذفها', 'كل مصروف أو قبض يجب أن يكون قيدا معتمدا.'], bank: ['طابق كشف البنك مع وعد', 'ارفع كشف الحساب من بنكك، ووعد يربط كل حركة بقيدها.'],
  depreciation: ['رحّل إهلاك الأصول لهذا الشهر', 'ضغطة واحدة تحسب إهلاك كل أصل.'], prepaid: ['رحّل أقساط المصروفات المقدمة', 'مثل الإيجار المدفوع مقدما لسنة.'],
  payroll: ['اعتمد مسير رواتب الشهر', 'المسير المعتمد يُرحَّل قيده تلقائيا.'], zatca: ['تأكد أن كل الفواتير وصلت لزاتكا', 'الفاتورة التي فيها خطأ تظهر في المبيعات.'], loans: ['سدّد أقساط القروض المستحقة', 'القسط غير المسجل يجعل الرصيد غير صحيح.'] };
VIEWS['#/mybooks'] = async page => {
  if (!can('reports')) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة للمالية والمحاسبة.'))}</div>`; return; }
  const td = today(), prev = new Date(new Date(td).getFullYear(), new Date(td).getMonth() - 1, 15).toISOString().slice(0, 10);
  const [cal, chk, mc] = await Promise.all([db.rpc('filing_calendar', { p_company: S.cid }), db.rpc('books_checks', { p_company: S.cid }),
    db.rpc('month_close_status', { p_company: S.cid, p_month: prev.slice(0, 7) + '-01' }).catch(() => null)]);
  const c = S.company || {}, canSet = has('owner', 'admin', 'finance');
  const dueTxt = d => d.days === 0 ? tr('اليوم') : arCount(d.days, 'يوم');
  const calRow = d => d.kind === 'vat' ? [tr(d.open ? 'إقرار ضريبة القيمة المضافة (الفترة الجارية)' : 'إقرار ضريبة القيمة المضافة وسدادها'), d.from + ' → ' + d.to, `#/reports?r=vat&from=${d.from}&to=${d.to}`, d.open ? 'افتح الإقرار حتى الآن' : 'افتح الإقرار']
    : d.kind === 'zakat' ? [tr('إقرار الزكاة وسدادها'), tr('السنة المنتهية في') + ' ' + d.year_end, '#/tax?t=zk&s=est', 'احسب الزكاة التقديرية'] : d.kind === 'deposit' ? [tr('إيداع القوائم المالية'), tr('السنة المنتهية في') + ' ' + d.year_end, '#/acctfirm', 'التفاصيل'] : [tr('ضريبة الاستقطاع المحجوزة الشهر الماضي'), d.n + ' ' + tr('مبالغ لم تُورَّد'), '#/wht', 'افتح الاستقطاع'];
  const tasks = mc ? mc.checks.filter(x => !x.na && BK_TASK[x.k]) : [];
  const CHK = { neg_cash: x => [tr('رصيد بالسالب في') + ' ' + x.code + ' · ' + x.name + ': ' + money(x.amount), tr('الصندوق أو البنك لا يكون بالسالب: غالبا قبض لم يُسجَّل أو صرف على الحساب الخطأ.'), '#/reports?r=ledger&code=' + x.code],
    vat_manual: x => [x.n + ' ' + tr('قيود يدوية على حسابات الضريبة خلال 3 أشهر'), tr('القيد اليدوي على الضريبة يغيّر الإقرار؛ تأكد أن له سببا ومستندا.'), '#/journal'],
    ar_90: x => [x.n + ' ' + tr('فواتير عملاء متأخرة أكثر من 90 يوما') + ': ' + money(x.amount), tr('تابع التحصيل، أو كوّن مخصص خسائر الائتمان إن تعذّر.'), '#/ecl'],
    ap_90: x => [x.n + ' ' + tr('فواتير موردين متأخرة أكثر من 90 يوما') + ': ' + money(x.amount), tr('تأخر السداد يضر علاقتك بالمورد؛ أو أن الفاتورة سُدّدت ولم يُسجَّل السداد.'), '#/payments'],
    open_books: x => [tr('الدفاتر غير مقفلة حتى') + ' ' + x.should, tr('أقفل كل شهر بعد مراجعته حتى لا تتغير أرقامه بعد تقديم الإقرار.'), '#/monthclose'] };
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('محاسبك في وعد'))}</h1><div class="muted">${esc(tr('ما يستحق ومتى، وما تفعله هذا الشهر، وما يبدو خطأ في الدفاتر. وعد يُعد الأرقام والإقرارات، وأنت تقدّمها في بوابة هيئة الزكاة والضريبة والجمارك.'))}</div></div></div>
    <div class="card"><h2>${esc(tr('المواعيد القادمة'))}</h2>
      ${cal.length ? cal.map(d => { const [t, sub, h, b] = calRow(d); return `<div class="row" style="gap:10px;margin:8px 0;align-items:center;flex-wrap:wrap"><span class="badge ${d.days <= 10 && !d.open ? 'bad' : 'info'} num">${esc(dueTxt(d))}</span>
        <div style="flex:1;min-width:200px"><b>${esc(t)}</b><div class="small muted"><span class="num">${esc(sub)}</span> · ${esc(tr('آخر موعد'))} <span class="num">${esc(d.due)}</span></div></div><a class="btn sm" href="${h}">${esc(tr(b))}</a></div>`; }).join('')
        : `<p class="muted">${esc(tr(c.vat_no ? 'لا مواعيد قريبة.' : 'لا مواعيد قريبة. أضف الرقم الضريبي في إعدادات المنشأة لتظهر مواعيد ضريبة القيمة المضافة.'))}</p>`}
      <p class="small muted">${esc(tr('المصادر'))}: ${esc(tr(BK_SRC.vat))}؛ ${esc(tr(BK_SRC.zakat))}؛ ${esc(tr(BK_SRC.wht))}.</p>
      ${canSet ? `<details class="small"><summary>${esc(tr('إعدادات المواعيد'))}</summary><div class="row" style="gap:8px;margin-top:8px;flex-wrap:wrap">
        <label>${esc(tr('الفترة الضريبية'))} <select id="bkvp" style="width:auto">${opt('quarterly', tr('ربع سنوية (الأساس)'), c.vat_period)}${opt('monthly', tr('شهرية'), c.vat_period)}</select></label>
        <label>${esc(tr('نهاية السنة المالية'))} <select id="bkfy" style="width:auto">${[...Array(12)].map((_, i) => opt(i + 1, tr('شهر') + ' ' + (i + 1), c.fy_end_month || 12)).join('')}</select></label>
        <button class="btn sm" id="bksv" aria-label="${esc(tr('حفظ إعدادات المواعيد'))}">${esc(tr('حفظ'))}</button></div>
        <p class="muted">${esc(tr('الفترة شهرية إذا تجاوزت توريداتك الخاضعة للضريبة 40 مليون ريال في آخر 12 شهرا، وربع سنوية لغيرك ما لم توافق الهيئة على طلبك الشهري.'))}</p></details>` : ''}</div>
    <div class="card"><h2>${esc(tr('مهام الشهر الماضي'))} <span class="small muted num">${esc(mc ? mc.month : '')}</span></h2>
      ${tasks.length ? tasks.map(x => `<div class="row" style="gap:10px;margin:8px 0;align-items:center"><span class="badge ${x.ok ? 'ok' : 'wait'}">${esc(tr(x.ok ? 'تم' : 'بقي'))}</span>
        <div style="flex:1"><b>${esc(tr(BK_TASK[x.k][0]))}</b>${x.n ? ` <span class="num small">(${x.n})</span>` : ''}<div class="small muted">${esc(tr(BK_TASK[x.k][1]))}</div></div>${x.ok ? '' : `<a class="btn sm" href="${(MC_K[x.k] || [])[1] || '#/monthclose'}">${esc(tr('افعلها'))}</a>`}</div>`).join('')
        + `<p style="margin-top:10px"><a class="btn ${tasks.every(x => x.ok) ? 'pri' : ''}" href="#/monthclose">${esc(tr('أقفل الشهر'))}</a></p>` : `<p class="muted">${esc(tr('لا مهام.'))}</p>`}</div>
    <div class="card"><h2>${esc(tr('المراجعة الآلية'))}</h2>
      ${chk.length ? chk.map(x => { const [t, why, h] = CHK[x.k](x); return `<div class="row" style="gap:10px;margin:8px 0;align-items:center"><span class="badge wait">!</span><div style="flex:1"><b>${esc(t)}</b><div class="small muted">${esc(why)}</div></div><a class="btn sm" href="${h}">${esc(tr('راجع'))}</a></div>`; }).join('')
        : `<p><span class="badge ok">${esc(tr('لا ملاحظات'))}</span> ${esc(tr('لم نجد ما يستدعي المراجعة.'))}</p>`}</div>`;
  if ($('#bksv', page)) $('#bksv', page).onclick = () => busy($('#bksv', page), async () => { try {
    await db.rpc('books_settings_set', { p_company: S.cid, p_vat_period: $('#bkvp', page).value, p_fy_end_month: +$('#bkfy', page).value });
    Object.assign(S.company, { vat_period: $('#bkvp', page).value, fy_end_month: +$('#bkfy', page).value }); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } });
};
