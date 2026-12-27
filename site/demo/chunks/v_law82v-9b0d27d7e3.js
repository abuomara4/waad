void 'v';
'use strict';


const TD_MISS = { st_s: 'المتدربون من الطلاب السعوديين', st_o: 'المتدربون من الطلاب غير السعوديين', gr_s: 'المتدربون من الخريجين الباحثين عن عمل السعوديين', gr_o: 'المتدربون من الخريجين الباحثين عن عمل غير السعوديين', wages: 'إجمالي أجور العاملين في السنة',
n_wk_s: 'العاملون السعوديون في خطة العام القادم', n_wk_o: 'العاملون غير السعوديين في خطة العام القادم', n_st_s: 'الطلاب السعوديون في خطة العام القادم', n_st_o: 'الطلاب غير السعوديين في خطة العام القادم',
n_gr_s: 'الخريجون السعوديون في خطة العام القادم', n_gr_o: 'الخريجون غير السعوديين في خطة العام القادم', n_budget: 'موازنة التدريب للعام القادم', n_wages: 'أجور العاملين المتوقعة للعام القادم', n_kinds: 'أنواع التدريب للعام القادم' };
const TD_FIX = { hours: 'دورات بلا عدد ساعات، وساعاتها لا تدخل في المتوسط', kind: 'دورات بلا نوع، فلا تُحسب وحداتها', measure: 'دورات تنقصها المدة بأيام العمل أو الساعات الدراسية', cost: 'دورات تكلفتها صفر، تأكد أنها بلا تكلفة', open: 'دورات انتهت ولم تُسجل نتيجة بعض متدربيها' };
const tdV = (v, m) => v == null ? `<span class="badge wait">${esc(tr('ينقص'))}</span>` : m === 'm' ? money(v) : `<span class="num">${esc(String(v) + (m === '%' ? '%' : ''))}</span>`;

