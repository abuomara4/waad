'use strict';
/* ===== 0307: the board's file for each meeting (agenda items, attendance, invitations, pack, minutes that lock), the member's file, the register of
   disclosures and its shareholders' link, the shareholders' register, and the change log of each area.
   Signatures here are made inside Waad: the member's name, time, account or private link, and the SHA-256 of the text. Waad never calls them a certified
   digital signature. The printed minutes follow the Ministry of Commerce's model (mc.gov.sa) and what CMA governance rules Art. 35/a/1 asks for. ===== */
const govW = () => S.ta ? !!S.ta.gov_w : govTeam();
const legalW = () => S.ta ? !!S.ta.legal_w : (has('owner', 'admin') || !!S.legalTeam);
const GA_KIND = { decision: 'للقرار', discussion: 'للنقاش', info: 'للاطلاع' };
const GAT = { present: 'حاضر', remote: 'عن بعد', proxy: 'بالإنابة', excused: 'معتذر', absent: 'غائب' };
const GOUT = { approved: 'مُقرّ', rejected: 'مرفوض', postponed: 'مؤجل' };
const GMAJ = { cast: 'الأصوات المدلى بها', present: 'الحاضرون', members: 'كل الأعضاء' };
const GRSVP = { yes: 'سيحضر', remote: 'عن بعد', no: 'معتذر' };
const goutB = r => r.outcome ? bdg(GOUT[r.outcome], r.outcome === 'approved' ? 'ok' : r.outcome === 'rejected' ? 'bad' : 'wait') : '';
const dt16 = v => v ? esc(atLocal(v).replace('T', ' ')) : '—';
// the owner reads the board's and the legal team's records once a team is named; writing is theirs
function roGate(page, w, note, fn) {
  if (w) return;
  S.ro7 = true; page.classList.add('ro7');
  const d = document.createElement('div'); d.className = 'note'; d.style.marginBottom = '12px';
  d.innerHTML = `${esc(tr(note))} ${fn && has('owner') ? `<button type="button" class="btn sm" id="ro7me">${esc(tr('أضف نفسي إلى الفريق'))}</button>` : ''}`;
  const h = $('.head', page); h ? h.after(d) : page.prepend(d);
  if ($('#ro7me', d)) $('#ro7me', d).onclick = () => busy($('#ro7me', d), async () => { try { await db.rpc(fn, { p_company: S.cid, p_user: S.session.user.id, p_on: true }); S.ta = await db.rpc('team_access', { p_company: S.cid }); route(); } catch (e) { toast(e.message); } });
}

/* ---------- the change log of an area ---------- */
const CH_ACT = { insert: 'إضافة', update: 'تعديل', delete: 'حذف' };
async function areaLog(area, ref, days) {
  const to = today(), from = addDays(to, -(days || 90));
  const load = async (f, t) => db.rpc('area_changes', { p_company: S.cid, p_area: area, p_from: f, p_to: t, p_ref: ref || null });
  const draw = rows => tbl([{ t: 'الوقت', h: x => `<span class="num">${dt16(x.at)}</span>` }, { t: 'من', h: x => esc(x.actor || '—') }, { t: 'الإجراء', h: x => esc(tr(CH_ACT[x.action] || x.action)) + `<div class="small muted" data-nt>${esc(tblTitle(x.entity))}${x.label ? ' · ' + esc(x.label) : ''}</div>` },
    { t: 'الحقل', h: x => esc(fieldTitle(x.field)) }, { t: 'قبل', h: x => esc(x.old_value || '') }, { t: 'بعد', h: x => esc(x.new_value || '') }], rows, { empty: 'لا توجد تغييرات في الفترة' });
  try { const d = modal(tr('سجل التغييرات'), `<div class="row" style="gap:6px;flex-wrap:wrap;margin-bottom:8px"><input type="date" id="alf" value="${from}" style="width:auto"><input type="date" id="alt" value="${to}" style="width:auto"><button type="button" class="btn sm" id="alg">${esc(tr('عرض'))}</button><button type="button" class="btn sm" id="alx">${esc(tr('تصدير وطباعة'))}</button></div><div id="alb">${draw(await load(from, to))}</div>`, { wide: true });
    $('#alg', d).onclick = () => busy($('#alg', d), async () => { try { $('#alb', d).innerHTML = draw(await load($('#alf', d).value, $('#alt', d).value)); } catch (e) { toast(e.message); } });
    $('#alx', d).onclick = () => exportMenu($('#alb', d).cloneNode(true), tr('سجل التغييرات'));
  } catch (e) { toast(e.message); }
}

