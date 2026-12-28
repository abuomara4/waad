'use strict';
/* ===== 0389: a search box in every place (asked by the owner 2026-12-27) =====
   One mechanism for every screen, dialog and picker, so no screen writes its own:
   1. lfScan: a table, a list of cards or a list of ticks with more than LF_MIN lines gets one box above it, unless the screen has a search of
      its own there. It hides the lines that do not match (class lfx) and says how many are shown. The text typed comes back when the list is
      drawn again or the person returns to the screen; opening the screen from the menu starts clean.
   2. lfOlder: a list that loaded only its latest rows (db.get with a limit, S.caps) also asks the server (list_find, the reader's own rules) for
      older ones and offers them; where that is not possible the box says that it looks in what is loaded only.
   3. selFind: a list to choose from (<select>) with more than LF_MIN choices opens with a search box; the <select> itself stays, with its value
      and events. A customer or supplier list also asks the server (party_find).
   «/» puts the cursor in the box of the screen. Text is compared by arkey.js. data-nofind on a list or its wrapper = no box.
   Paper and files follow the box and say so (lfPrint, lfNoteOf; core.js printWith, docgen.js). Test: app/tests/search_test.py. ===== */
const LF_MIN = 8, LF_TXT = new Map(), LF_ROOT = '#page,#ppage,#dlg', LF_SKIP = '[data-nofind],[data-dash],#printarea,.pdoc,.a4,.cal,.sfp,nav,svg', LF_CARDS = '.card:not(.kpi):not(form),.x5it,.kcard,.f56row,[data-lfi]';
const lfNum = n => n.toLocaleString('en');
// «1,234.50» is found by 1234 too
const lfKey = t => { const k = arKey(t); return /\d,\d{3}/.test(k) ? k + ' ' + k.replace(/(\d),(?=\d{3})/g, '$1') : k; };
const lfScope = el => el.closest('#dlg') || el.closest('#page') || el.closest('#ppage');
// the lines of a list. A table: its body rows, a cell that spans rows keeps them together, a heading row (one cell across) goes with the rows under it
function lfItems(l) {
  if (l.tagName !== 'TABLE') return l.lfKids ? l.lfKids() : [];
  const out = []; let g = null, left = 0;
  for (const b of l.tBodies) for (const r of b.rows) {
    if (r.hidden || (r.parentElement && r.parentElement.hidden)) continue;
    if (left > 0) { g.els.push(r); left--; continue; }
    g = { els: [r], head: r.cells.length === 1 && r.cells[0].colSpan > 1 }; out.push(g);
    left = Math.max(1, ...[...r.cells].map(c => c.rowSpan || 1)) - 1; }
  return out;
}
// a tick on a line the search has hidden: on the screens that act on ticked lines (LF_ACT: approve, reject, pay, match …) it takes no part, elsewhere (a form) it is saved; the box says which
const LF_ACT = '[data-ri],[data-ocf],[data-tsr],[data-bm],[data-rst],[data-mfpi],[data-mfcc],[data-mfwo],[data-bk]:not([data-v]),[data-pb],[data-cck],[data-gf],[data-sb],[data-apsel],[data-prc],[data-rc],[data-scvi]';
const lfSeen = x => !x.closest('.lfx');
// the words of a line: a choice counts by what is chosen, not by everything it offers
const lfText = e => { let t = e.textContent; for (const x of e.querySelectorAll('select,textarea')) t = t.replace(x.textContent, () => ' '); for (const x of e.querySelectorAll('input,select,textarea')) t += ' ' + (x.tagName === 'SELECT' ? [...x.selectedOptions].map(o => o.text).join(' ') : /^(checkbox|radio|hidden|password|file)$/.test(x.type) ? '' : x.value); return t; };
const LF_CNT = new Map();
function lfApply(l, v, place, typed) {
  const ws = arWords(v), it = lfItems(l), hit = it.map(g => !ws.length || arHas(lfKey(g.els.map(lfText).join(' ')), ws)); let n = 0, all = 0;
  // a line added while a search is on («+ بند»: one new line with fields to fill) stays in sight until the text changes
  if (typed) it.forEach(g => { delete g.els[0].lfKeep; }); else if (ws.length && it.length > 1) { const nw = it.filter(g => !g.els[0].lfOld), add = nw.length === 1 ? nw[0] : nw.length === it.length && LF_CNT.get(place) === it.length - 1 ? it[it.length - 1] : null; if (add && add.els[0].querySelector('input:not([type=checkbox]),select,textarea')) add.els[0].lfKeep = 1; }
  it.forEach((g, i) => { g.els[0].lfOld = 1; if (g.els[0].lfKeep) hit[i] = true; }); if (place) LF_CNT.set(place, it.length);
  it.forEach((g, i) => { if (!g.head) return; let any = false; for (let j = i + 1; j < it.length && !it[j].head; j++) { if (hit[i] && ws.length) hit[j] = true; any = any || hit[j]; } if (any) hit[i] = true; });
  it.forEach((g, i) => { if (!g.head) { all++; if (hit[i]) n++; } g.els.forEach(e => e.classList.toggle('lfx', !hit[i])); });
  l.classList.toggle('lfon', !!ws.length);   // the company's settings: the search looks in every tab, not only the open one
  if (ws.length) l.dataset.lfq = JSON.stringify([v.trim(), n, all]); else delete l.dataset.lfq;
  return [n, all];
}
// a search the screen itself put above this list: the last box before it, with no other list between the two
function lfOwn(l, scope) {
  const s = [...scope.querySelectorAll('input[type=search]:not(.lsq):not([data-tmq]):not(.sfq)')].filter(x => x.compareDocumentPosition(l) & 4).pop(); if (!s || s.dataset.lfn != null) return null;
  return [...scope.querySelectorAll('table')].some(t => t !== l && !t.contains(l) && !l.contains(t) && (s.compareDocumentPosition(t) & 4) && (t.compareDocumentPosition(l) & 4)) ? null : s;
}
const lfPlace = (l, i) => S.cid + '|' + location.hash.split('?')[0] + '|' + (l.closest('#dlg') ? (($('#dlg .dh b') || {}).textContent || '') : '') + '|' + (l.tagName === 'TABLE' ? [...l.querySelectorAll('thead th')].map(x => x.textContent.trim()).join('·') || l.id : l.className) + '|' + i;
function lfBox(l, place) {
  // a table: above it. Cards: above their container, or above the first of them when it holds other things too
  const ks = l.tagName === 'TABLE' ? null : lfItems(l).map(g => g.els[0]), at = !ks ? l.closest('.tw') || l : l.classList.contains('kanban') || l.dataset.lf != null || [...l.children].every(x => ks.includes(x)) ? l : ks[0]; let b = at.previousElementSibling; if (b && b.classList.contains('xsh')) b = b.previousElementSibling;
  if (b && b.classList.contains('lfb') && !b.lfList.isConnected) b.remove(); else if (b && b.classList.contains('lfb')) return b;
  b = document.createElement('div'); b.className = 'lfb row'; b.lfList = l; b.lfWhere = place;
  b.innerHTML = `<input type="search" class="lsq" autocomplete="off" aria-keyshortcuts="/" title="${esc(tr('اختصار: /'))}" placeholder="${esc(tr('بحث في القائمة'))}" aria-label="${esc(tr('بحث في القائمة'))}"><span class="small muted lfn" role="status"></span>`;
  const dp = getComputedStyle(at.parentElement); if (/flex|grid/.test(dp.display) && !(dp.display === 'flex' && dp.flexDirection === 'column')) { if (at === l || ks) b.style.cssText = 'flex:1 0 100%;grid-column:1/-1'; else { at.prepend(b); b.classList.add('lfin'); } }
  if (!b.parentNode) at.before(b);
  l.lfBar = b; const q = b.firstChild;
  // the box belongs to no form: it neither submits one, nor marks it changed
  q.addEventListener('keydown', e => { if (e.key === 'Enter') e.preventDefault(); if (e.key === 'Escape' && q.value) { e.preventDefault(); e.stopPropagation(); q.value = ''; lfRun(b); } });
  q.addEventListener('change', e => e.stopPropagation());
  q.addEventListener('input', e => { e.stopPropagation(); lfHere = { place, at: Date.now() }; clearTimeout(b.lfT); if (lfSize(l) > 400) b.lfT = setTimeout(() => lfRun(b, 1), 150); else lfRun(b, 1); });
  return b;
}
let lfHere = { place: '', at: 0 };
const lfSize = l => l.tagName === 'TABLE' ? [...l.tBodies].reduce((a, t) => a + t.rows.length, 0) : lfItems(l).length;
function lfRun(b, typed) {
  const q = b.querySelector('.lsq'), v = q.value, [n, all] = lfApply(b.lfList, v, b.lfWhere, typed), out = b.querySelector('.lfn'); if (v.trim()) LF_TXT.set(b.lfWhere, v); else LF_TXT.delete(b.lfWhere);
  const foot = b.lfList.tagName === 'TABLE' && b.lfList.tFoot; out.textContent = v.trim() ? `${tr('المعروض')} ${lfNum(n)} ${tr('من')} ${lfNum(all)}${foot && n < all ? ' · ' + tr('المجموع لكل الصفوف') : ''}` : '';
  const tk = [...b.lfList.querySelectorAll('.lfx input[type=checkbox]:checked')], act = tk.filter(x => x.matches(LF_ACT)).length, was = b.lfHid || 0; b.lfHid = act;
  if (v.trim() && (act || tk.length)) out.textContent += ' · ' + (act ? tr('محدد مخفي لا يدخل في الإجراء') + ': ' + lfNum(act) : tr('محدد ومخفي') + ': ' + lfNum(tk.length));
  if (act !== was) { const x = b.lfList.querySelector('input[type=checkbox]:is(' + LF_ACT + ')'); if (x) x.dispatchEvent(new Event('change', { bubbles: true })); }   // the count and the total beside the button
  lfOlder(out, v, all);
}
function lfScan(root) {
  const lists = new Set(), near = root.closest && root.closest('table'); if (near) lists.add(near);
  root.querySelectorAll('table').forEach(t => lists.add(t));
  // cards, and lines with a tick: their parent is the list (a board of columns is one list)
  const kids = new Map(), put = (e, p) => { if (!p || p.closest('table')) return; const k = p.closest('.kanban') || p; if (!kids.has(k)) kids.set(k, []); kids.get(k).push(e); };
  const wide = root.parentElement && root.matches && root.matches(LF_CARDS + ',label') ? root.parentElement.closest('.kanban') || root.parentElement : root;
  wide.querySelectorAll(LF_CARDS).forEach(e => { if (e.closest('.cmpl') || !e.querySelector('.kpi,.v')) put(e, e.parentElement); });
  wide.querySelectorAll('label > input[type=checkbox]').forEach(e => { const p = e.parentElement; put(p, p.parentElement); });
  // a container marked data-lf: whatever stands in it is a list
  [...(root.matches && root.matches('[data-lf]') ? [root] : []), ...root.querySelectorAll('[data-lf]')].forEach(k => { k.lfKids = () => [...k.children].filter(x => !x.hidden && !x.classList.contains('lfb')).map(x => ({ els: [x] })); if (k.children.length > LF_MIN) lists.add(k); });
  kids.forEach((a, k) => { if (a.length <= LF_MIN || k.dataset.lf != null) return; const c0 = a[0].tagName; if (a.some(x => x.tagName !== c0)) return;
    k.lfKids = () => (k.classList.contains('kanban') ? [...k.querySelectorAll('.kcard')] : [...k.children].filter(x => x.matches(LF_CARDS) || (x.tagName === 'LABEL' && x.querySelector(':scope > input[type=checkbox]')))).filter(x => !x.hidden).map(x => ({ els: [x] })); lists.add(k); });
  lists.forEach(l => {
    const tw = l.closest('.tw'); if (tw && tw.dataset.tm) return;
    const scope = lfScope(l); if (!scope || l.closest(LF_SKIP)) return;
    if (l.tagName === 'TABLE' && l.parentElement.closest('table')) return;
    const have = l.lfBar && l.lfBar.isConnected ? l.lfBar : null, n = lfItems(l).filter(g => !g.head).length;
    if (have) { const q = have.querySelector('.lsq'); if (q.value) lfRun(have); else if (n <= LF_MIN && document.activeElement !== q) have.remove(); return; }
    if (n <= LF_MIN || lfOwn(l, scope)) return;
    const same = lfPlace(l, 0), i = [...scope.querySelectorAll('.lfb')].filter(x => x.lfWhere && x.lfWhere.slice(0, x.lfWhere.lastIndexOf('|')) === same.slice(0, same.lastIndexOf('|')) && x.lfList.isConnected).length;
    lfBack(lfBox(l, lfPlace(l, i)), '.lsq');
  });
  root.querySelectorAll('[data-tmq]').forEach(q => { if (q.dataset.lfw) return; const w = q.closest('.tmbar'), l = w && w.nextElementSibling; if (!l) return; const p = lfPlace(l.querySelector('table') || l, 0); q.dataset.lfw = p; w.lfWhere = p; lfBack(w, '[data-tmq]'); });
}
const lfUsed = new Set(); window.addEventListener('hashchange', () => lfUsed.clear());
// the text typed before the list was drawn again, with the cursor if it was there
function lfBack(b, sel) {
  const q = b.querySelector(sel); if (!q) return; if (!lfUsed.has(location.hash) && !b.closest('#dlg')) { const f = new URLSearchParams(location.hash.split('?')[1] || '').get('find'); if (f) { lfUsed.add(location.hash); LF_TXT.set(b.lfWhere, f); } }   // #/payments?find=…: the search of the whole system
  const v = LF_TXT.get(b.lfWhere);
  if (v) { q.value = v; if (sel === '.lsq') lfRun(b); else q.dispatchEvent(new Event('input', { bubbles: true })); }
  if (lfHere.place === b.lfWhere && Date.now() - lfHere.at < 4000 && (!document.activeElement || document.activeElement === document.body)) { q.focus(); try { q.setSelectionRange(q.value.length, q.value.length); } catch (e) { } }
}
// the long tables of core.js (tbl, more than 300 rows) keep their own box: its text is remembered and older rows are asked for in the same way
document.addEventListener('input', e => { const q = e.target; if (!q.dataset || !q.dataset.tmq || !q.dataset.lfw) return; const v = q.value; if (v.trim()) LF_TXT.set(q.dataset.lfw, v); else LF_TXT.delete(q.dataset.lfw);
  lfHere = { place: q.dataset.lfw, at: Date.now() }; let o = q.parentElement.querySelector('.lfn'); if (!o) { o = document.createElement('span'); o.className = 'small muted lfn'; o.setAttribute('role', 'status'); q.after(o); } const t = TBLS.get(q.dataset.tmq); lfOlder(o, v, t ? t.rows.length : 0); });