const TD_LEFT = { draft: 'مسيرات لم تُعتمد', none: 'مسيرات لم تُعد', out: 'موظفون بلا أجر معتمد', part: 'من بدأ أو غادر خلال الشهر بلا أجر معتمد', wdraft: 'مسيرات أسبوعية لم تُعتمد', wnone: 'أسابيع لعمال يوميين بلا أجر معتمد',
fs: 'مخالصات معتمدة', fsdraft: 'مخالصات لم تُعتمد', oc: 'مسيرات خارج الدورة معتمدة', ocdraft: 'مسيرات خارج الدورة لم تُعتمد' };
const tdWage = w => !w ? tdV(null) : w.own != null ? `${money(w.own)}<div class="muted small">${esc(tr('رقم كتبته المنشأة'))}</div>` : w.complete ? money(w.total)
: `${money(w.total)} <span class="badge wait">${esc(tr('غير مكتمل'))}</span><div class="small" style="white-space:normal;max-width:260px;margin-inline-start:auto">${esc(tr('لم يدخل فيه'))}: ${[...new Set(w.left.map(x => x.st))].map(k => esc(tr(TD_LEFT[k]))).join('، ')}</div>`;
const tdShare = w => w && w.used == null ? `<span class="badge wait">${esc(tr('لا تُحسب'))}</span><div class="small" style="white-space:normal">${esc(tr('الأجور غير مكتملة'))}</div>` : tdV(w ? w.pct : null, '%');
const tdLeft = (w, y) => !w || w.complete || w.own != null ? '' : `<h3>${esc(tr('ما لم يدخل في الأجور'))}</h3><div id="tdw">${tbl([{ t: 'الشهر', h: x => x.m ? `<span class="num">${x.m}/${y}</span>` : `<span class="num">${y}</span>` },
{ t: 'البيان', h: x => `<div style="white-space:normal;min-width:120px">${esc(tr(TD_LEFT[x.st]))}${x.group ? `: <span data-nt>${esc(LANG === 'en' && x.group_en ? x.group_en : x.group)}</span>` : ''}</div>` }, { t: 'العدد', r: 1, h: x => tdV(x.n) }], w.left, { page: false, search: false })}</div>`;
VIEWS['#/traindisc'] = async (page, arg, q) => {
if (!hrCan('hr_train')) { page.innerHTML = `<div class="err">${esc(tr('غير مصرح'))}</div>`; return; }
const td = today(), last = +td.slice(0, 4), dflt = td.slice(5) >= '12-15' ? last : last - 1, y = Math.min(Math.max(+(q && q.get('y')) || dflt, 2023), last);
let d; try { d = await db.rpc('train_disclosure', { p_company: S.cid, p_year: y }); } catch (e) { page.innerHTML = `<div class="err">${esc(tr(e.message))}</div>`; return; }
const mk = d.mark, f = (mk && mk.detail) || {}, s = LAW82.sheet(d, f), done = mk && mk.answer === 'done', due = (y + 1) + '-01-31', p = d.plan || {};
const two = a => [tdV(a[0]), tdV(a[1])], row = (t, a, b) => ({ t, a, b }), one = (t, v, m) => ({ t, a: tdV(v, m) });
const kinds = (d.kinds || []).filter(k => k.saudi || k.other), kn = k => k ? tr(LAW82.KINDS[k]) : tr('غير محدد');
const name = r => `<div style="white-space:normal;min-width:120px">${r.html || esc(tr(r.t))}</div>`, plain = { page: false, search: false };
const pairs = rows => tbl([{ t: 'المتدربون', h: name }, { t: 'السعوديون', r: 1, h: r => r.a }, { t: 'غير السعوديين', r: 1, h: r => r.b }], rows, plain), vals1 = rows => tbl([{ t: 'البيان', h: name }, { t: 'القيمة', r: 1, h: r => r.a }], rows, plain);
const h3 = t => `<h3>${esc(tr(t))}</h3>`;
page.innerHTML = `<div class="head"><div><a href="#/training" class="small back">${esc(tr('التدريب'))}</a><h1>${esc(tr('الإفصاح عن بيانات التدريب'))} <span class="num">${y}</span></h1><div class="muted">${esc(tr('ورقة بترتيب دليل الوزارة تدخلها أنت في منصة قوى. وعد لا يرسل شيئا إلى قوى.'))}</div></div>
      <div class="row" style="gap:6px;flex-wrap:wrap"><select id="tdy" aria-label="${esc(tr('السنة'))}" style="width:auto">${Array.from({ length: last - 2022 }, (_, i) => last - i).map(v => opt(v, v, y)).join('')}</select><button type="button" class="btn" id="tdx">${esc(tr('تصدير وطباعة'))}</button></div></div>
    ${done ? `<div class="note ok" id="tdd">${esc(tr('سُجل أن الإفصاح تم في قوى'))} · ${fdate(mk.at)}${mk.by ? ' · <span data-nt>' + esc(mk.by) + '</span>' : ''} <button type="button" class="btn sm" id="tdo">${esc(tr('إعادة الفتح'))}</button></div>`
: `<div class="note ${d.over ? 'warn' : ''}" id="tdn">${esc(tr('متوسط عدد العاملين في السنة بحسب سجلات وعد'))}: <b class="num">${d.avg}</b>. ${d.over ? `${esc(tr('الإفصاح واجب على المنشأة التي يبلغ متوسطها 50 عاملا فأكثر، حتى لو لم تنفذ تدريبا. آخر موعد'))} <b class="num" style="white-space:nowrap">${fdate(due)}</b>.`
: esc(tr('الإفصاح واجب من متوسط 50 عاملا، ودونه اختياري. إن كانت سجلاتك في وعد ناقصة فاحسب المتوسط الفعلي.'))}</div>`}
    ${d.ended ? '' : `<div class="note small">${esc(tr('السنة لم تنته بعد، والأرقام حتى'))} <span class="num">${fdate(d.to)}</span></div>`}
    <div class="card" id="tds"><h2>${esc(tr('ورقة الإفصاح'))}</h2>
      ${h3('التدريب المنفذ في السنة')}${pairs([row('العاملون الذين أكملوا التدريب', ...two(s.now.workers)), row('الطلاب الذين أكملوا التدريب', ...two(s.now.students)), row('الخريجون الباحثون عن عمل الذين أكملوا التدريب', ...two(s.now.graduates))])}${vals1([one('متوسط ساعات التدريب للعامل', s.now.hours), one('التكاليف الإجمالية لأنشطة التدريب', s.now.cost, 'm'), { t: 'إجمالي أجور العاملين', a: tdWage(d.wage) }, { t: 'نسبة ميزانية التدريب من أجور العاملين', a: tdShare(d.wage) }])}${tdLeft(d.wage, y)}
      ${h3('أنواع التدريب المنفذ وعدد المتدربين من العاملين')}${pairs(kinds.length ? kinds.map(k => ({ html: esc(kn(k.kind)), a: tdV(k.saudi), b: tdV(k.other) })) : [{ html: esc(tr('لا يوجد تدريب مكتمل مسجل في السنة')), a: tdV(0), b: tdV(0) }])}
      ${f.kinds ? `<p>${esc(tr('أنواع تدريب الطلاب والخريجين'))}: <span data-nt>${esc(f.kinds)}</span></p>` : ''}
      ${h3('خطة العام القادم')}${pairs([row('العاملون', ...two(s.next.workers)), row('الطلاب', ...two(s.next.students)), row('الخريجون الباحثون عن عمل', ...two(s.next.graduates))])}${vals1([one('الموازنة الإجمالية لأنشطة التدريب', s.next.budget, 'm'), one('أجور العاملين المتوقعة', s.next.wages, 'm'), one('نسبة الموازنة من أجور العاملين', s.next.pct, '%')])}
      <p>${esc(tr('أنواع التدريب وأنشطته'))}: ${s.next.kinds ? `<span data-nt>${esc(s.next.kinds)}</span>` : tdV(null)}</p>
      <p class="muted small">${esc(tr('متوسط الساعات = ساعات الدورات المكتملة ÷ متوسط عدد العاملين. الأجور من المسيرات الشهرية والأسبوعية المعتمدة كما تُقيد في الدفاتر، بعد خصم أيام الغياب والإجازة بلا راتب، والأسبوع في السنة التي ينتهي فيها. تُحسب الدورة في السنة التي انتهت فيها.'))}</p></div>
    <div class="card" id="tdm"><h2>${esc(tr('ما ينقص الورقة'))}</h2>
      ${s.miss.length || s.fix.length || !d.pay ? `<ul style="margin:0;padding-inline-start:18px">${s.fix.map(([k, n]) => `<li>${esc(tr(TD_FIX[k]))}: <b class="num">${n}</b></li>`).join('')}
        ${!d.pay ? `<li>${esc(tr('الأجور لا تظهر لك، اطلبها ممن يرى الرواتب'))}</li>` : ''}
        ${s.miss.map(k => `<li>${esc(tr(TD_MISS[k]))}</li>`).join('')}</ul>` : `<p>${esc(tr('لا ينقصها شيء.'))}</p>`}
      ${(d.gaps || []).length ? `<div id="tdg">${tbl([{ t: 'الدورة', h: g => `<span data-nt>${esc(LANG === 'en' && g.title_en ? g.title_en : g.title)}</span>` }, { t: 'ينقص', h: g => [g.kind && 'النوع', g.hours && 'الساعات', g.measure && 'المدة بالأيام أو الساعات الدراسية', g.cost && 'التكلفة صفر', g.open && 'نتيجة الحضور'].filter(Boolean).map(t => `<span class="badge wait">${esc(tr(t))}</span>`).join(' ') }], d.gaps, { onRow: true, search: false })}</div>` : ''}</div>
    <div class="card" id="tdu"><h2>${esc(tr('الوحدات التدريبية'))}</h2><p>${esc(tr('لا تقل مدة التدريب المفصح عنها عن 8 وحدات لكل متدرب في السنة.'))}</p>
      ${tbl([{ t: 'العاملون الذين أكملوا تدريبا', h: r => esc(tr(r.t)) }, { t: 'السعوديون', r: 1, h: r => tdV(r.v.saudi) }, { t: 'غير السعوديين', r: 1, h: r => tdV(r.v.other) }], [{ t: 'دون 8 وحدات', v: d.low }, { t: 'وحداتهم غير معروفة لنقص بيانات الدورة', v: d.unknown }], { page: false, search: false })}
      ${d.el_saudi || d.el_other ? `<p class="small">${esc(tr('واجتاز دورات إلكترونية في وعد، ولا ساعات مسجلة لها فلا تدخل في الورقة: سعوديون'))} <b class="num">${d.el_saudi}</b>، ${esc(tr('غير سعوديين'))} <b class="num">${d.el_other}</b></p>` : ''}
      <details class="small"><summary>${esc(tr('كيف تُحسب الوحدة؟'))}</summary><p>${esc(tr('الدورة والورشة والمحاضرة والإرشاد المهني: كل ساعتين وحدة. التدريب الإلكتروني: كل 4 ساعات وحدة. دراسة السعوديين على حساب صاحب العمل: الساعة الدراسية وحدتان. التدريب على رأس العمل والدوران: كل يومين ونصف من العمل وحدة.'))}</p></details></div>
    <div class="card"><h2>${esc(tr('أكمل ما لا يعرفه وعد'))}</h2>${d.tamheer ? `<p class="small">${esc(tr('عقود تمهير المسجلة في برامج الدعم خلال السنة'))}: <b class="num">${d.tamheer}</b>. ${esc(tr('راجع من أكمل منهم تدريبه قبل كتابة العدد.'))}</p>` : ''}
      ${p.n ? `<p class="small">${esc(tr('خطة التدريب للعام القادم في وعد: البرامج'))} <b class="num">${p.n}</b>${p.people != null ? ` · ${esc(tr('المشاركون'))} <b class="num">${p.people}</b>` : ''}${p.no_people ? ` · ${esc(tr('برامج بلا عدد مشاركين'))} <b class="num">${p.no_people}</b>` : ''}${p.no_budget ? ` · ${esc(tr('برامج بلا موازنة'))} <b class="num">${p.no_budget}</b>` : ''}</p>` : `<p class="small"><a href="#/trainplan?y=${y + 1}">${esc(tr('لا توجد خطة تدريب للعام القادم، أضفها'))}</a></p>`}
      <form id="tdf"><h3>${esc(tr('السنة الحالية للإفصاح'))}</h3><div class="fg">${tdNum('st_s', f)}${tdNum('st_o', f)}${tdNum('gr_s', f)}${tdNum('gr_o', f)}${!d.pay ? '' : tdNum('wages', f, d.wage && d.wage.complete ? tr('من مسيرات وعد') + ': ' + d.wage.total : '')}${field('أنواع تدريب الطلاب والخريجين', `<textarea name="kinds" rows="2" maxlength="1000">${esc(f.kinds || '')}</textarea>`, 'wide')}</div>
        <h3>${esc(tr('العام القادم'))}</h3><div class="fg">${['n_wk_s', 'n_wk_o', 'n_st_s', 'n_st_o', 'n_gr_s', 'n_gr_o'].map(k => tdNum(k, f)).join('')}${tdNum('n_budget', f, p.n && !p.no_budget ? tr('من خطة وعد') + ': ' + p.budget : '')}${d.pay ? tdNum('n_wages', f) : ''}${field('أنواع التدريب للعام القادم', `<textarea name="n_kinds" rows="2" maxlength="1000">${esc(f.n_kinds || '')}</textarea>`, 'wide')}</div>
        <div class="row" style="gap:8px;flex-wrap:wrap;margin-top:10px"><button class="btn">${esc(tr('حفظ'))}</button>${done ? '' : `<button type="button" class="btn pri" id="tdk">${esc(tr('أفصحت في قوى'))}</button>`}</div></form></div>
    <p class="muted small"><a href="https://www.hrsd.gov.sa/sites/default/files/2023-08/19082023.pdf" target="_blank" rel="noopener">${esc(tr('القرار الوزاري 3568 ودليله الإجرائي'))}</a> · ${esc(tr('للمساعدة وليس استشارة قانونية. الورقة عن المنشأة كلها، وإن كان لك أكثر من منشأة في قوى فالإفصاح لكل منها.'))}</p>`;
$('#tdy', page).onchange = e => { location.hash = '#/traindisc?y=' + e.target.value; };
$('#tdx', page).onclick = () => exportMenu($('#tds', page), 'training-disclosure-' + y, tr('الإفصاح عن بيانات التدريب') + ' ' + y);
if ($('#tdg', page)) bindRows($('#tdg', page), d.gaps, g => { location.hash = '#/training/' + g.id; });
const vals = () => { const o = formData($('#tdf', page)), r = {}; Object.entries(o).forEach(([k, v]) => { if (String(v).trim() !== '') r[k] = /kinds$/.test(k) ? v.trim() : +v; }); return r; };
const save = async (a, det) => { await db.rpc('rule_mark_set', { p_company: S.cid, p_rule: 'train', p_year: y, p_answer: a, p_detail: det }); BELL_AT = 0; toast(tr('تم الحفظ')); route(); };
$('#tdf', page).onsubmit = e => { e.preventDefault(); busy(e.submitter, async () => { try { await save(done ? 'done' : 'draft', vals()); } catch (er) { toast(er.message); } }); };
if ($('#tdk', page)) $('#tdk', page).onclick = async () => { const v = vals(); if (!$('#tdf', page).reportValidity() || !await confirmBox(tr('أفصحت في قوى'), tr('هل أدخلت البيانات في منصة قوى وأرسلتها؟ يتوقف التذكير بعدها.'), tr('نعم، أفصحت'))) return; try { await save('done', v); } catch (er) { toast(er.message); } };
if ($('#tdo', page)) $('#tdo', page).onclick = () => busy($('#tdo', page), async () => { try { await save('draft', f); } catch (er) { toast(er.message); } });
};
const tdNum = (k, f, hint) => field(TD_MISS[k], inp(k, f[k], `type="number" min="0" ${/wages|budget/.test(k) ? 'step="0.01" max="1000000000000"' : 'step="1" max="999999"'}${hint ? ` placeholder="${esc(hint)}"` : ''}`));