/* ---------- the minutes as a document ---------- */
function minutesHtml(c, v) {
  c = c || {}; const L = (k, t) => t ? `<div><b>${esc(tr(k))}:</b> ${t}</div>` : '', at = c.attendance || [], rs = c.resolutions || [], items = c.items || [];
  const res = r => `<div style="margin:6px 0;padding-inline-start:10px;border-inline-start:3px solid #C9B27B"><b class="num">${esc(r.no || '')}</b> ${esc(uT(r.text))} ${r.outcome ? `<b>(${esc(tr(GOUT[r.outcome]))})</b>` : ''}
      ${r.for != null || r.against != null ? `<div class="small">${esc(tr('موافق'))} <span class="num">${r.for || 0}</span> · ${esc(tr('معارض'))} <span class="num">${r.against || 0}</span> · ${esc(tr('ممتنع'))} <span class="num">${r.abstain || 0}</span></div>` : ''}
      ${(r.views || []).map(x => `<div class="small"><b>${esc(uN(x.name))}</b> (${esc(tr(GV_V[x.vote]))}): ${esc(uN(x.note) || '—')}</div>`).join('')}${r.note ? `<div class="small">${esc(uN(r.note))}</div>` : ''}</div>`;
  return `<div class="mdoc"><h2 style="text-align:center">${esc(tr('محضر اجتماع'))} ${esc(uT(c.body) || '')}</h2>
    <div class="small" style="text-align:center"><span class="num">${esc(c.no || '')}</span> · ${esc(tr('الإصدار'))} <span class="num">${c.version || 1}</span>${c.reason ? ' · ' + esc(tr('تصحيح')) + ': ' + esc(uN(c.reason)) : ''}</div>
    ${L('تاريخ الاجتماع ووقت بدايته', `<span class="num">${dt16(c.at)}</span>`)}${L('وقت انتهائه', c.ended_at ? `<span class="num">${dt16(c.ended_at)}</span>` : '')}${L('المكان', esc(uT(c.place) || ''))}${L('اكتمل النصاب', c.quorum == null ? '' : esc(tr(c.quorum ? 'نعم' : 'لا')))}
    <h3>${esc(tr('الحضور'))}</h3>${at.length ? `<table><thead><tr><th>${esc(tr('الاسم'))}</th><th>${esc(tr('الصفة'))}</th><th>${esc(tr('الحضور'))}</th></tr></thead><tbody>${at.map(x => `<tr><td>${esc(uN(x.name))}</td><td>${esc(tr(GM_ROLE[x.role] || x.role))}</td><td>${esc(tr(GAT[x.status]))}${x.proxy_for ? ' (' + esc(x.proxy_for) + ')' : ''}</td></tr>`).join('')}</tbody></table>` : `<p>${esc(c.attendees || '—')}</p>`}
    ${(c.shares || []).length ? `<h3>${esc(tr('المساهمون الحاضرون'))}</h3><table><tbody>${c.shares.map(x => `<tr><td>${esc(uN(x.name))}</td><td class="num">${esc(String(x.shares))}</td><td>${esc(tr(GAT[x.mode]))}${x.proxy ? ' (' + esc(x.proxy) + ')' : ''}</td></tr>`).join('')}</tbody></table>` : ''}
    ${items.length ? `<h3>${esc(tr('جدول الأعمال والمداولات'))}</h3>${items.map(i => `<div style="margin:10px 0"><b><span class="num">${i.seq}.</span> ${esc(uT(i.title))}</b>${i.presenter ? ` <span class="small">(${esc(i.presenter)})</span>` : ''}${i.discussion ? `<div style="white-space:pre-wrap">${esc(i.discussion)}</div>` : ''}${rs.filter(r => r.item === i.seq).map(res).join('')}</div>`).join('')}` : c.agenda ? `<h3>${esc(tr('جدول الأعمال'))}</h3><div style="white-space:pre-wrap">${esc(uT(c.agenda))}</div>` : ''}
    ${c.minutes ? `<h3>${esc(tr('المحضر'))}</h3><div style="white-space:pre-wrap">${esc(uT(c.minutes))}</div>` : ''}
    ${rs.some(r => !items.some(i => i.seq === r.item)) ? `<h3>${esc(tr('القرارات'))}</h3>${rs.filter(r => !items.some(i => i.seq === r.item)).map(res).join('')}` : ''}
    ${v ? `<h3>${esc(tr('التواقيع'))}</h3><table><thead><tr><th>${esc(tr('الاسم'))}</th><th>${esc(tr('الصفة'))}</th><th>${esc(tr('التوقيع'))}</th><th>${esc(tr('الوقت'))}</th></tr></thead><tbody>
      ${(v.signatures || []).map(s => `<tr><td>${esc(uN(s.name) || '')}</td><td>${esc(tr(GM_ROLE[s.role] || ''))}</td><td>${/^data:image\/png;base64,[A-Za-z0-9+/=]+$/.test(s.signature || '') ? `<img src="${s.signature}" alt="" style="height:40px;background:#fff;border-radius:4px">` : esc(tr(s.via === 'link' ? 'وقّع من رابطه الخاص' : s.via === 'account' ? 'وقّع من حسابه' : 'وقّع'))}</td><td class="num">${dt16(s.at)}</td></tr>`).join('')}
      ${(v.missing || []).map(s => `<tr><td>${esc(uN(s.name))}</td><td>${esc(tr(GM_ROLE[s.role] || ''))}</td><td colspan="2">${esc(tr('لم يوقّع'))}: ${esc(uN(s.reason) || '')}</td></tr>`).join('')}</tbody></table>
      <p class="small">${esc(tr('اعتُمد في'))} <span class="num">${dt16(v.approved_at)}</span>${v.approved_by_name ? ' · ' + esc(uT(v.approved_by_name)) : ''}. ${esc(tr('التواقيع داخل نظام وعد: تثبت الاسم والوقت والنص، وليست توقيعا رقميا موثقا من مزود معتمد.'))}</p>
      <p class="small" dir="ltr" style="word-break:break-all">SHA-256 ${esc(v.text_hash || '')}</p>` : ''}</div>`;
}
async function minutesVersion(id) {
  let v; try { v = await db.rpc('gov_minutes_version', { p_id: id }); } catch (e) { return toast(e.message); }
  const d = modal(tr('محضر معتمد') + ' · ' + tr('الإصدار') + ' ' + v.version, `${v.latest ? '' : `<div class="note small">${esc(tr('حلّ محله إصدار أحدث، ويبقى محفوظا كما اعتُمد.'))}</div>`}<div id="mvd">${minutesHtml(v.content, v)}</div>
    <div class="row" style="gap:6px;margin-top:10px">${grcBtn('mvp', 'طباعة وتصدير', 1)}${v.match ? bdg('النص مطابق لبصمته', 'ok') : bdg('النص لا يطابق بصمته', 'bad')}</div>`, { wide: true });
  $('#mvp', d).onclick = () => exportMenu($('#mvd', d).cloneNode(true), tr('محضر') + ' ' + (v.content.no || ''), tr('محضر اجتماع'));
}
// signing: the member reads the exact text, writes his name and may draw his signature
function minutesSign(m, send) {
  const d = modal(tr('توقيع المحضر'), `<div class="card" style="max-height:46vh;overflow:auto">${minutesHtml(m.content)}</div><div class="fg">${field('اسمك الكامل', inp('n', m.me || '', 'required maxlength="150"'))}</div><p class="small muted">${esc(tr('ارسم توقيعك (اختياري)'))}</p><div id="mspad"></div>
    <label class="row small" style="gap:8px;margin-top:8px"><input type="checkbox" name="ok" style="width:auto"> ${esc(tr('قرأت المحضر وأعتمده وأوقّعه'))}</label><p class="small muted">${esc(tr('يُحفظ اسمك ووقت التوقيع وبصمة هذا النص. هو توقيع داخل وعد، وليس توقيعا رقميا موثقا من مزود معتمد.'))}</p>`,
    { ok: tr('اعتماد وتوقيع'), wide: true, onOk: async f => { if (!f.ok) throw new Error(tr('أكّد أنك قرأت المحضر')); await send('sign', null, f.n, pad.empty() ? null : pad.png()); toast(tr('وُقّع المحضر')); } });
  const pad = signPad($('#mspad', d));
}
// a vote against or an abstention asks for its reason (it goes into the minutes)
function voteAsk(v, send) { if (v === 'for') return send(null);
  modal(tr(GV_V[v]), `<div class="fg">${field('السبب (يُثبت في المحضر)', '<textarea name="n" rows="3" maxlength="4000" required></textarea>', 'wide')}</div>`, { ok: tr('تسجيل الصوت'), onOk: async f => { if ((f.n || '').trim().length < 3) throw new Error(tr('اكتب السبب')); await send(f.n); } }); }