// lists drawn at any time (a tab, a filter, a dialog): seen before the browser paints, so nothing jumps
new MutationObserver(ms => {
  const roots = new Set(); for (const m of ms) { const t = m.target; if (t.nodeType !== 1 || !m.addedNodes.length || (t.closest && t.closest('.lfb,.sfp,svg,#printarea'))) continue;
    for (const n of m.addedNodes) if (n.nodeType === 1 && n.isConnected && !n.classList.contains('lfb') && !n.classList.contains('lfn')) { const p = n.closest(LF_ROOT); if (p) { const tb = n.closest('table'); roots.add(tb && !n.querySelector('table') ? tb : n); } else if (n.matches && n.matches(LF_ROOT)) roots.add(n); else if (n.querySelector && n.querySelector(LF_ROOT)) n.querySelectorAll(LF_ROOT).forEach(x => roots.add(x)); } }
  roots.forEach(r => { let up = r.parentElement; while (up && !roots.has(up)) up = up.parentElement; if (!up) try { lfScan(r); } catch (e) { console.warn('listfind', e); } });
}).observe(document.documentElement, { childList: true, subtree: true });
// opened from the menu or by a tab: a clean list (coming back by the browser's or the screen's back keeps the text)
document.addEventListener('click', e => { const a = e.target.closest && e.target.closest('#nav a[href^="#/"]'); if (!a) return; const h = '|' + a.getAttribute('href').split('?')[0] + '|'; for (const k of [...LF_TXT.keys()]) if (k.includes(h)) LF_TXT.delete(k); }, true);
// «select all» never ticks a line the search has hidden: what the person does not see stays as it was
for (const ev of ['click', 'change']) document.addEventListener(ev, e => { const s = e.isTrusted && e.target.closest && !e.target.closest('.lfx') && lfScope(e.target); if (!s) return;
  const was = [...s.querySelectorAll('.lfx input[type=checkbox]')].map(x => [x, x.checked]); if (!was.length) return;
  setTimeout(() => { const ch = was.filter(([x, c]) => x.isConnected && x.checked !== c && x.closest('.lfx')); ch.forEach(([x, c]) => { x.checked = c; }); if (ch.length) ch[0][0].dispatchEvent(new Event('change', { bubbles: true })); }, 0); }, true);
