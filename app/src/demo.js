/* ===== the public demo without sign-up (site/demo/, built as app/waad-demo.html) =====
   The whole system runs in the visitor's browser on RECORDED answers of a fictitious company («مؤسسة الريادة للتجارة»), taken by
   `DEMO_OUT=site/demo/demo-data.json python3 site/screens.py` on a fresh dev server. Nothing reaches a database: CFG.url points nowhere,
   every save answers «نسخة تجريبية», and a read that was not recorded is answered from the recorded rows of the same table with
   PostgREST's simple filters (eq, neq, in, is, gt/gte/lt/lte, order, limit). In the real system DEMO is null and none of this runs. */
const DEMO_MSG = 'هذه نسخة تجريبية للعرض ببيانات وهمية: لا تُحفظ التغييرات. سجّل منشأتك لتجربة كاملة مجانية.';
const DM = { exact: new Map(), rows: new Map(), rpc: new Map(), user: null, cid: null, made: null };
const demoKey = (m, path, body) => { const [p, q = ''] = path.split('?'); return m + ' ' + p + '?' + q.split('&').filter(Boolean).sort().join('&') + ' ' + (body || ''); };
const demoArgs = b => { try { return JSON.parse(b || '{}') || {}; } catch (e) { return {}; } };
// a function's recorded answers: the one whose arguments agree most with the call, a date counted from the day of the recording
// (today's visits stay today's visits on any later day); equal ones: the last asked
function demoRpc(name, body) {
  const day = v => Math.round(Date.parse(v + 'T12:00:00Z') / 864e5), gap = DM.made ? day(today()) - day(DM.made) : 0, isD = v => typeof v === 'string' && /^\d{4}-\d\d-\d\d$/.test(v);
  let best = null, top = -1; for (const [a, txt] of DM.rpc.get(name)) {
    const n = Object.keys(body || {}).filter(k => JSON.stringify(a[k]) === JSON.stringify(body[k]) || (isD(a[k]) && isD(body[k]) && day(body[k]) - day(a[k]) === gap)).length;
    if (n >= top) { top = n; best = txt; } }
  return best;
}
async function demoStart() {
  // the website opens the demo in the visitor's language (demo/?lang=en); their own later choice inside the demo stays theirs
  const ql = new URLSearchParams(location.search).get('lang');
  if (ql && (ql === 'ar' || ql === 'en' || XLS[ql]) && ql !== (XL || LANG)) { XL = XLS[ql] ? ql : ''; LANG = ql === 'ar' ? 'ar' : 'en'; LS.set('waad.lang', LANG); LS.set('waad.xl', XL || null); }
  const bar = document.createElement('div'); bar.className = 'demobar'; bar.setAttribute('role', 'note');
  bar.innerHTML = `<span class="dbl">${esc(tr('نسخة تجريبية ببيانات وهمية: تصفح كل الأقسام، والتغييرات لا تُحفظ.'))}</span><span class="dbs">${esc(tr('نسخة تجريبية: التغييرات لا تُحفظ'))}</span> <a class="btn sm pri" href="../app/?start=signup">${esc(tr('اطلب تجربة'))}</a>`;
  document.body.prepend(bar);
  $('#app').innerHTML = `<div class="muted" style="padding:40px;text-align:center">${esc(tr('جار تجهيز النسخة التجريبية…'))}</div>`;
  let d;
  try { d = await (await fetch(DEMO)).json(); }
  catch (e) { $('#app').innerHTML = `<div class="err" style="margin:40px">${esc(tr('تعذّر تحميل النسخة التجريبية، أعد المحاولة'))}</div>`; return; }
  DM.user = d.user; DM.cid = d.cid; DM.made = d.made;
  for (const [m, path, body, txt] of d.rec) {
    DM.exact.set(demoKey(m, path, body), txt);
    const t = (path.match(/^\/rest\/v1\/(rpc\/)?([\w]+)/) || []);
    if (t[1]) { const l = DM.rpc.get(t[2]) || []; l.push([demoArgs(body), txt]); DM.rpc.set(t[2], l); continue; }
    if (m !== 'GET' || !t[2]) continue;
    let rows; try { rows = JSON.parse(txt); } catch (e) { continue; }
    if (!Array.isArray(rows)) continue;
    const have = DM.rows.get(t[2]) || new Map();
    rows.forEach(r => { if (r) { learnName(r.name, r.name_en); learnName(r.full_name, r.full_name_en); } const k = r && r.id != null ? String(r.id) : JSON.stringify(r); have.set(k, Object.assign(have.get(k) || {}, r)); });
    DM.rows.set(t[2], have);
  }
  S.session = { access_token: 'demo', refresh_token: 'demo', expires_at: Date.now() + 365 * 864e5, user: d.user }; S.cid = d.cid;
  applyLang(); boot();
}
// PostgREST's simple filters over the recorded rows of a table (enough for a record opened from a list, its lines, its links)
function demoFilter(rows, q) {
  const val = v => v === 'null' ? null : v === 'true' ? true : v === 'false' ? false : v;
  const test = (r, col, expr) => { const [op, ...rest] = expr.split('.'); const v = rest.join('.'), x = r[col];
    if (col === 'company_id' && !('company_id' in r)) return true;   // one company is recorded: a row read without its company is still its own
    if (op === 'not') return !test(r, col, v);
    if (op === 'eq') return String(x) === String(val(v)); if (op === 'neq') return String(x) !== String(val(v));
    if (op === 'is') return v === 'null' ? x == null : String(x) === v;
    if (op === 'in') return v.replace(/^\(|\)$/g, '').split(',').map(s => s.replace(/^"|"$/g, '')).includes(String(x));
    if (op === 'gte') return x != null && String(x) >= v; if (op === 'lte') return x != null && String(x) <= v;
    if (op === 'gt') return x != null && String(x) > v; if (op === 'lt') return x != null && String(x) < v;
    if (op === 'ilike' || op === 'like') { const re = new RegExp('^' + v.replace(/[.+?^${}()|[\]\\]/g, '\\$&').replace(/\*/g, '.*') + '$', 'i'); return re.test(String(x ?? '')); }
    if (op === 'cs') { try { const want = JSON.parse(v.replace(/^\{/, '[').replace(/\}$/, ']')); return Array.isArray(x) && want.every(w => x.includes(w)); } catch (e) { return true; } }
    return true; };
  // a row recorded by another screen with fewer columns than this one asks for is left out (it would print «undefined»)
  const sel = (q.split('&').find(x => x.startsWith('select=')) || '').slice(7); const want = sel ? decodeURIComponent(sel).replace(/\([^()]*(\([^()]*\)[^()]*)*\)/g, '()').split(',').filter(c => /^\w+$/.test(c)) : [];
  const known = want.filter(c => rows.some(r => c in r)); rows = rows.filter(r => known.every(c => c in r));
  if (sel === '*' && !/(^|&)id=eq\./.test(q)) { const top = rows.reduce((m, r) => Math.max(m, Object.keys(r).length), 0); rows = rows.filter(r => Object.keys(r).length >= top * .6); }   // a list of whole rows; one record by its number keeps what is known of it
  let out = rows, order = null, limit = null, offset = 0;
  for (const part of q.split('&').filter(Boolean)) {
    const i = part.indexOf('='), k = decodeURIComponent(part.slice(0, i)), v = decodeURIComponent(part.slice(i + 1));
    if (k === 'and' && /^\([^()]*\)$/.test(v)) { v.slice(1, -1).split(',').forEach(c => { const j = c.indexOf('.'); out = out.filter(r => test(r, c.slice(0, j), c.slice(j + 1))); }); continue; }   // a plain range (the content calendar's month)
    if (k === 'select' || k === 'or' || k === 'and') continue;
    if (k === 'order') { order = v; continue; } if (k === 'limit') { limit = +v; continue; } if (k === 'offset') { offset = +v; continue; }
    out = out.filter(r => test(r, k, v));
  }
  if (order) { const keys = order.split(',').map(s => s.split('.')); out = out.slice().sort((a, b) => { for (const [c, d] of keys) { const x = a[c], y = b[c]; if (x == y) continue;
    const s = x == null ? 1 : y == null ? -1 : String(x) < String(y) ? -1 : 1; return d === 'desc' ? -s : s; } return 0; }); }
  return out.slice(offset, limit == null ? undefined : offset + limit);
}
async function demoApi(path, method, body) {
  const b = body === undefined ? '' : JSON.stringify(body), k = demoKey(method, path, b);
  if (DM.exact.has(k)) { const t = DM.exact.get(k); try { return t ? JSON.parse(t) : null; } catch (e) { return t; } }
  const m = path.match(/^\/rest\/v1\/(rpc\/)?(\w+)\??(.*)$/);
  if (m && m[1]) { if (DM.rpc.has(m[2])) { try { return JSON.parse(demoRpc(m[2], body)); } catch (e) { return null; } } throw new ApiError(tr(DEMO_MSG), 403); }
  if (method !== 'GET') throw new ApiError(tr(DEMO_MSG), 403);
  if (m && DM.rows.has(m[2])) return demoFilter([...DM.rows.get(m[2]).values()], m[3]);
  return [];
}