/* ---------- the board pack: one PDF in the agenda's order, with the reader's name across every page ---------- */
const wmText = who => who + ' · ' + today();
function wmDraw(g, w, h, txt) { g.save(); g.translate(w / 2, h / 2); g.rotate(-Math.PI / 5); g.textAlign = 'center'; g.fillStyle = 'rgba(120,20,20,.13)'; g.font = `700 ${Math.round(w / 16)}px sans-serif`; [-0.32, 0, 0.32].forEach(k => g.fillText(txt, 0, h * k)); g.restore(); }
const cvJpeg = c => ({ w: c.width, h: c.height, data: Uint8Array.from(atob(c.toDataURL('image/jpeg', 0.85).split(',')[1]), ch => ch.charCodeAt(0)) });
async function docPages(f, who) {   // a PDF or a picture as pages with the watermark; null for a kind the browser cannot draw
  const out = [];
  if (/pdf/.test(f.mime || '') || /\.pdf$/i.test(f.name || '')) {
    const lib = await cvPdfLib(), doc = await lib.getDocument({ data: f.u, isEvalSupported: false }).promise; if (doc.numPages > 300) throw new Error(tr('المستند طويل جدا'));
    for (let p = 1; p <= doc.numPages; p++) { const pg = await doc.getPage(p), v0 = pg.getViewport({ scale: 1 }), vp = pg.getViewport({ scale: Math.min(2, 1500 / v0.width) }), c = document.createElement('canvas'); c.width = Math.round(vp.width); c.height = Math.round(vp.height);
      const g = c.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, c.width, c.height); await pg.render({ canvasContext: g, viewport: vp }).promise;
      const a = document.createElement('canvas'), k = Math.min(1240 / c.width, 1754 / c.height), w = c.width * k, h = c.height * k; a.width = 1240; a.height = 1754;   // a wide page keeps its shape on the A4 sheet
      const ga = a.getContext('2d'); ga.fillStyle = '#fff'; ga.fillRect(0, 0, 1240, 1754); ga.drawImage(c, (1240 - w) / 2, (1754 - h) / 2, w, h); wmDraw(ga, 1240, 1754, wmText(who)); out.push(cvJpeg(a)); }
    return out; }
  if (/^image\//.test(f.mime || '')) { const u = URL.createObjectURL(new Blob([f.u], { type: f.mime })); try { const im = new Image(); im.src = u; await im.decode(); const k = Math.min(1, 1500 / im.naturalWidth), c = document.createElement('canvas'); c.width = 1240; c.height = 1754;
      const g = c.getContext('2d'), r = Math.min(1160 / im.naturalWidth, 1674 / im.naturalHeight, 2 * k + 1); g.fillStyle = '#fff'; g.fillRect(0, 0, c.width, c.height); const w = im.naturalWidth * r, h = im.naturalHeight * r; g.drawImage(im, (c.width - w) / 2, 40, w, h); wmDraw(g, c.width, c.height, wmText(who)); return [cvJpeg(c)]; } finally { URL.revokeObjectURL(u); } }
  return null;
}
async function packBuild(m, items, docs, load, who, body) {
  const pages = [], rest = [], order = docs.slice().sort((a, b) => (a.item || 999) - (b.item || 999));
  const cover = document.createElement('div');
  for (const d of order) { let ps = null; try { const f = await load(d.id); ps = await docPages(f, who); } catch (e) { ps = null; } if (ps) { d.pages = ps.length; pages.push(...ps); } else { d.pages = 0; rest.push(d); } }
  cover.innerHTML = `<h2>${esc(tr('حزمة الاجتماع'))} · ${esc(body)}</h2><p><span class="num">${dt16(m.at)}</span>${m.place ? ' · ' + esc(uT(m.place)) : ''}</p><p class="small"><b>${esc(tr('نسخة'))}:</b> ${esc(wmText(who))}</p><h3>${esc(tr('جدول الأعمال'))}</h3>
    ${items.length ? `<table><tbody>${items.map(i => `<tr><td class="num">${i.seq}</td><td>${esc(uT(i.title))}</td><td>${esc(tr(GA_KIND[i.kind] || ''))}</td><td>${order.filter(d => d.item === i.seq).map(d => esc(uT(d.title)) + (d.pages ? ` <span class="num">(${d.pages})</span>` : ' *')).join('<br>')}</td></tr>`).join('')}</tbody></table>` : `<div style="white-space:pre-wrap">${esc(uT(m.agenda) || '')}</div>`}
    ${order.some(d => !d.item) ? `<h3>${esc(tr('مستندات أخرى'))}</h3>${order.filter(d => !d.item).map(d => `<div>• ${esc(uT(d.title))}${d.pages ? '' : ' *'}</div>`).join('')}` : ''}${rest.length ? `<p class="small">* ${esc(tr('ملف يُفتح وحده (ليس PDF أو صورة)'))}</p>` : ''}`;
  let head = []; try { head = await pdfPages(docSheet(cover, tr('حزمة الاجتماع'))); } catch (e) { /* a browser that cannot draw the cover still gets the documents */ }
  if (!head.length && !pages.length) throw new Error(tr('لا توجد مستندات يمكن جمعها'));
  anSave(PP.pdfFromJpegs(head.concat(pages), tr('حزمة الاجتماع')), tr('حزمة الاجتماع') + ' ' + saT(m.at).slice(0, 10) + '.pdf');
}
async function gpBytes(token, id) {
  const r = await fetch(CFG.url + '/functions/v1/files', { method: 'POST', headers: { apikey: CFG.key, Authorization: 'Bearer ' + CFG.key, 'Content-Type': 'application/json' }, body: JSON.stringify({ action: 'gov_url', token, id }) }), j = await r.json().catch(() => ({}));
  if (!r.ok || j.error) throw new Error(j.error || tr('تعذّر تحميل المرفق، حاول مرة أخرى'));
  if (j.data) { const bin = atob(j.data), u = new Uint8Array(bin.length); for (let i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i); return { u, name: j.name, mime: j.mime }; }
  const f = await fetch(j.url); if (!f.ok) throw new Error(tr('تعذّر تحميل المرفق، حاول مرة أخرى')); return { u: new Uint8Array(await f.arrayBuffer()), name: j.name, mime: j.mime };
}
// the documents of a meeting for a member: the pack, each document with his name on it, his comments
function memberDocs(docs, api) {
  return docs.map(d => `<div class="small" style="padding:4px 0;border-bottom:1px solid var(--line)"><button type="button" class="btn sm" data-mdo="${d.id}">📎 ${esc(uT(d.title))}</button>${d.item ? ` <span class="muted">${esc(tr('البند'))} <span class="num">${d.item}</span></span>` : ''} <button type="button" class="btn sm" data-mdn="${d.id}">${esc(tr('تعليق'))}</button>
    ${(d.notes || []).map(n => `<div class="muted">${esc(n.by || '')}${n.shared ? '' : ' · ' + esc(tr('خاص بي'))}: ${esc(uT(n.body))}</div>`).join('')}</div>`).join('') + (docs.length ? `<button type="button" class="btn sm pri" data-mpk="${esc(api.id)}" style="margin-top:6px">${esc(tr('حزمة الاجتماع PDF'))}</button>` : '');
}
function memberDocsBind(root, meetings, load, note, who, body, again) {
  $$('[data-mpk]', root).forEach(b => b.onclick = () => busy(b, async () => { const m = meetings.find(x => x.id === b.dataset.mpk); toast(tr('تُجمع الحزمة على جهازك…')); try { await packBuild(m, m.items || [], m.docs, load, who, body(m)); } catch (e) { toast(e.message); } }));
  $$('[data-mdo]', root).forEach(b => b.onclick = () => busy(b, async () => { try { const f = await load(b.dataset.mdo), ps = await docPages(f, who).catch(() => null); if (ps) anSave(PP.pdfFromJpegs(ps, f.name), String(f.name || 'doc').replace(/\.\w+$/, '') + '.pdf'); else govSave(f.u, f.name, f.mime); } catch (e) { toast(e.message); } }));
  $$('[data-mdn]', root).forEach(b => b.onclick = () => modal(tr('تعليق'), `<div class="fg">${field('تعليقك', '<textarea name="b" rows="3" maxlength="4000" required></textarea>', 'wide')}<label class="row small wide" style="gap:8px"><input type="checkbox" name="s" style="width:auto"> ${esc(tr('يراه بقية الأعضاء وأمانة المجلس'))}</label></div>`,
    { ok: tr('حفظ'), onOk: async f => { await note(b.dataset.mdn, f.b, !!f.s); again(); } }));
}