// a field that stops a form from being saved is shown, even in a hidden line
document.addEventListener('invalid', e => { const x = e.target.closest && e.target.closest('.lfx'), s = x && lfScope(x); if (s) s.querySelectorAll('.lfb').forEach(b => { if (b.lfList.contains(x)) { b.querySelector('.lsq').value = ''; lfRun(b); } }); }, true);
// «/» (the key itself, on an Arabic keyboard too): to the search of the dialog or the screen, or the search of the whole system
document.addEventListener('keydown', e => { if ((e.key !== '/' && e.code !== 'Slash') || e.ctrlKey || e.metaKey || e.altKey || e.shiftKey || e.defaultPrevented) return;
  const t = e.target; if (t.isContentEditable || (/^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName) && !/^(checkbox|radio|button|submit)$/.test(t.type))) return;
  const d = document.getElementById('dlg'), r = d && d.open ? d : $('#page') || $('#ppage'); if (!r) return;
  const q = [...r.querySelectorAll('input[type=search]')].find(x => x.offsetParent !== null && !x.disabled); if (q) { e.preventDefault(); q.focus(); q.select(); } else if (!(d && d.open) && typeof searchOpen === 'function' && S.session && S.cid) { e.preventDefault(); searchOpen(); } });

/* ----- older rows than the ones loaded ----- */
// core.js db.get / db.rpc note here every read that came back full: { t: table, q: its question, n: rows, have: their ids } (t null: a function)
function lfOlder(out, v, n) {
  const caps = (S.caps || []).filter(c => c.n >= n && n > LF_MIN), my = out.lfSeq = (out.lfSeq || 0) + 1; out.querySelectorAll('button').forEach(b => b.remove()); clearTimeout(out.lfT);
  if (!v.trim() || !caps.length) return;
  const say = t => { out.append((out.textContent ? ' · ' : '') + t); }, max = Math.max(...caps.map(c => c.n)), part = () => say(tr('البحث في آخر') + ' ' + lfNum(max) + ' ' + tr('سجل محمّل فقط'));
  const ask = caps.filter(c => c.t); if (DEMO || !ask.length || arWords(v).join('').length < 2) return part();
  out.lfT = setTimeout(async () => {
    let gone = ask.length < caps.length; const found = await Promise.all(ask.map(async c => { try { const ids = await db.rpc('list_find', { p_company: S.cid, p_table: c.t, p_q: v.trim() }); if (!Array.isArray(ids)) { gone = true; return null; }
      const more = ids.filter(i => !c.have.has(i)); return { c, rows: more.length ? await db.get(c.t, Object.assign({}, c.q, { id: 'in.(' + more.join(',') + ')', limit: undefined, offset: undefined })) : [] }; } catch (e) { gone = true; return null; } }));
    if (out.lfSeq !== my || !out.isConnected) return; const k = found.reduce((a, x) => a + (x ? x.rows.length : 0), 0);
    if (k) { const b = document.createElement('button'); b.type = 'button'; b.className = 'btn sm'; b.dataset.lfmore = '1'; b.style.marginInlineStart = '6px'; b.textContent = tr('عرض الأقدم المطابق') + ' (' + lfNum(k) + ')';
      b.onclick = () => { S.older = { h: location.hash, rows: found.filter(x => x && x.rows.length).map(x => ({ key: x.c.key, rows: x.rows })) }; route(); }; out.append(b); }
    else if (gone) part(); else say(tr('ولا شيء في الأقدم')); }, 450);
}