/* ---------- the meeting's file (#/gov?t=meeting&id=) ---------- */
async function govMeetingFile(box, bodies, q) {
  const id = q && q.get && q.get('id'), one = r => r[0];
  const [m, items, att, mem, docs, rs, inv, notes] = await Promise.all([db.get('gov_meetings', { id: 'eq.' + id }).then(one), db.get('gov_agenda_items', { meeting_id: 'eq.' + id, order: 'seq' }), db.get('gov_attendance', { meeting_id: 'eq.' + id }),
    db.get('gov_members', { company_id: 'eq.' + S.cid, order: 'name' }), db.get('gov_docs', { meeting_id: 'eq.' + id, select: 'id,title,file_name,mime,agenda_id,seq', order: 'seq,created_at' }), db.get('gov_resolutions', { meeting_id: 'eq.' + id, order: 'no' }),
    db.get('gov_invites', { meeting_id: 'eq.' + id }), db.get('gov_doc_notes', { shared: 'is.true' }).catch(() => [])]);
  if (!m) { box.innerHTML = `<div class="err">${esc(tr('الاجتماع غير موجود'))}</div>`; return; }
  const b = bodies.find(x => x.id === m.body_id) || {}, ms = mem.filter(x => x.body_id === m.body_id && (!x.until || x.until >= saT(m.at).slice(0, 10))), locked = m.minutes_status === 'approved', w = govW() && !locked, asm = b.kind === 'assembly';
  const st = await db.rpc('gov_minutes_state', { p_meeting: id }), iNo = i => (items.find(x => x.id === i) || {}).seq, voters = ms.filter(x => !['secretary', 'observer'].includes(x.role)), here = att.filter(a => ['present', 'remote', 'proxy'].includes(a.status) && voters.some(v => v.id === a.member_id)).length;
  const [sh, sq, hold] = asm ? await Promise.all([db.get('gov_share_att', { meeting_id: 'eq.' + id }), db.rpc('gov_share_quorum', { p_meeting: id }), db.get('share_holders', { company_id: 'eq.' + S.cid, order: 'name' }).catch(() => [])]) : [[], null, []];
  box.innerHTML = `<div class="card" style="margin-bottom:14px"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:6px"><div><h2 style="margin:0"><span class="num">${esc(m.no)}</span> · ${esc(uN(b.name) || '')}</h2><div class="small muted"><span class="num">${dt16(m.at)}</span>${m.ended_at ? ` – <span class="num">${dt16(m.ended_at).slice(11)}</span>` : ''}${m.place ? ' · ' + esc(uT(m.place)) : ''} · ${esc(tr(GM_ST[m.status]))} · ${bdg(...MIN_ST[m.minutes_status])} ${esc(tr('الإصدار'))} <span class="num">${m.minutes_version}</span></div></div>
      <div class="row" style="gap:6px;flex-wrap:wrap"><button type="button" class="btn sm" id="gmlog">${esc(tr('سجل التغييرات'))}</button><a class="btn sm" href="#/gov?t=meetings">${esc(tr('كل الاجتماعات'))}</a></div></div>
      ${locked ? `<div class="note small">${esc(tr('اعتُمد المحضر وقُفل الاجتماع. متابعة تنفيذ القرارات مستمرة، والتصحيح بإصدار جديد.'))}</div>` : ''}</div>`
    + grcCard('gfi', 'جدول الأعمال', w ? grcBtn('gfin', '+ بند', 1) : '', tbl([{ t: '#', r: 1, h: i => String(i.seq) }, { t: 'البند', h: i => esc(uT(i.title)) + `<div class="small muted">${lab(GA_KIND, i.kind)}${i.presenter ? ' · ' + esc(i.presenter) : ''}${i.minutes_planned ? ` · <span class="num">${i.minutes_planned}</span> ${esc(tr('دقيقة'))}` : ''}</div>` },
        { t: 'القرارات', h: i => rs.filter(r => r.agenda_id === i.id).map(r => `<span class="num">${esc(r.no)}</span> ${goutB(r)}`).join('<br>') || '—' }, { t: 'المستندات', r: 1, h: i => String(docs.filter(d => d.agenda_id === i.id).length) }, { t: 'المداولات', h: i => i.discussion ? bdg('مكتوبة', 'ok') : '—' }], items, { onRow: w, empty: 'لا توجد بنود' }))
    + grcCard('gfa', 'الحضور', w ? grcBtn('gfas', 'حفظ الحضور', 1) : '', `<div class="tw"><table><thead><tr><th>${esc(tr('العضو'))}</th><th>${esc(tr('الحضور'))}</th><th>${esc(tr('الوكيل أو العذر'))}</th></tr></thead><tbody>${ms.map(x => { const a = att.find(z => z.member_id === x.id) || {}; return `<tr><td>${esc(uN(x.name))} <span class="small muted">${esc(tr(GM_ROLE[x.role]))}</span></td><td><select data-ga="${x.id}" style="width:auto" ${w ? '' : 'disabled'} aria-label="${esc(tr('الحضور'))}"><option value="">—</option>${Object.entries(GAT).map(([k, t]) => opt(k, tr(t), a.status || '')).join('')}</select></td>
        <td><input data-gp="${x.id}" maxlength="150" value="${esc(a.proxy_for || '')}" ${w ? '' : 'disabled'} aria-label="${esc(tr('الوكيل أو العذر'))}"></td></tr>`; }).join('')}</tbody></table></div><p class="small">${esc(tr('الأعضاء المصوّتون الحاضرون'))} <b class="num">${here}</b> / <b class="num">${voters.length}</b> (<span class="num">${voters.length ? Math.round(100 * here / voters.length) : 0}%</span>)${b.quorum_pct && !asm ? ` · ${esc(tr('نصاب المنشأة'))} <span class="num">${+b.quorum_pct}%</span> ${voters.length && 100 * here >= b.quorum_pct * voters.length ? bdg('اكتمل', 'ok') : bdg('لم يكتمل', 'bad')}` : ''}. <span class="muted">${esc(tr('تأكيد النصاب يبقى لأمين السر في بيانات الاجتماع.'))}</span></p>`)
    + (asm ? grcCard('gfs', 'المساهمون الحاضرون', w && hold.length ? grcBtn('gfsn', '+ مساهم', 1) : '', tbl([{ t: 'المساهم', h: x => esc(uN((hold.find(h => h.id === x.holder_id) || {}).name) || '') }, { t: 'الأسهم', r: 1, h: x => String(x.shares) }, { t: 'الحضور', h: x => lab(GAT, x.mode) + (x.proxy_name ? ' · ' + esc(x.proxy_name) : '') }, { t: '', h: x => w ? `<button type="button" class="btn sm danger" data-gsx="${x.holder_id}">${esc(tr('إزالة'))}</button>` : '' }], sh, { empty: 'لم يُسجل حضور مساهمين' })
        + `<p class="small">${esc(tr('الأسهم الممثلة'))} <b class="num">${sq.represented}</b> / <b class="num">${sq.capital}</b> (<b class="num">${sq.pct}%</b>)${sq.required ? ` · ${esc(tr('نصاب المنشأة'))} <span class="num">${+sq.required}%</span> ${sq.met ? bdg('اكتمل', 'ok') : bdg('لم يكتمل', 'bad')}` : ` · <span class="muted">${esc(tr('حدد النصاب في بيانات الجمعية من نظام المنشأة الأساس (للتحقق)'))}</span>`}</p>`) : '')
    + grcCard('gfr', 'القرارات', w ? `<span class="small muted">${esc(tr('تُضاف من بيانات الاجتماع'))}</span>` : '', tbl([{ t: 'القرار', h: r => `<span class="num">${esc(r.no)}</span> ${esc(uT(r.text))}${iNo(r.agenda_id) ? ` <span class="small muted">${esc(tr('البند'))} <span class="num">${iNo(r.agenda_id)}</span></span>` : ''}` },
        { t: 'النتيجة', h: r => goutB(r) + (r.vote_result ? `<div class="small muted num">${r.votes_for} / ${r.votes_against} / ${r.votes_abstain} · ${r.vote_result.pct}%</div>` : '') }, { t: '', h: r => (w && asm && r.vote_status !== 'closed' ? `<button type="button" class="btn sm" data-gsv="${r.id}">${esc(tr('التصويت بالأسهم'))}</button> ` : '') + (r.vote_status ? `<button type="button" class="btn sm" data-gvw="${r.id}">${esc(tr('الأصوات والأسباب'))}</button>` : '') }], rs, { empty: 'لا توجد قرارات' }))
    + grcCard('gfd', 'حزمة المجلس', docs.length ? grcBtn('gfpk', 'حزمة الاجتماع PDF', 0) : '', docs.map(d => `<div class="small row" style="justify-content:space-between;border-bottom:1px solid var(--line);padding:4px 0;gap:6px;flex-wrap:wrap"><a href="#" data-gdl="${d.id}">📎 ${esc(uT(d.title))}</a><span class="row" style="gap:6px"><select data-gdi="${d.id}" style="width:auto" ${w ? '' : 'disabled'} aria-label="${esc(tr('البند'))}">${none(d.agenda_id || '', tr('بلا بند'))}${items.map(i => opt(i.id, i.seq + '. ' + uT(i.title.slice(0, 40)), d.agenda_id || '')).join('')}</select>
          <input type="number" data-gds="${d.id}" value="${d.seq}" min="1" max="999" style="width:70px" ${w ? '' : 'disabled'} aria-label="${esc(tr('الترتيب'))}"></span>${notes.filter(n => n.doc_id === d.id).map(n => `<div class="muted" style="flex-basis:100%">${esc(uN((mem.find(x => x.id === n.member_id) || {}).name) || '')}: ${esc(uT(n.body))}</div>`).join('')}</div>`).join('') || `<p class="muted small">${esc(tr('ارفع المستندات من بيانات الاجتماع'))}</p>`)
    + grcCard('gfv', 'الدعوات', govW() && m.status === 'planned' ? grcBtn('gfvs', inv.length ? 'دعوة من لم يُدع' : 'إرسال الدعوة', !inv.length) : '', tbl([{ t: 'العضو', h: i => esc(uN((mem.find(x => x.id === i.member_id) || {}).name) || '') }, { t: 'أُرسلت', h: i => `<span class="num">${dt16(i.sent_at)}</span>` }, { t: 'الرد', h: i => i.rsvp ? bdg(GRSVP[i.rsvp], i.rsvp === 'no' ? 'bad' : 'ok') + (i.rsvp_note ? ' ' + esc(i.rsvp_note) : '') : i.seen_at ? bdg('اطلع', 'wait') : '—' }], inv, { empty: 'لم تُرسل دعوات' })
        + `<p class="small muted">${esc(tr('تصل الدعوة في الجرس وعلى الجوال وفي بوابة العضو أو رابطه الخاص، ويبقى تاريخ إرسالها إثباتا للمدة.'))}${b.notice_days != null ? ` ${esc(tr('مدة الإشعار لدى المنشأة'))} <span class="num">${b.notice_days}</span> ${esc(tr('يوما (للتحقق)'))}` : ''}</p>${inv.length ? `<div class="row" style="gap:6px">${grcBtn('gfvm', 'نص الدعوة للإرسال')}${govW() ? `<button type="button" class="btn sm" data-gmn="${m.id}">${esc(tr('إشعار كل عضو'))}</button>` : ''}</div>` : ''}${asm && govW() && m.status === 'planned' ? `<div class="row" style="gap:6px;margin-top:6px"><button type="button" class="btn sm" data-gsc="${m.id}">${esc(tr('دعوة المساهمين للجمعية'))}</button></div>` : ''}`)
    + grcCard('gfm', 'المحضر', `<div class="row" style="gap:6px;flex-wrap:wrap">${govW() && m.minutes_status === 'draft' ? grcBtn('gmc', 'عرض على الأعضاء', 1) : ''}${govW() && m.minutes_status === 'circulated' ? grcBtn('gmf', 'الاعتماد النهائي وقفل المحضر', 1) : ''}${govW() && locked ? grcBtn('gmx', 'تصحيح بإصدار جديد') : ''}${grcBtn('gmp', 'معاينة وطباعة')}</div>`,
        `${m.correction_reason ? `<p class="small">${bdg('تصحيح', 'wait')} ${esc(m.correction_reason)}</p>` : ''}${m.minutes_status === 'circulated' ? `<p class="small">${esc(tr('لم يوقّع بعد'))}: ${st.missing.map(x => esc(uN(x.name))).join('، ') || esc(tr('وقّع الجميع'))}</p>` : ''}
         ${tbl([{ t: 'الإصدار', r: 1, h: v => String(v.version) }, { t: 'اعتُمد', h: v => `<span class="num">${dt16(v.at)}</span>${v.by ? ' · ' + esc(v.by) : ''}` }, { t: 'التواقيع', r: 1, h: v => String(v.signed) }, { t: 'الحالة', h: v => v.superseded ? bdg('سابق') : bdg('المعتمد', 'ok') + (v.reason ? `<div class="small muted">${esc(uN(v.reason))}</div>` : '') }], st.versions, { onRow: true, empty: 'لم يُعتمد محضر بعد' })}`);
  const go = (fn, a) => async () => { try { await db.rpc(fn, Object.assign({ p_meeting: id }, a || {})); route(); } catch (e) { toast(e.message); } }, on = (s, f) => { const x = $(s, box); if (x) x.onclick = f; };
  on('#gmlog', () => areaLog('gov', id, 365));
  const iForm = i => grcForm('gov_agenda_items', 'بند جدول الأعمال', [['seq', 'الترتيب', 'num', { min: 1, mx: 200, def: items.length + 1, req: 1 }], ['title', 'البند', 'text', { req: 1, max: 300, wide: 1 }], ['kind', 'النوع', 'sel', { m: GA_KIND, def: 'decision' }], ['presenter', 'مقدم البند', 'text', { max: 150 }], ['minutes_planned', 'المدة بالدقائق', 'num', { min: 1, mx: 600 }], ['discussion', 'خلاصة المداولات (تدخل المحضر)', 'area', { max: 8000, rows: 5 }]], i, { add: { meeting_id: id } });
  on('#gfin', () => iForm(null)); if (w) bindRows($('#gfi', box), items, iForm);
  on('#gfas', () => busy($('#gfas', box), async () => { try { for (const x of ms) { const s = $(`[data-ga="${x.id}"]`, box).value, p = blank($(`[data-gp="${x.id}"]`, box).value.trim()), old = att.find(a => a.member_id === x.id), k = { meeting_id: 'eq.' + id, member_id: 'eq.' + x.id };
      if (!s) { if (old) await db.del('gov_attendance', k); continue; } if (old) { if (old.status !== s || (old.proxy_for || null) !== p) await db.upd('gov_attendance', k, { status: s, proxy_for: p }); } else await db.ins('gov_attendance', { company_id: S.cid, meeting_id: id, member_id: x.id, status: s, proxy_for: p }); }
    toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } }));
  on('#gfsn', () => dlg(tr('مساهم حاضر'), `<div class="fg">${field('المساهم', `<select name="h" required>${hold.filter(h => !sh.some(x => x.holder_id === h.id)).map(h => opt(h.id, uN(h.name))).join('')}</select>`)}${field('الحضور', `<select name="m">${['present', 'remote', 'proxy'].map(k => opt(k, tr(GAT[k]), 'present')).join('')}</select>`)}${field('اسم الوكيل', inp('p', '', 'maxlength="150"'))}</div>`,
    async f => { await db.ins('gov_share_att', { company_id: S.cid, meeting_id: id, holder_id: f.h, mode: f.m, proxy_name: blank(f.p) }); }));
  $$('[data-gsx]', box).forEach(x => x.onclick = () => busy(x, async () => { try { await db.del('gov_share_att', { meeting_id: 'eq.' + id, holder_id: 'eq.' + x.dataset.gsx }); route(); } catch (e) { toast(e.message); } }));
  $$('[data-gsv]', box).forEach(x => x.onclick = () => { if (!sh.length) return toast(tr('سجّل المساهمين الحاضرين أولا')); dlg(tr('التصويت بالأسهم'), sh.map(a => `<div class="row small" style="justify-content:space-between;padding:4px 0;border-bottom:1px solid var(--line)"><span>${esc(uN((hold.find(h => h.id === a.holder_id) || {}).name) || '')} <span class="num muted">${a.shares}</span></span><select name="v_${a.holder_id}" style="width:auto">${Object.entries(GV_V).map(([k, t]) => opt(k, tr(t), 'for')).join('')}</select></div>`).join('') + `<p class="small muted">${esc(tr('يُسجل التصويت مرة واحدة ويُقفل. الأغلبية من إعداد الجمعية (للتحقق من نظام المنشأة الأساس).'))}</p>`,
    async f => { const v = {}; sh.forEach(a => { v[a.holder_id] = f['v_' + a.holder_id]; }); const r = await db.rpc('gov_share_vote', { p_res: x.dataset.gsv, p_votes: v }); toast(tr(r.passed ? 'أُقر القرار' : 'لم تتحقق الأغلبية') + ' ' + r.pct + '%'); }, { ok: tr('تسجيل وإغلاق') }); });
  $$('[data-gvw]', box).forEach(x => x.onclick = () => govVotesDlg(rs.find(r => r.id === x.dataset.gvw), mem));
  $$('[data-gdl]', box).forEach(x => x.onclick = e => { e.preventDefault(); govDocLink(x.dataset.gdl); });
  $$('[data-gdi],[data-gds]', box).forEach(x => x.onchange = async () => { const d = x.dataset.gdi || x.dataset.gds; try { await db.upd('gov_docs', { id: 'eq.' + d }, x.dataset.gdi ? { agenda_id: blank(x.value) } : { seq: +x.value || 100 }); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } });
  on('#gfpk', () => busy($('#gfpk', box), async () => { toast(tr('تُجمع الحزمة على جهازك…')); try { await packBuild(m, items, docs.map(d => Object.assign({}, d, { item: iNo(d.agenda_id) })), i => fileBytes('gov_docs', i), S.myEmp ? S.myEmp.full_name : tr('أمانة المجلس'), b.name || ''); } catch (e) { toast(e.message); } }));
  on('#gfvs', () => busy($('#gfvs', box), async () => { try { const r = await db.rpc('gov_invite_send', { p_meeting: id }); toast(tr('أُرسلت الدعوة') + ': ' + r.sent + (r.short ? ' · ' + tr('المدة أقل من مدة الإشعار لدى المنشأة') : '')); route(); } catch (e) { toast(e.message); } }));
  on('#gfvm', () => { const t = tr('ندعوكم لحضور اجتماع') + ' ' + (b.name || '') + ' ' + tr('يوم') + ' ' + atLocal(m.at).replace('T', ' ') + (m.place ? ' ' + tr('في') + ' ' + m.place : '') + '. ' + tr('جدول الأعمال والمستندات في بوابة المجلس.'); const d = modal(tr('نص الدعوة للإرسال'), `<textarea id="gvt" rows="5">${esc(t)}</textarea><div class="row" style="gap:8px;margin-top:8px"><a class="btn" target="_blank" rel="noopener" href="https://wa.me/?text=${encodeURIComponent(t)}">${esc(tr('واتساب'))}</a><a class="btn" href="mailto:${encodeURIComponent(ms.map(x => x.email).filter(Boolean).join(','))}?subject=${encodeURIComponent(tr('دعوة اجتماع') + ' ' + (b.name || ''))}&body=${encodeURIComponent(t)}">${esc(tr('من بريد المنشأة'))}</a></div>`); $('#gvt', d).select(); });
  govNotifyBind(box);   // 0327: notice to each member, the call to each shareholder
  on('#gmc', () => busy($('#gmc', box), go('gov_minutes_circulate')));
  on('#gmp', () => { const d = modal(tr('المحضر'), `<div id="mvd">${minutesHtml(st.content)}</div><div class="row" style="margin-top:8px">${grcBtn('mvp', 'طباعة وتصدير', 1)}</div>`, { wide: true }); $('#mvp', d).onclick = () => exportMenu($('#mvd', d).cloneNode(true), tr('محضر') + ' ' + m.no, tr('مسودة محضر')); });
  on('#gmf', () => minutesFinal(id, st.missing));
  on('#gmx', () => dlg(tr('تصحيح بإصدار جديد'), `<p class="small">${esc(tr('يبقى الإصدار المعتمد كما هو، ويُفتح إصدار جديد يمر بالعرض والتوقيع والاعتماد من جديد.'))}</p><div class="fg">${field('سبب التصحيح', '<textarea name="r" rows="3" maxlength="1000" required></textarea>', 'wide')}</div>`, async f => { await db.rpc('gov_minutes_correct', { p_meeting: id, p_reason: f.r }); }));
  bindRows($('#gfm', box), st.versions, v => minutesVersion(v.id));
}
// final approval: a written reason for every signature that is missing
function minutesFinal(id, missing) {
  dlg(tr('الاعتماد النهائي وقفل المحضر'), `<p class="small">${esc(tr('بعد الاعتماد يُقفل النص والحضور والقرارات والمستندات، ولا يفتحها أحد. التصحيح بإصدار جديد.'))}</p>${missing.length ? `<p class="small"><b>${esc(tr('لم يوقّع بعد. اطلب توقيعه أو اكتب السبب:'))}</b></p>` : ''}<div class="fg">${missing.map(x => field(x.name + ' · ' + tr(GM_ROLE[x.role] || ''), inp('r_' + x.member_id, '', 'maxlength="500"'), 'wide')).join('')}</div>`,
    async f => { const p = {}; missing.forEach(x => { p[x.member_id] = f['r_' + x.member_id]; }); await db.rpc('gov_minutes_finalize', { p_meeting: id, p_missing: p }); toast(tr('اعتُمد المحضر وقُفل')); }, { ok: tr('اعتماد وقفل'), wide: true });
}
async function govVotesDlg(r, mem) {
  const vs = await db.get('gov_votes', { resolution_id: 'eq.' + r.id, order: 'at' }).catch(() => []), q = r.vote_result || {};
  modal(r.no, `<p>${esc(uT(r.text))}</p>${r.vote_status === 'closed' ? `<p>${goutB(r)} <span class="num">${q.pct == null ? '' : q.pct + '%'}</span> <span class="small muted">${esc(tr('محسوبة على'))}: ${esc(tr(GMAJ[q.rule] || ''))} · ${esc(tr('المطلوب أكثر من'))} <span class="num">${q.needed_pct == null ? '' : +q.needed_pct + '%'}</span>${q.casting ? ' · ' + esc(tr('رجّح صوت الرئيس')) : ''}</span></p>` : `<p>${bdg('تصويت مفتوح', 'wait')}</p>`}
    ${tbl([{ t: 'العضو', h: v => esc(uN((mem.find(m => m.id === v.member_id) || {}).name) || '') }, { t: 'الصوت', h: v => lab(GV_V, v.vote) }, { t: 'السبب', h: v => esc(uN(v.note) || '') }], vs, { empty: 'لا توجد أصوات فردية' })}`, { wide: true });
}

/* ---------- the member's file ---------- */
async function govMemberFile(id) {
  let r; try { r = await db.rpc('gov_member_record', { p_member: id }); } catch (e) { return toast(e.message); }
  const f = r.file || {}, m = r.member, CAT = { executive: 'تنفيذي', non_executive: 'غير تنفيذي', independent: 'مستقل' }, row = (l, v) => v == null || v === '' ? '' : `<tr><td>${esc(tr(l))}</td><td style="white-space:pre-wrap">${esc(String(v))}</td></tr>`;
  const d = modal(uN(m.name), `<div id="gmf0"><h2>${esc(uN(m.name))}</h2><table><tbody>${row('الصفة', tr(GM_ROLE[m.role]) + (f.category ? ' · ' + tr(CAT[f.category]) : ''))}${row('الجنسية', f.nationality)}${row('رقم الهوية', f.id_no)}${row('الجوال', f.phone)}${row('البريد', m.email)}${row('تاريخ الميلاد', f.birth_date)}${row('جهة التعيين', f.appointed_by)}${row('تاريخ التعيين', f.appointed_on)}${row('المؤهلات', f.qualifications)}${row('الخبرات', f.experience)}${row('عضويات أخرى', f.other_boards)}${row('أسهم يملكها', f.shares_owned)}${row('سبب انتهاء العضوية', f.end_reason)}</tbody></table>
      <h3>${esc(tr('عضوياته في المنشأة'))}</h3>${tbl([{ t: 'المجلس أو اللجنة', h: b => esc(uT(b.body)) }, { t: 'الصفة', h: b => lab(GM_ROLE, b.role) }, { t: 'من', h: b => fdate(b.since) }, { t: 'إلى', h: b => fdate(b.until) }], r.bodies, { search: false })}
      <p class="small">${esc(tr('حضر'))} <b class="num">${r.attendance.attended}</b> ${esc(tr('من'))} <b class="num">${r.attendance.meetings}</b> · ${esc(tr('أصوات'))} <b class="num">${r.votes}</b> · ${esc(tr('محاضر وقّعها'))} <b class="num">${r.signed}</b> · ${esc(tr('إفصاحات'))} <b class="num">${r.disclosures.length}</b></p></div>
    <div class="row" style="gap:6px">${govW() ? grcBtn('gmfe', 'تعديل الملف', 1) + grcBtn('gmfi', 'تقييم الاستقلالية السنوي') : ''}${grcBtn('gmfp', 'طباعة وتصدير')}</div>`, { wide: true });
  if ($('#gmfi', d)) $('#gmfi', d).onclick = () => { d.close(); govIndepDlg(id, m.name); };   // 0327
  $('#gmfp', d).onclick = () => exportMenu($('#gmf0', d).cloneNode(true), tr('ملف العضو') + ' ' + m.name);
  if ($('#gmfe', d)) $('#gmfe', d).onclick = () => { d.close(); dlg(uN(m.name), `<div class="fg">${[['category', 'التصنيف', 'opt', { m: CAT }], ['nationality', 'الجنسية', 'text', { max: 80 }], ['id_no', 'رقم الهوية', 'text', { max: 30 }], ['phone', 'الجوال', 'text', { max: 40 }], ['birth_date', 'تاريخ الميلاد', 'date'], ['appointed_by', 'جهة التعيين', 'text'], ['appointed_on', 'تاريخ التعيين', 'date'], ['shares_owned', 'أسهم يملكها', 'num', { min: 0 }],
      ['qualifications', 'المؤهلات', 'area', { max: 3000 }], ['experience', 'الخبرات', 'area', { max: 3000 }], ['other_boards', 'عضويات أخرى', 'area', { max: 3000 }], ['end_reason', 'سبب انتهاء العضوية', 'text', { max: 500 }], ['remun_exempt', 'لا يُصرف له مكافآت أو بدلات المجلس (مثل التنفيذي براتبه)', 'chk']].map(x => grcIn(x, f)).join('')}${field('بداية العضوية', `<input type="date" name="since" value="${esc(m.since || '')}">`)}${field('نهاية العضوية', `<input type="date" name="until" value="${esc(m.until || '')}">`)}</div>`,
    async x => { const p = {}; ['category', 'nationality', 'id_no', 'phone', 'birth_date', 'appointed_by', 'appointed_on', 'shares_owned', 'qualifications', 'experience', 'other_boards', 'end_reason'].forEach(k => { p[k] = blank(x[k]); }); p.remun_exempt = !!x.remun_exempt;
      if (r.file) await db.upd('gov_member_files', { member_id: 'eq.' + id }, p); else await db.ins('gov_member_files', Object.assign(p, { member_id: id, company_id: S.cid }));
      if ((m.since || '') !== x.since || (m.until || '') !== x.until) await db.upd('gov_members', { id: 'eq.' + id }, { since: blank(x.since), until: blank(x.until) }); }, { wide: true }); };
}