/* ----- paper and files ----- */
// what the box left out of a table, in words (null: every row is there)
const lfNoteOf = l => { let a = null; try { a = l && l.dataset && l.dataset.lfq ? JSON.parse(l.dataset.lfq) : null; } catch (e) { } return a && a[1] < a[2] ? `${tr('الصفوف المطابقة للبحث فقط')} «${a[0]}»: ${lfNum(a[1])} ${tr('من')} ${lfNum(a[2])}${l.tFoot ? ' · ' + tr('المجموع لكل الصفوف') : ''}` : null; };
function lfPrint(cp) {   // a copy made for paper or a file: only the lines shown, with a line that says so
  cp.querySelectorAll('[data-lfq]').forEach(l => { const t = lfNoteOf(l); if (t) { const p = document.createElement('p'); p.className = 'small lfp'; p.textContent = t; (l.closest('.tw') || l).before(p); } l.removeAttribute('data-lfq'); });
  cp.querySelectorAll('.lfx,.lfb').forEach(x => x.remove());
}

/* ----- a list to choose from, with a search ----- */
const lfFew = s => [...s.options].every(o => /^[\s\d.,:%٪٠-٩\/-]*$/.test(o.text) || !o.value);   // months, hours, percentages: the device's own list is quicker
const selLong = s => s.tagName === 'SELECT' && !s.multiple && !(s.size > 1) && !s.disabled && s.dataset.nofind == null && (s.options.length > LF_MIN || s.dataset.cap != null) && !lfFew(s);
let SEL_OPEN = null;
function selOpen(sel, first = '') {
  if (SEL_OPEN) SEL_OPEN.close(); if (typeof keepSaved === 'function') keepSaved(sel.parentNode);
  const kind = sel.dataset.sfk, p = document.createElement('div'), id = 'sfl' + (++selOpen.n), phone = innerWidth <= 600; p.className = 'sfp' + (phone ? ' sfs' : '');
  p.innerHTML = `<div class="row sfh"><input type="search" class="sfq" autocomplete="off" role="combobox" aria-expanded="true" aria-controls="${id}" placeholder="${esc(tr(kind != null ? 'ابحث بالاسم أو الجوال أو الرقم الضريبي' : 'بحث في القائمة'))}" aria-label="${esc(tr('بحث في القائمة'))}">${phone ? `<button type="button" class="x" aria-label="${esc(tr('إغلاق'))}">×</button>` : ''}</div><div class="sfl" id="${id}" role="listbox"></div>`;
  (sel.closest('dialog') || document.body).appendChild(p); const q = $('.sfq', p), box = $('.sfl', p); let at = -1, hits = [], tm = 0, seq = 0, cap = 150;
  const rows = () => [...sel.options].filter(o => !o.hidden).map(o => ({ o, t: o.text, g: o.parentElement.tagName === 'OPTGROUP' ? o.parentElement.label : '' }));
  const draw = () => { const ws = arWords(q.value), all = rows(); hits = ws.length ? all.filter(r => arHas(lfKey(r.t + ' ' + r.g), ws)) : all; if (at < 0 || at >= hits.length) at = ws.length ? hits.findIndex(r => r.o.value) : hits.findIndex(r => r.o.selected);
    let g = ''; const from = Math.max(0, Math.min(at - 40, hits.length - cap)), show = ws.length ? hits.slice(0, cap) : hits.slice(from, from + cap), off = ws.length ? 0 : from;
    box.innerHTML = (off ? `<div class="sfm">${esc(tr('اكتب للوصول إلى الباقي'))}</div>` : '') + show.map((r, i) => (r.g !== g ? `<div class="sfg">${esc((g = r.g))}</div>` : '') + `<div class="sfi${i + off === at ? ' on' : ''}" role="option" id="${id}_${i + off}" data-i="${i + off}" aria-selected="${r.o.selected}"${r.o.disabled ? ' aria-disabled="true"' : ''} data-nt>${esc(r.t) || '&nbsp;'}</div>`).join('')
      + (hits.length ? hits.length > off + show.length ? `<div class="sfm">${esc(tr('اكتب للوصول إلى الباقي'))} (${lfNum(hits.length - off - show.length)})</div>` : '' : `<div class="sfm">${esc(tr('لا نتائج لبحثك'))}</div>`) + part();
    mark(); };
  // the screen loaded only its latest rows into this list: said, never silent
  const part = () => { const vs = [...sel.options].map(o => o.value).filter(Boolean), c = (S.caps || []).find(c => c.have && c.have.size && vs.length >= Math.min(c.n, 20) && vs.filter(v => c.have.has(v)).length > vs.length * .8); return c && kind == null ? `<div class="sfm">${esc(tr('البحث في آخر') + ' ' + lfNum(c.n) + ' ' + tr('سجل محمّل فقط'))}</div>` : ''; };
  const mark = () => { $$('.sfi', box).forEach(x => x.classList.toggle('on', +x.dataset.i === at)); const on = $('.sfi.on', box); if (on) { q.setAttribute('aria-activedescendant', on.id); on.scrollIntoView({ block: 'nearest' }); } else q.removeAttribute('aria-activedescendant'); };
  const place = () => { if (phone) return; const r = sel.getBoundingClientRect(), w = Math.min(Math.max(r.width, 260), innerWidth - 16), below = innerHeight - r.bottom, up = below < 260 && r.top > below; p.style.width = w + 'px'; box.style.maxHeight = Math.max(120, Math.min(320, (up ? r.top : below) - 70)) + 'px';
    let x = document.documentElement.dir === 'rtl' ? r.right - w : r.left, y = up ? r.top - p.offsetHeight - 4 : r.bottom + 4; x = Math.max(8, Math.min(x, innerWidth - w - 8)); p.style.left = x + 'px'; p.style.top = y + 'px'; const g = p.getBoundingClientRect(); if (Math.abs(g.left - x) > 1 || Math.abs(g.top - y) > 1) { p.style.left = 2 * x - g.left + 'px'; p.style.top = 2 * y - g.top + 'px'; } };
  const off = e => { if (!p.contains(e.target) && e.target !== sel) close(); }, slide = e => { if (!p.contains(e.target)) { const r = sel.getBoundingClientRect(); if (!sel.isConnected || r.bottom < 0 || r.top > innerHeight) close(); else place(); } };
  const close = back => { clearTimeout(tm); seq++; p.remove(); SEL_OPEN = null; document.removeEventListener('pointerdown', off, true); window.removeEventListener('scroll', slide, true); window.removeEventListener('hashchange', close); if (back === true && sel.isConnected) sel.focus({ preventScroll: true }); };
  const pick = i => { const r = hits[i]; if (!r || r.o.disabled) return; if (!sel.contains(r.o)) { const o = [...sel.options].find(o => o.value === r.o.value); if (!o) return draw(); r.o = o; } const ch = !r.o.selected; r.o.selected = true; close(true); if (ch) { sel.dispatchEvent(new Event('input', { bubbles: true })); sel.dispatchEvent(new Event('change', { bubbles: true })); } };
  q.addEventListener('input', e => { e.stopPropagation(); at = -1; draw(); clearTimeout(tm); const my = ++seq, v = q.value.trim(); if (kind == null || v.length < 2 || !S.cid || DEMO) return;
    tm = setTimeout(async () => { const rs = await db.rpc('party_find', { p_company: S.cid, p_kind: kind || null, p_q: v, p_limit: 30 }).catch(() => []); if (my !== seq || !Array.isArray(rs)) return;   // the server holds every customer, even those a long list did not load
      const have = new Set([...sel.options].map(o => o.value)); let k = 0; rs.forEach(r => { if (have.has(r.id) || r.active === false) return; sel.add(new Option(r.name, r.id)); k++; if (typeof sel.sfAdd === 'function') sel.sfAdd(r); }); if (k) draw(); }, 300); });
  q.addEventListener('change', e => e.stopPropagation());
  p.addEventListener('keydown', e => { e.stopPropagation(); const step = { ArrowDown: 1, ArrowUp: -1, PageDown: 8, PageUp: -8 }[e.key];
    if (step) { e.preventDefault(); if (hits.length) { at = Math.max(0, Math.min(hits.length - 1, at + step)); if (!box.querySelector(`[data-i="${at}"]`)) { cap += 150; draw(); } mark(); } }
    else if (e.key === 'Enter') { e.preventDefault(); if (at >= 0) pick(at); } else if (e.key === 'Escape') { e.preventDefault(); close(true); } else if (e.key === 'Tab') close(true); });
  box.addEventListener('click', e => { const x = e.target.closest('.sfi'); if (x) pick(+x.dataset.i); }); if (phone) $('.x', p).onclick = () => close(true);
  document.addEventListener('pointerdown', off, true); window.addEventListener('scroll', slide, true); window.addEventListener('hashchange', close); SEL_OPEN = { close, sel };
  q.value = first; draw(); place(); if (!matchMedia('(pointer:coarse)').matches) q.focus({ preventScroll: true });   // on a phone the list comes first, the keyboard when the box is tapped
}
selOpen.n = 0;
// opened by the mouse, by a tap (not by a finger that scrolls) or by the keys that open or search a list
document.addEventListener('mousedown', e => { const s = e.target; if (e.button || !s || !s.tagName || !selLong(s.tagName === 'OPTION' ? s.parentElement : s)) return; e.preventDefault(); if (SEL_OPEN && SEL_OPEN.sel === s) SEL_OPEN.close(true); else selOpen(s); }, true);
let selTap = null; document.addEventListener('touchstart', e => { const t = e.touches[0]; selTap = e.touches.length === 1 && selLong(e.target) ? [e.target, t.clientX, t.clientY] : null; }, { passive: true, capture: true });
document.addEventListener('touchend', e => { const t = e.changedTouches[0], a = selTap; selTap = null; if (!a || e.target !== a[0] || Math.abs(t.clientX - a[1]) + Math.abs(t.clientY - a[2]) > 12) return; e.preventDefault(); selOpen(a[0]); }, { passive: false, capture: true });
document.addEventListener('keydown', e => { const s = e.target; if (!s.tagName || e.ctrlKey || e.metaKey || !selLong(s)) return; const ch = e.key.length === 1 && e.key !== ' ' ? e.key : ''; if (!ch && !(e.key === ' ' || e.key === 'Enter' || ((e.key === 'ArrowDown' || e.key === 'ArrowUp')))) return; e.preventDefault(); e.stopPropagation(); selOpen(s, ch === '/' ? '' : ch); }, true);
// a customer or supplier list says so (kind = 'customer' | 'supplier', null: both), and the server is asked while typing. A list of many choices
// (multiple) stays open on the page: the box stands above it
function selFind(sel, kind) {
  if (!sel || !sel.tagName) return; if (kind !== false) sel.dataset.sfk = kind || '';
  if (!sel.multiple || sel.dataset.sf || sel.options.length <= LF_MIN) return; sel.dataset.sf = '1';
  const box = document.createElement('input'); box.type = 'search'; box.className = 'sfq'; box.autocomplete = 'off'; box.style.marginBottom = '4px'; box.placeholder = tr('بحث في القائمة'); box.setAttribute('aria-label', tr('بحث في القائمة')); sel.before(box);
  // the options stay in the list, so a chosen one is saved while another is searched for
  box.addEventListener('input', e => { e.stopPropagation(); const ws = arWords(box.value); [...sel.options].forEach(o => { o.hidden = !(o.selected || arHas(lfKey(o.text), ws)); }); }); box.addEventListener('keydown', e => { if (e.key === 'Enter') e.preventDefault(); });
}
function longSelects(root) { $$('select[multiple]', root).forEach(s => { if (s.dataset.nofind == null) selFind(s, false); }); }