/* ---------- disclosures: the board and the executives, and a dated link for shareholders ---------- */
const discTable = rows => ['board', 'exec'].map(g => `<h3>${esc(tr(g === 'board' ? 'المجلس واللجان' : 'الإدارة التنفيذية'))}</h3>${tbl([{ t: 'الاسم', h: r => esc(uN(r.name)) + `<div class="small muted">${esc(String(r.role || '').split(' · ').map(x => tr(GM_ROLE[x] || x)).join(' · '))}</div>` },
  { t: 'الإفصاح', h: r => r.filed ? bdg(r.conflict ? 'أفصح عن مصلحة' : 'لا تعارض', r.conflict ? 'wait' : 'ok') + (r.details ? `<div class="small">${esc(uT(r.details))}</div>` : '') + (r.related ? `<div class="small muted">${esc(r.related)}</div>` : '') : bdg('لم يُقدّم', 'bad') }, { t: 'التاريخ', h: r => r.signed_at ? fdate(r.signed_at) : '—' }], rows.filter(r => r.grp === g), { empty: 'لا يوجد' })}`).join('');
async function govDiscCard(box, act) {
  const y = new Date().getFullYear(), r = await db.rpc('gov_disc_register', { p_company: S.cid, p_year: y }), el = document.createElement('div'); box.appendChild(el);
  el.innerHTML = grcCard('gdr7', 'سجل إفصاحات المجلس والإدارة التنفيذية', `<div class="row" style="gap:6px;flex-wrap:wrap">${govW() ? grcBtn('gdre', '+ تنفيذي') + grcBtn('gdrl', 'رابط للمساهمين', 1) : ''}${grcBtn('gdrp', 'تصدير وطباعة')}</div>`, `<div id="gdrt">${discTable(r.rows)}</div>
    <p class="small muted">${esc(tr('يفصح التنفيذي من «مهامي في الحوكمة والالتزام». للشركات المدرجة: المادة 89 من لائحة حوكمة الشركات (هيئة السوق المالية) تطلب السجل وإتاحته للمساهمين دون مقابل.'))}</p>
    ${r.links.map(l => `<div class="small row" style="justify-content:space-between;border-top:1px solid var(--line);padding:4px 0"><span>${esc(tr('رابط للمساهمين'))} · ${esc(tr('ينتهي'))} <span class="num">${dt16(l.expires)}</span> · ${esc(tr('فُتح'))} <span class="num">${l.opens}</span>${l.details ? ' · ' + esc(tr('مع التفاصيل')) : ''}</span><button type="button" class="btn sm danger" data-gdx="${l.id}">${esc(tr('إلغاء الرابط'))}</button></div>`).join('')}`);
  $('#gdrp', el).onclick = () => exportMenu($('#gdrt', el).cloneNode(true), tr('سجل الإفصاحات') + ' ' + y);
  if ($('#gdre', el)) $('#gdre', el).onclick = () => dlg(tr('عضو في الإدارة التنفيذية'), `<div class="fg">${field('الموظف', `<select name="e" required>${act.map(e => opt(e.id, uT(e.full_name) + ' (' + e.emp_no + ')')).join('')}</select>`)}<label class="row small" style="gap:8px"><input type="checkbox" name="on" checked style="width:auto"> ${esc(tr('مطلوب منه إفصاح سنوي'))}</label></div>`, async f => { await db.rpc('gov_exec_set', { p_company: S.cid, p_emp: f.e, p_on: !!f.on }); });
  if ($('#gdrl', el)) $('#gdrl', el).onclick = () => modal(tr('رابط للمساهمين'), `<div class="fg">${field('مدة الرابط بالأيام', inp('d', 30, 'type="number" min="1" max="90"'))}<label class="row small wide" style="gap:8px"><input type="checkbox" name="det" style="width:auto"> ${esc(tr('إظهار تفاصيل المصالح (بدونها: الاسم والصفة ووجود المصلحة فقط)'))}</label></div>`, { ok: tr('إنشاء الرابط'), onOk: async f => { const t = await db.rpc('gov_disc_link', { p_company: S.cid, p_year: y, p_days: +f.d, p_details: !!f.det }); setTimeout(() => linkShow('#/dr/' + t, tr('سجل الإفصاحات')), 80); } });
  $$('[data-gdx]', el).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('gov_disc_revoke', { p_id: b.dataset.gdx }); route(); } catch (e) { toast(e.message); } }));
}
// a link shown once (only its hash is kept): copy, WhatsApp, the company's own e-mail
function linkShow(hash, title) {
  const url = location.origin + location.pathname + hash, d = modal(title, `<p class="small muted">${esc(tr('انسخه الآن: لا يُعرض مرة أخرى.'))}</p><input readonly id="lk7" value="${esc(url)}" dir="ltr"><div class="row" style="gap:8px;margin-top:8px"><button type="button" class="btn pri" id="lk7c">${esc(tr('نسخ الرابط'))}</button><a class="btn" target="_blank" rel="noopener" href="https://wa.me/?text=${encodeURIComponent(title + '\n' + url)}">${esc(tr('واتساب'))}</a><a class="btn" href="mailto:?subject=${encodeURIComponent(title)}&body=${encodeURIComponent(url)}">${esc(tr('من بريد المنشأة'))}</a></div>`, { wide: true });
  $('#lk7c', d).onclick = () => { navigator.clipboard && navigator.clipboard.writeText(url); toast(tr('نُسخ الرابط')); }; d.addEventListener('close', () => route(), { once: true });
}
const discToken = () => (location.hash.match(/^#\/dr\/([0-9a-f]{64})/) || [])[1] || null;
async function discPublicView(token) {
  $('#app').innerHTML = `<div class="portal"><div class="muted">${esc(tr('جاري التحميل…'))}</div></div>`; let o; const box = $('.portal');
  try { o = await db.rpc('gov_disc_public', { p_token: token }); } catch (e) { box.innerHTML = `<div class="card"><h2>${esc(tr('الرابط غير صالح'))}</h2><p class="muted">${esc(e.message)}</p></div>`; return; }
  box.innerHTML = `<div class="phead"><div><h1>${esc(o.company)}</h1><div class="small muted">${esc(tr('سجل إفصاحات المجلس والإدارة التنفيذية'))} <span class="num">${o.year}</span></div></div></div><div class="card">${discTable(o.rows)}</div><p class="small muted" style="text-align:center">${esc(tr('ينتهي الرابط'))} <span class="num">${dt16(o.expires)}</span> · ${esc(tr('نظام وعد'))}</p>`;
}

/* ---------- the shareholders' register (#/gov?t=shares and #/legal?t=shares) ---------- */
const SHK = { issue: 'إصدار', transfer: 'نقل ملكية', cancel: 'إلغاء أسهم' }, SHH = { person: 'فرد', company: 'شركة', fund: 'صندوق', government: 'جهة حكومية' };
async function sharesTab(box, q) {
  const at = (q && q.get && q.get('at')) || today(), base = location.hash.split('?')[0], w = base === '#/legal' ? legalW() : govW();
  const [r, hs, mv, ents] = await Promise.all([db.rpc('share_register', { p_company: S.cid, p_at: at }), db.get('share_holders', { company_id: 'eq.' + S.cid, order: 'name' }), db.get('share_moves', { company_id: 'eq.' + S.cid, order: 'moved_on.desc,created_at.desc' }), db.get('legal_entities', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => [])]);
  const hn = i => (hs.find(h => h.id === i) || {}).name || '—';
  box.innerHTML = grcCard('shr', 'سجل المساهمين', `<div class="row" style="gap:6px;flex-wrap:wrap"><input type="date" id="shat" value="${esc(at)}" style="width:auto" aria-label="${esc(tr('السجل في تاريخ'))}">${w ? grcBtn('shn', '+ مساهم', 1) : ''}${grcBtn('shx', 'تصدير وطباعة')}</div>`, `<div id="shrt">${tbl([{ t: 'الرقم', h: x => `<span class="num">${esc(x.no || '')}</span>` }, { t: 'المساهم', h: x => esc(uN(x.name)) + `<div class="small muted">${lab(SHH, x.kind)}</div>` }, { t: 'الأسهم', r: 1, h: x => String(x.shares) }, { t: 'النسبة', r: 1, h: x => +x.pct + '%' }], r.rows, { onRow: w, empty: 'لا يوجد مساهمون' })}<p class="small">${esc(tr('مجموع الأسهم'))}: <b class="num">${r.capital_shares}</b> · <span class="num">${esc(r.at)}</span></p></div>
      <p class="small muted">${esc(tr('سجل داخلي للشركات غير المدرجة. أسهم الشركات المدرجة لدى مركز إيداع الأوراق المالية، ووعد لا يربط به.'))}</p>${w && !mv.length && ents.length ? `<div class="row" style="gap:6px"><select id="she" style="width:auto">${ents.map(e => opt(e.id, uN(e.name))).join('')}</select>${grcBtn('shs', 'بدء السجل من شركاء الكيان')}</div>` : ''}`)
    + grcCard('shm', 'حركات الأسهم', w && hs.length ? grcBtn('shmn', '+ حركة', 1) : '', tbl([{ t: 'الرقم', h: x => `<span class="num">${esc(x.no || '')}</span>` }, { t: 'الحركة', h: x => lab(SHK, x.kind) + (x.note ? `<div class="small muted">${esc(uN(x.note))}</div>` : '') }, { t: 'من', h: x => x.from_holder ? esc(hn(x.from_holder)) : '—' }, { t: 'إلى', h: x => x.to_holder ? esc(hn(x.to_holder)) : '—' }, { t: 'الأسهم', r: 1, h: x => String(x.shares) }, { t: 'التاريخ', h: x => fdate(x.moved_on) }, { t: 'السند', h: x => esc(x.doc_ref || '') }], mv, { empty: 'لا توجد حركات' }) + `<p class="small muted">${esc(tr('الحركة لا تُعدّل ولا تُحذف: الخطأ يُصحح بحركة عكسية.'))}</p>`);
  $('#shat', box).onchange = e => { location.hash = base + '?t=shares&at=' + e.target.value; }; $('#shx', box).onclick = () => exportMenu($('#shrt', box).cloneNode(true), tr('سجل المساهمين') + ' ' + at);
  const hf = h => grcForm('share_holders', 'مساهم', [['name', 'الاسم', 'text', { req: 1 }], ['kind', 'النوع', 'sel', { m: SHH, def: 'person' }], ['id_no', 'رقم الهوية أو السجل', 'text', { max: 40 }], ['nationality', 'الجنسية', 'text', { max: 80 }], ['phone', 'الجوال', 'text', { max: 40 }], ['email', 'البريد', 'text'], ['address', 'العنوان', 'text', { max: 300 }], ['notes', 'ملاحظات', 'area', { max: 1000 }]], h);
  if ($('#shn', box)) $('#shn', box).onclick = () => hf(null); if (w) bindRows($('#shr', box), r.rows, x => hf(hs.find(h => h.id === x.id)));
  if ($('#shs', box)) $('#shs', box).onclick = () => busy($('#shs', box), async () => { try { toast(tr('أُضيف') + ' ' + await db.rpc('share_seed', { p_entity: $('#she', box).value, p_on: at })); route(); } catch (e) { toast(e.message); } });
  if ($('#shmn', box)) $('#shmn', box).onclick = () => { const s = (n, t) => field(t, `<select name="${n}"><option value="">—</option>${hs.map(h => opt(h.id, uN(h.name))).join('')}</select>`);
    dlg(tr('حركة أسهم'), `<div class="fg">${field('الحركة', `<select name="k">${Object.entries(SHK).map(([k, t]) => opt(k, tr(t), 'transfer')).join('')}</select>`)}${s('f', 'من')}${s('t', 'إلى')}${field('عدد الأسهم', inp('n', '', 'type="number" min="1" step="1" required'))}${field('التاريخ', inp('d', today(), 'type="date" required'))}${field('سعر السهم', inp('p', '', 'type="number" min="0" step="0.01"'))}${field('السند', inp('r', '', 'maxlength="200"'))}${field('ملاحظة', inp('o', '', 'maxlength="1000"'), 'wide')}</div>`,
      async f => { await db.ins('share_moves', { company_id: S.cid, kind: f.k, from_holder: f.k === 'issue' ? null : blank(f.f), to_holder: f.k === 'cancel' ? null : blank(f.t), shares: +f.n, moved_on: f.d, price: blank(f.p), doc_ref: blank(f.r), note: blank(f.o) }); }); };
}

/* ---------- the signed-in member: invitations ---------- */
async function boardInvites(el) {
  const [iv, ms] = await Promise.all([db.get('gov_invites', { kind: 'eq.meeting', order: 'sent_at.desc', limit: 50 }).catch(() => []), db.get('gov_meetings', { status: 'eq.planned', select: 'id,at,place,body_id' }).catch(() => [])]);
  const mine = (await db.get('gov_members', { user_id: 'eq.' + S.session.user.id, select: 'id' }).catch(() => [])).map(x => x.id), rows = iv.filter(i => mine.includes(i.member_id) && ms.some(m => m.id === i.meeting_id && new Date(m.at) > new Date())); if (!rows.length) return;
  el.innerHTML = grcCard('biv', 'دعوات الاجتماعات', '', rows.map(i => { const m = ms.find(x => x.id === i.meeting_id); return `<div style="border-bottom:1px solid var(--line);padding:6px 0"><span class="num">${dt16(m.at)}</span>${m.place ? ' · ' + esc(uT(m.place)) : ''} ${i.rsvp ? bdg(GRSVP[i.rsvp], 'ok') : ''}<div class="row" style="gap:6px;margin-top:4px">${Object.entries(GRSVP).map(([k, t]) => `<button type="button" class="btn sm" data-rv="${i.id}" data-k="${k}">${esc(tr(t))}</button>`).join('')}</div></div>`; }).join(''));
  $$('[data-rv]', el).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('gov_rsvp', { p_invite: b.dataset.rv, p_rsvp: b.dataset.k }); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } }));
}
