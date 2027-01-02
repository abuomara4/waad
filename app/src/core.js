'use strict';
/* ===== config: the publishable key is meant to live in the browser; RLS protects the data ===== */
const CFG = Object.assign({ url: '__WAAD_SUPABASE_URL__', key: '__WAAD_SUPABASE_KEY__', captcha: '__WAAD_LOGIN_CAPTCHA_KEY__' }, window.WAAD_CONFIG || {});
const DEMO = CFG.demo || null;   // the public demo (demo.js): recorded sample data, nothing saved
// in the demo nothing of the visitor's real session or company is read or written (same website, so the same localStorage):
// only the language and the look are kept, under their own names
const LS = DEMO ? (() => { const m = new Map(), keep = k => /^waad\.(lang|xl|theme)$/.test(k);
    return { get(k) { if (keep(k)) { try { return JSON.parse(localStorage.getItem('waad.demo.' + k)); } catch (e) { return null; } } return m.has(k) ? m.get(k) : null; },
             set(k, v) { if (keep(k)) { try { v == null ? localStorage.removeItem('waad.demo.' + k) : localStorage.setItem('waad.demo.' + k, JSON.stringify(v)); } catch (e) {} return; } v == null ? m.delete(k) : m.set(k, v); } }; })()
  : { get(k) { try { return JSON.parse(localStorage.getItem(k)) } catch (e) { return null } },
      set(k, v) { try { v == null ? localStorage.removeItem(k) : localStorage.setItem(k, JSON.stringify(v)) } catch (e) {} } };

/* ===== language: Arabic (default) or English. Screens are written in Arabic; in English mode a DOM
   observer swaps every Arabic text run for its entry in EN (i18n/en.tsv), longest phrase first. ===== */
let LANG = LS.get('waad.lang') === 'en' ? 'en' : 'ar';
// workers' languages (Urdu, Hindi, Filipino, Bengali) on the employee screens: LANG stays 'en' for the layout and the logic, XL picks the
// dictionary (i18n_xl.js, made for the employee's own screens); what it lacks falls back to English. Urdu reads right to left.
const XLS = { ur: 'اردو', hi: 'हिन्दी', tl: 'Filipino', bn: 'বাংলা', zh: '中文' };   // zh = Simplified Chinese (2026-12-12)
let XL = (() => { const x = LS.get('waad.xl'); return LANG === 'en' && XLS[x] ? x : ''; })();
// English names users stored (learnNames) live apart from the UI dictionary: a UI word always wins over a learned name, and a
// learned name is made text-safe (no < >, typographic quotes) because tr() output is put into HTML in places (WAD-11)
const EN_NAMES = Object.create(null);
const nameSafe = v => String(v).trim().replace(/[<>]/g, '').replace(/"/g, '\u201D').replace(/'/g, '\u2019');
const learnName = (ar, en) => { const k = String(ar || '').trim().replace(/\s+/g, ' '), v = en == null ? '' : nameSafe(en); if (k && v) EN_NAMES[k] = v; };
// a record's own English name (a customer, an item) wins over the dictionary, so the name its owner typed is the one shown; it never
// replaces a one-word interface term (a name «حفظ» cannot turn the Save buttons into something else). Learned names are cleaned
// (nameSafe): no markup can come in through them.
const xlGet = k => { const d = XL && typeof XLD !== 'undefined' && XLD[XL]; if (d && d[k] != null) return d[k];
  if (EN_NAMES[k] != null && (EN[k] == null || /\s/.test(k))) return EN_NAMES[k]; return EN[k] != null ? EN[k] : EN_NAMES[k]; };
// a whole Arabic text in the worker's language: Rasheed, help, guide, forms and legal texts (AKX, chunk akx_ur…), then the screens (XLD); '' when none
const xlS = ar => { if (!XL || !ar) return ''; const k = String(ar).trim(), w = (typeof AKX !== 'undefined' && AKX[XL] && AKX[XL][k]) || (typeof XLD !== 'undefined' && XLD[XL] && XLD[XL][k]) || '';
  return w ? String(ar).match(/^\s*/)[0] + xMark(w) + String(ar).match(/\s*$/)[0] : ''; };   // keeps the spaces around a piece joined to a number (' days' stays ' days', translated)
// a text written in the code as an Arabic / English pair: Arabic, English, or the worker's language (its own text, else translated run by run)
// the second language of a bilingual sheet (forms, prints): English, or the worker's language when one is chosen; and its direction
const xE = (ar, en) => (LANG === 'en' && XL ? xlS(ar) || en : en);
const xlDir = () => (XL === 'ur' ? 'rtl' : 'ltr');
const xT = (ar, en) => { if (LANG !== 'en') return ar; if (!XL) return en; const w = xlS(ar); if (w) return w; const t = ar ? tr(ar) : ''; return t && t !== ar ? t : en; };   // never the untranslated Arabic in a worker's language: English instead (Urdu shares the Arabic letters, so compare, not test the script)
const AR_L = '[ء-غـ-ْٰ-ۓ]';
const AR_RUN = new RegExp(AR_L + '+(?:[  ]+' + AR_L + '+)*', 'g');
const AR_PUNCT = { '،': ',', '؛': ';', '؟': '?', '«': '"', '»': '"' };
function trRun(run) {
  if (xlGet(run) != null) return xlGet(run);
  const w = run.split(/[  ]+/), out = [];
  for (let i = 0; i < w.length;) {
    let j = w.length, hit = null;
    for (; j > i; j--) { const k = w.slice(i, j).join(' '); if (xlGet(k) != null) { hit = xlGet(k); break; } }
    if (hit != null) { out.push(hit); i = j; continue; }
    const x = w[i];
    if (x.length > 2 && x[0] === 'و' && xlGet(x.slice(1)) != null) { out.push((XL && typeof XLD !== 'undefined' && XLD[XL] && XLD[XL]['و'] || 'and') + ' ' + xlGet(x.slice(1))); i++; continue; }
    return run;   // an unknown word means user data (a name, a memo): leave the whole run as typed
  }
  return out.join(' ');
}
// 0369: Urdu is written in Arabic letters, so a text already translated looked like an Arabic text and went through again («amount» → «sum» → «number»).
// A translated piece carries an invisible mark (word joiner, no width) at both ends, and what stands between two marks is never touched again;
// the marks stay on the screen only: api0 takes them out of everything that is sent
const XM = '\u2060', xMark = t => XL === 'ur' && /[؀-ۿ]/.test(t) ? XM + t.split(XM).join('') + XM : t;
const xClean = s => typeof s === 'string' && s.includes(XM) ? s.split(XM).join('') : s;
// G32: what a person typed is never rebuilt from the words the dictionary knows (a board resolution
// came out as «Approval For branch opened Dammam»). uT(v): typed text, shown as written, or under the name its owner gave the record in
// this language. uN(v): a name or a note that may also be one of Waad's own (a default account): translated only when the dictionary
// knows the whole of it. A text the database wrote round a typed value (sys_texts.js: a memo, a ticket's subject) has its own words
// translated and the value left as it is. All use the marks above, so they work in a title, an option and an attribute alike.
// app/tests/typed_text.js lists the places without them.
const TYPED_AR = /[\u0600-\u06ff\u00ab\u00bb]/, AR_AT = /^[\u0621-\u064a]/;
const rawMark = v => (TYPED_AR.test(v) ? XM + v + XM : v);
const ownName = v => { const k = v.trim().replace(/\s+/g, ' '), n = EN_NAMES[k], d = XL && typeof XLD !== 'undefined' && XLD[XL]; return n == null ? null : d && d[k] != null ? d[k] : n; };
const knownAll = v => { const runs = v.match(AR_RUN); return !runs || trNum(v) != null || (runs.every(r => xlGet(r) != null) && runs.some(r => r.length > 1)); };   // «م73» beside other words is an article; «م3» alone is a unit
// a value inside a system text, or a text the system joined with « · » (nobody types it): each part by itself, translated when it is wholly known
const byDots = v => v.split(/( · )/).map(p => p === ' · ' || !TYPED_AR.test(p) ? p : knownAll(p) ? trTo(p) : rawMark(ownName(p) || p)).join('');
let SYS_BY = null;   // the templates by their first two letters
function sysText(v) {
  if (typeof SYS_TEXTS === 'undefined') return null;
  if (!SYS_BY) { SYS_BY = new Map(); for (const p of SYS_TEXTS) { const k = p[0].slice(0, 2); if (!SYS_BY.has(k)) SYS_BY.set(k, []); SYS_BY.get(k).push(p); } }
  const lit = s => { const t = trTo(s); return /[\u0621-\u064a]/.test(t) && XL !== 'ur' ? rawMark(s) : t; };   // words the dictionary lacks stay whole
  for (const p of SYS_BY.get(v.slice(0, 2)) || []) {
    if (!v.startsWith(p[0])) continue; let at = p[0].length, out = lit(p[0]), good = true;
    if (/[\u0621-\u064a]\s$/.test(p[0]) && AR_AT.test(v.slice(at))) continue;   // the words simply go on: a sentence somebody typed
    for (let i = 1; i < p.length && good; i++) { const last = i === p.length - 1, e = p[i] === '' ? v.length : last && v.endsWith(p[i]) ? v.length - p[i].length : v.indexOf(p[i], at); if (e < at) { good = false; break; }
      const g = v.slice(at, e); out += byDots(g) + lit(p[i]); at = e + p[i].length; }
    if (good) return out + byDots(v.slice(at)); }
  return v.includes(' · ') ? byDots(v) : null; }
// the English line of a two-language sheet (invoice, order): the name its owner gave, or a text the dictionary knows whole; never one rebuilt word by word
const nameEn = s => { const t = trTo(s), v = String(s == null ? '' : s), n = EN_NAMES[v.trim().replace(/\s+/g, ' ')]; return n != null ? n : t !== s && knownAll(v) ? t : ''; };
function uT(v) { if (LANG !== 'en' || typeof v !== 'string' || !TYPED_AR.test(v) || v.includes(XM)) return v;
  const n = ownName(v); if (n != null) return XM + n + XM;
  if ((typeof SYS_WHOLE !== 'undefined' && SYS_WHOLE.has(v.trim())) || (typeof DEMO !== 'undefined' && DEMO && knownAll(v))) return v;   // the public demo: its sample titles are Waad's own, with their translations
  return sysText(v) || rawMark(v); }
function uN(v) { if (LANG !== 'en' || typeof v !== 'string' || !TYPED_AR.test(v) || v.includes(XM)) return v;
  if (typeof EN_OK !== 'undefined' && !EN_OK) return v;   // the dictionary is not here yet: the page is translated when it comes
  return knownAll(v) ? v : uT(v); }
// a sentence with numbers in it is translated whole when the dictionary has it with a place for each number ({1}, {2}): cut at the
// numbers, its pieces came out in the wrong order
const NUM_RUN = /\u2066[^\u2069]*\u2069|[\d٠-٩](?:[\d٠-٩.,:\/-]*[\d٠-٩])?/g;
function trNum(s) {
  const n = [], k = s.trim().replace(/[ \u00a0\n]+/g, ' ').replace(NUM_RUN, m => '{' + n.push(m) + '}'); if (!n.length) return null;
  const w = xlGet(k); return w == null ? null : s.match(/^\s*/)[0] + xMark(w.replace(/\{(\d+)\}/g, (m, i) => n[i - 1] == null ? m : n[i - 1])) + s.match(/\s*$/)[0];
}
const AR_SEG = new RegExp(XM + '[^' + XM + ']*(?:' + XM + '|$)|' + AR_RUN.source + '|[،؛؟«»]|[٠-٩]', 'g');
function trTo(s) {
  s = String(s == null ? '' : s); if (!/[؀-ۿ«»]/.test(s)) return s;
  s = s.replace(/(\d{1,2}:\d\d(?::\d\d)?)[ \u00a0\u202f]?([\u0635\u0645])(?![\u0600-\u06ff])/g, (m, t, x) => t + (x === '\u0645' ? ' PM' : ' AM'));   // the evening of a clock, not «Art.» of an article
  if (typeof EN_OK !== 'undefined' && !EN_OK) try { needChunk('en').catch(() => {}); } catch (e) {}   // a bilingual print in the first seconds: ask for it (safe before needChunk's state exists)
  if (/[\d٠-٩]/.test(s) && !s.includes(XM)) { const w = trNum(s); if (w != null) return w; }
  return s.replace(AR_SEG, m => m[0] === XM ? m : AR_PUNCT[m] ? (XL === 'ur' ? m : AR_PUNCT[m]) : /^[٠-٩]$/.test(m) ? String(m.charCodeAt(0) - 0x660) : (w => w === m ? m : xMark(w))(trRun(m))).replace(/Art\.(\d)/g, 'Art. $1');
}
const tr = s => LANG === 'en' ? trTo(s) : s;
// the names of days and months in the language on the screen (0369: they stayed English for the workers' languages)
const dLoc = ar => LANG !== 'en' ? ar : { ur: 'ur-PK-u-nu-latn', hi: 'hi-IN-u-nu-latn', tl: 'fil-PH', bn: 'bn-BD-u-nu-latn', zh: 'zh-CN' }[XL] || 'en-GB';
const TR_ATTRS = ['placeholder', 'title', 'aria-label'];
function trWalk(n) {
  if (n.nodeType === 3) { const p = n.parentElement; if (p && !p.closest('[data-nt],textarea,script,style')) { const t = trTo(n.nodeValue); if (t !== n.nodeValue) n.nodeValue = t; } return; }
  if (n.nodeType !== 1 || n.closest('[data-nt],script,style')) return;
  for (const a of TR_ATTRS) if (n.hasAttribute(a)) { const v = n.getAttribute(a), t = trTo(v); if (t !== v) n.setAttribute(a, t); }
  if (n.tagName !== 'TEXTAREA') for (const c of [...n.childNodes]) trWalk(c);
}
let trObs = null;
function applyLang() {
  const h = document.documentElement; h.lang = XL || LANG; h.dir = LANG === 'en' && XL !== 'ur' ? 'ltr' : 'rtl'; h.classList.toggle('xl', !!XL);   // .xl: a worker's language reads the English side of ar/en pairs (calculators), translated
  document.title = ADMIN ? (LANG === 'en' ? 'Waad · admin' : 'وعد · لوحة الإدارة') : LANG === 'en' ? 'Waad · HR and finance' : 'وعد · الموارد البشرية والمالية';
  if (trObs) { trObs.disconnect(); trObs = null; }
  if (LANG !== 'en') return;
  trWalk(document.body);
  trObs = new MutationObserver(ms => { for (const m of ms) { if (m.type === 'childList') m.addedNodes.forEach(trWalk); else trWalk(m.target); } });
  trObs.observe(document.body, { childList: true, subtree: true, characterData: true, attributes: true, attributeFilter: TR_ATTRS });
}
// the invisible marks (uT, Urdu) stay on the screen: what is copied from it carries none of them
document.addEventListener('copy', e => { const t = e.target && e.target.value === undefined ? String(getSelection()) : ''; if (t.includes(XM) && e.clipboardData) { e.clipboardData.setData('text/plain', xClean(t)); e.preventDefault(); } });
function setLang(l) { XL = XLS[l] ? l : ''; LANG = l === 'ar' ? 'ar' : 'en'; LS.set('waad.lang', LANG); LS.set('waad.xl', XL || null); const d = document.getElementById('dlg'); if (d && d.open) d.close();
  // the language's words first, then the page turns to its direction: it used to turn while the former words still stood on it
  const go = () => { applyLang(); boot(); }, want = typeof needChunk === 'function' ? [LANG === 'en' && typeof EN_OK !== 'undefined' && !EN_OK && 'en', XL && 'xl_' + XL].filter(Boolean) : [];
  if (want.length) Promise.all(want.map(w => needChunk(w).catch(() => {}))).then(go); else go(); }
// the language list: Arabic, English and the workers' languages (their names in their own script)
function langPick() {
  const L = [['ar', 'العربية'], ['en', 'English'], ...Object.entries(XLS)];
  const d = modal(LANG === 'en' ? 'Language' : 'اللغة · Language', `<div class="langs" role="list">${L.map(([k, n]) => `<button type="button" class="btn${(XL || LANG) === k ? ' pri' : ''}" data-lg="${k}" lang="${k}" data-nt role="listitem">${esc(n)}</button>`).join('')}</div>
    <p class="small muted" data-nt>${esc('اردو · हिन्दी · Filipino · বাংলা: ' + (LANG === 'en' ? 'employee screens; the rest in English. Tell us about any unclear word.' : 'لشاشات الموظف، والباقي بالإنجليزية. أبلغنا عن أي كلمة غير واضحة.'))}</p>`, { ok: '×' });
  $$('[data-lg]', d).forEach(b => b.onclick = () => { d.close(); setLang(b.dataset.lg); });
}
const langBtn = cls => `<button type="button" class="${cls}" id="lg" data-nt lang="${LANG === 'en' ? 'ar' : 'en'}" aria-label="${LANG === 'en' ? 'العربية' : 'English'}"><span class="bt">${LANG === 'en' ? 'العربية' : 'English'}</span><span class="bs">${LANG === 'en' ? 'ع' : 'EN'}</span></button>`;

/* ===== parts loaded when their screen opens (build.py writes chunks/<name>-<hash>.js; WAAD_CHUNKS maps the names) =====
   A quarter of a minute after the page loads they are fetched quietly too, so the installed app keeps them for use offline. */
const chunkWait = {};
function needChunk(n) {
  const src = typeof WAAD_CHUNKS !== 'undefined' && WAAD_CHUNKS[n]; if (!src) return Promise.resolve();
  return chunkWait[n] || (chunkWait[n] = new Promise((res, rej) => { const sc = document.createElement('script'); sc.src = src; sc.onload = res;
    sc.onerror = () => { delete chunkWait[n]; sc.remove(); rej(new Error(tr('تعذّر تحميل جزء من النظام، تحقق من الاتصال وأعد تحميل الصفحة'))); }; document.head.appendChild(sc); }));
}
// a screen whose code is a part (build.py LAZY_VIEWS): its first visit loads the part, which puts the real screen in VIEWS
function lazyView(part, key) {
  const f = async (...a) => { await needChunk(part); if (VIEWS[key] === f) throw new Error(tr('تعذّر تحميل جزء من النظام، تحقق من الاتصال وأعد تحميل الصفحة')); return VIEWS[key](...a); };
  return f;
}
// the service worker saw a newer build on the server (sw.js): a quiet bar offers to load it
if (typeof WAAD_CHUNKS !== 'undefined' && 'serviceWorker' in navigator) navigator.serviceWorker.addEventListener('message', ev => {
  if (!ev.data || ev.data.t !== 'waad-update' || document.getElementById('updbar')) return;
  const b = document.createElement('div'); b.id = 'updbar'; b.className = 'updbar'; b.setAttribute('role', 'status');
  b.innerHTML = `<span>${esc(tr('نسخة جديدة من وعد جاهزة'))}</span> <button type="button" class="btn sm pri">${esc(tr('تحديث الآن'))}</button>`;
  b.querySelector('button').onclick = () => location.reload(); document.body.appendChild(b); });
// only the parts this person can use (review 2026-12-15: every user fetched all 14, 12 MB, five languages they never read): their own
// worker's language, English, and the forms and calculators for the management roles; nothing on a data saver or a slow line
function chunkPrefetchList() {
  if (typeof WAAD_CHUNKS === 'undefined') return [];
  const c = navigator.connection; if (c && (c.saveData || /(^|-)(2g|3g)$/.test(c.effectiveType || ''))) return [];
  const n = ['en']; if (XL) n.push('xl_' + XL, 'akx_' + XL);
  if (S.session && !plainEmp()) n.push('forms', 'tools', ...Object.keys(WAAD_CHUNKS).filter(k => /^[vs]_/.test(k)));   // and the screens loaded on first visit
  return n.filter(k => WAAD_CHUNKS[k]).map(k => WAAD_CHUNKS[k]);
}
if (typeof WAAD_CHUNKS !== 'undefined') window.addEventListener('load', () => setTimeout(() => chunkPrefetchList().forEach(u => fetch(u).catch(() => {})), 15000));
// the page in two parts (build.py, mobile speed 2026-12-19): this file comes first and shows the sign-in screen while the rest of the
// system (every other screen) is still arriving; waadReady() resolves once the rest has run. The admin site and older pages are one part.
let waadReadyOk = typeof WAAD_SPLIT === 'undefined', waadReadyFn = null;
const waadReadyP = new Promise(r => { waadReadyFn = r; });
function waadReady() { return waadReadyOk ? Promise.resolve() : waadReadyP; }
function waadReadyNow() { waadReadyOk = true; waadReadyFn(); }
// run now when the rest of the page is here (the order of things stays as it was), else as soon as it lands
const afterRest = f => waadReadyOk ? f() : waadReady().then(f);

/* ===== minimal Supabase client (Auth + PostgREST) — no external dependency ===== */
const S = { session: LS.get('waad.session'), cid: LS.get('waad.cid'), companies: [], role: null, emp: null, perms: new Set(), company: null, myEmp: null };
let refreshing = null;
function setSession(s) { if (s && !S.session) { LS.set('waad.act', Date.now()); setTimeout(() => { if (S.session) db.rpc('login_note', { p_method: /@staff\.waad\.app$/i.test((s.user || {}).email || '') ? 'staff' : 'app' }).catch(() => {}); }, 0); }   // a new sign-in starts the idle clock (0210); 0332: and goes to the sign-in log
  S.session = s ? { access_token: s.access_token, refresh_token: s.refresh_token, expires_at: Date.now() + (s.expires_in || 3600) * 1000, user: s.user } : null; LS.set('waad.session', S.session); }
async function refreshSession() {
  if (!S.session) throw new Error('no session');
  if (!refreshing) refreshing = (async () => {
    const r = await fetch(CFG.url + '/auth/v1/token?grant_type=refresh_token', { method: 'POST', headers: { apikey: CFG.key, 'Content-Type': 'application/json' }, body: JSON.stringify({ refresh_token: S.session.refresh_token }) });
    const j = await r.json().catch(() => ({}));
    // 0359: only a refused token ends the session. «Too many requests» (one office address in the morning) or a fault of the service keeps it for the next try
    if (r.status === 429 || r.status >= 500) throw new ApiError(authMsg(j) || arMsg('HTTP ' + r.status), r.status);
    if (!r.ok) { setSession(null); throw new ApiError(authMsg(j), 401); }
    setSession(j);
  })().finally(() => { refreshing = null; });
  return refreshing;
}
class ApiError extends Error { constructor(m, status, code) { super(m); this.status = status; this.code = code; } }
const EN_AR = [[/deadlock detected|40P01/i, 'كان غيرك يعمل على السجل نفسه في اللحظة نفسها، ولم يُحفظ شيء. أعد المحاولة'], 
  [/invalid input syntax for type uuid/i, 'الرابط غير صحيح أو السجل غير موجود، ارجع للقائمة وافتحه من جديد'],
  [/permission denied|row-level security|42501/i, 'ليست لديك صلاحية لهذا الإجراء'],
  [/duplicate key.*(emp_no)/i, 'الرقم الوظيفي مستخدم مسبقا'],
  [/duplicate key.*(code)/i, 'الرمز مستخدم مسبقا'],
  [/duplicate key|23505/i, 'السجل موجود مسبقا'],
  [/national_id_check|national_id/i, 'رقم الهوية/الإقامة 10 أرقام يبدأ بـ 1 أو 2'],
  [/iban_check/i, 'الآيبان يبدأ بـ SA ويليه 22 رقما'],
  [/vat_no_check/i, 'الرقم الضريبي 15 رقما يبدأ وينتهي بـ 3'],
  [/cr_no_check/i, 'السجل التجاري 10 أرقام'],
  [/phone_check/i, 'رقم الجوال بصيغة 05XXXXXXXX'],
  [/full_name_check|name_check/i, 'الاسم 3 أحرف على الأقل'],
  [/violates check constraint/i, 'قيمة غير صالحة في أحد الحقول'],
  [/violates not-null|null value in column|23502/i, 'حقل مطلوب فارغ، أكمل البيانات ثم أعد المحاولة'],
  [/value too long for type|22001/i, 'النص أطول من المسموح في أحد الحقول'],
  [/out of range|numeric field overflow|22003/i, 'رقم أو تاريخ خارج الحد المقبول'],
  [/violates foreign key/i, 'لا يمكن الحذف لارتباطه بسجلات أخرى'],
  [/invalid input syntax for type (numeric|integer)/i, 'أدخل رقما صحيحا'],
  [/invalid input syntax for type date/i, 'أدخل تاريخا صحيحا'],
  [/invalid input syntax for type time/i, 'اكتب التاريخ والوقت كاملين'],
  [/Invalid login credentials/i, 'البريد أو كلمة المرور غير صحيحة'],
  [/Email not confirmed/i, 'لم يُؤكَّد البريد بعد، افتح رابط التأكيد في بريدك'],
  [/User already registered/i, 'هذا البريد مسجّل مسبقا، سجّل الدخول'],
  [/Password should be at least/i, 'كلمة المرور 8 أحرف على الأقل'],
  [/confirmation (mail|email)|sending.*email/i, 'أطفئ خيار «Confirm email» في إعدادات Supabase ثم أعد المحاولة'],
  [/captcha/i, 'لم يكتمل التحقق من أنك لست روبوتا. أعد تحميل الصفحة ثم حاول مرة أخرى'],
  [/rate limit|too many/i, 'محاولات كثيرة، انتظر قليلا ثم أعد المحاولة'],
  [/Failed to fetch|NetworkError|Load failed/i, 'تعذّر الاتصال بالخادم، تحقق من الإنترنت'],
  [/HTTP 5\d\d|\b50[234]\b|timeout|timed out|statement_timeout|57014/i, 'نواجه مشكلة مؤقتة ونعمل على حلها، حاول بعد قليل'],   // brand voice (guide p. 29)
];
// 0371: words only a programmer reads never reach the screen, whatever sentence the database makes of them; the console keeps them
const DB_EN = /\b(relation|column|constraint|violates|syntax|operator|function|schema|null value|unnest|jsonb?|PGRST\d+|SQLSTATE|cardinality|permission denied|duplicate|record "|cannot|could not|must be|does not exist)\b/i;
// require_role() names the roles by their codes: «{owner,admin}» is read as their names
const roleWords = m => m.replace(/ ?\{([a-z]+(?:,[a-z]+)*)\}/g, (w, l) => { const r = l.split(','); return r.every(k => ROLES[k]) ? ': ' + r.map(k => ROLES[k]).join('، ') : w; });
function arMsg(m) { m = String(m || ''); if (/[؀-ۿ]/.test(m)) return roleWords(m); for (const [re, ar] of EN_AR) if (re.test(m)) return ar; if (m && DB_EN.test(m)) { try { console.warn(m); } catch (e) { /* no console */ } return 'تعذر إتمام العملية. راجع الحقول ثم أعد المحاولة، وإن تكرر فأبلغ دعم وعد'; } return m || 'نواجه مشكلة مؤقتة ونعمل على حلها، حاول بعد قليل'; }
function authMsg(j) { return arMsg(j.msg || j.error_description || j.message || j.error || ''); }
let LOADN = 0, LOADT = 0;
const loadBar = d => { LOADN = Math.max(0, LOADN + d); clearTimeout(LOADT); let b = document.getElementById('loadbar');
  if (LOADN) LOADT = setTimeout(() => { if (!LOADN) return; if (!b) { b = document.createElement('div'); b.id = 'loadbar'; b.setAttribute('role', 'progressbar'); b.setAttribute('aria-label', tr('جار التحميل')); document.body.appendChild(b); } b.hidden = false; }, 350);
  else if (b) b.hidden = true; };
async function api(path, opts = {}) { loadBar(1); try { return await api0(path, opts); } finally { loadBar(-1); } }
async function api0(path, { method = 'GET', body, headers = {}, retry = true } = {}) {
  if (DEMO) return demoApi(path, method, body);
  if (S.session && Date.now() > S.session.expires_at - 60000) { try { await refreshSession(); } catch (e) {} }
  const h = Object.assign({ apikey: CFG.key, 'Content-Type': 'application/json' }, headers);
  if (S.session) h.Authorization = 'Bearer ' + S.session.access_token;
  let r;
  try { r = await fetch(CFG.url + path, { method, headers: h, body: body === undefined ? undefined : xClean(JSON.stringify(body)) }); }
  catch (e) { throw new ApiError(arMsg(e.message), 0); }
  if (r.status === 401 && retry && S.session) {
    const t = await r.clone().text();
    if (/jwt|expired|token/i.test(t)) { await refreshSession(); return api0(path, { method, body, headers, retry: false }); }
  }
  const txt = await r.text(); let j = null; try { j = txt ? JSON.parse(txt) : null; } catch (e) { j = txt; }
  if (!r.ok) { const m0 = (j && (j.message || j.msg || j.error_description)) || r.statusText;   // 0292: a write refused in read-only says why
    if (typeof srvErrLog === 'function') srvErrLog(path, r.status, j && j.code);   // 0343: a fault (not a refusal) is reported: name and code only
    if (method !== 'GET' && typeof subRO === 'function' && subRO() && /row-level|permission denied|42501/i.test(m0 + ' ' + (j && j.code))) throw new ApiError(tr('المنشأة في وضع القراءة فقط بعد انتهاء الاشتراك: تستطيع العرض والتصدير والطباعة، وجدّد للعودة إلى الحفظ'), r.status, j && j.code);
    throw Object.assign(new ApiError(arMsg(m0), r.status, j && j.code), { rule: (String(m0).match(/violates check constraint "(\w+)"/) || [])[1], hint: j && j.hint }); }
  return j;
}
const qs = o => Object.entries(o).filter(([, v]) => v !== undefined && v !== null).map(([k, v]) => encodeURIComponent(k) + '=' + encodeURIComponent(v)).join('&');
/* bilingual data: English names stored next to the Arabic ones are taught to the translator, so in English mode every
   place that shows an Arabic name (tables, selects, letters, printouts) shows the English one — no per-screen code */
const BILINGUAL = { employees: [['full_name', 'full_name_en'], ['job_title', 'job_title_en']], departments: [['name', 'name_en']], companies: [['name', 'name_en']],
  accounts: [['name', 'name_en']], parties: [['name', 'name_en']], items: [['name', 'name_en']], work_sites: [['name', 'name_en']], shifts: [['name', 'name_en']], holidays: [['name', 'name_en']],
  review_cycles: [['name', 'name_en']], job_openings: [['title', 'title_en']], candidates: [['full_name', 'full_name_en']], trainings: [['title', 'title_en']], employee_documents: [['title', 'title_en']], employee_allowances: [['name', 'name_en']], policies: [['title', 'title_en']], custody_items: [['name', 'name_en']], cost_centers: [['name', 'name_en']] };
// in English mode, learn every stored English name up front so lists and reports built from functions show them too
async function preloadNames() {
  if (LANG !== 'en' || !S.cid) return;
  await Promise.all(Object.entries(BILINGUAL).filter(([t]) => t !== 'companies').map(([t, pairs]) =>
    db.get(t, { company_id: 'eq.' + S.cid, select: pairs.flat().join(',') }).catch(() => [])));
}
const enF = (name, v, label = 'الاسم بالإنجليزية', cls = '') => field(label, inp(name, v, 'dir="ltr"'), cls);
function learnNames(rows, pairs) {
  (Array.isArray(rows) ? rows : [rows]).forEach(r => r && pairs.forEach(([a, b]) => { if (r[b]) learnName(r[a], r[b]); }));
}
// The server returns at most DB_MAX rows per read (Supabase «max rows»): a read without its own limit that comes back exactly full is
// read on, page by page, so no list, report or export is silently cut at 1,000 rows (review 2026-12-21). Functions (rpc) are
// not re-called: one may write, and reading it again would repeat the write
const DB_MAX = 1000, DB_PAGES = 300;
async function dbAll(first, page) {
  if (!Array.isArray(first) || first.length !== DB_MAX) return first;
  // four pages at a time; a page that fails is asked once more, then the whole list fails: part of a list must never pass for all of it
  const all = first.slice(), key = JSON.stringify(first[0]), one = i => page(i * DB_MAX).catch(() => new Promise(ok => setTimeout(ok, 400)).then(() => page(i * DB_MAX)));
  for (let i = 1; i < DB_PAGES; i += 4) { const set = await Promise.all([0, 1, 2, 3].map(k => one(i + k))); let end = false;
    for (const r of set) { if (!Array.isArray(r) || !r.length || JSON.stringify(r[0]) === key) { end = true; break; } all.push(...r); if (r.length < DB_MAX) { end = true; break; } }
    if (end) break; }
  return all;
}
// 0358: someone from whom the owner hid IDs, IBANs or pay (S.fp = {id: 'mask' | 'reveal', …}) reads and writes these tables through the
// masked views; for everybody else S.fp is null and nothing changes. The database refuses the real rows either way
const FP_TBL = new Set(['employees', 'employee_documents', 'employee_dependents', 'insurance_members', 'candidates', 'penalties', 'requests', 'letters', 'job_changes', 'timesheets', 'expat_recruits', 'org_plans', 'project_status_reports', 'board_packs', 'strat_reviews', 'production_orders']);
const dbT = t => typeof S !== 'undefined' && S.view && t === 'companies' ? 'companies_vw' : typeof S !== 'undefined' && S.fp && FP_TBL.has(t) ? t + '_fp' : t;   // 0384: a company somebody only looks into, without its public keys
const fpHid = (r, k) => !!(r && Array.isArray(r.fp_hidden) && r.fp_hidden.includes(k));
const FP_DOTS = '••••••';
// 0362: the punch photos are not readable from the table (att_photos), so «everything» of an attendance row is named
const ATT_COLS = 'id,company_id,employee_id,day,shift_id,check_in,check_out,in_lat,in_lng,in_acc,in_site,out_lat,out_lng,out_acc,out_site,sched_start,sched_end,late_min,early_min,worked_min,extra_min,ot_min,source,note,updated_by,updated_at,permit_min,ot_comp_min,in_offline,out_offline,in_recv_at,out_recv_at';
/* 0384: a person the group's owner lets look into a subsidiary. The database refuses every change; here the screens stop offering them.
   S.view = {scopes, until, group} while such a company is open. A dialog that only prints, exports or searches keeps its button. */
const viewErr = () => new ApiError(tr('صلاحيتك في هذه المنشأة للاطلاع فقط: لا إضافة ولا تعديل ولا حذف'), 403, '42501');
const viewReads = (...ts) => ts.some(t => !/جديد|\bnew\b/i.test(String(t || '')) && /^\s*(طباعة|تصدير|تنزيل|عرض|بحث|احسب|حساب|تصفية|تطبيق|print|export|download|view|show|search|calculate|filter|apply)/i.test(String(t || '')));
const VIEW_SHUT = new Set(['mywork', 'deptwork', 'reportto', 'settings', 'users', 'permissions', 'roles', 'delegate', 'fieldprivacy', 'secaudit', 'accesslog', 'approvals', 'myappr', 'docappr', 'migrate', 'support', 'ideas', 'chat', 'teamchat', 'penalties', 'safety', 'safetyinsp', 'safetykpi', 'pip', 'grievances', 'legal', 'gov', 'grc', 'iaudit', 'deleteaccount']);
const viewShut = h => !!S.view && VIEW_SHUT.has(String(h || '').split('?')[0].split('/')[1] || '');
// 0389: a read that came back as long as its limit holds the latest rows only: remembered (S.caps, emptied by every screen opened), so a search
// box over it never looks in a part of the records without a word (listfind.js lfOlder). S.older: the older rows the person asked to see
function capSeen(t, q, r) {
  if (!Array.isArray(r) || +q.limit < 50 || r.length < +q.limit || typeof LF_MIN === 'undefined') return r;
  const key = t + qs(q), old = S.older && S.older.h === location.hash && S.older.rows.find(x => x.key === key), have = new Set(r.map(x => x.id).filter(Boolean));
  (S.caps = S.caps || []).push({ t: have.size ? t : null, q, key, n: r.length, have }); if (old) { const more = old.rows.filter(x => !have.has(x.id)); more.forEach(x => have.add(x.id)); S.caps[S.caps.length - 1].n += more.length; return r.concat(more); }
  return r;
}
const CAP_N = new Set([50, 60, 100, 150, 200, 300, 400, 500, 600, 1000, 1500, 2000, 3000, 5000]);
const capRpc = r => { for (const a of Array.isArray(r) ? [r] : r && typeof r === 'object' ? Object.values(r) : []) if (Array.isArray(a) && CAP_N.has(a.length) && a[0] && typeof a[0] === 'object') (S.caps = S.caps || []).push({ t: null, n: a.length }); };
// a long list of ids does not fit in one address (the server answers 414 or 431): it is asked for 100 at a time, then put back in the order asked for
const dbLong = q => q.limit != null || q.offset != null ? null : Object.keys(q).find(k => typeof q[k] === 'string' && q[k].length > 4200 && /^in\.\([0-9a-f,-]+\)$/i.test(q[k]));
function dbSort(rows, order) {
  const by = String(order || '').split(',').filter(Boolean).map(o => { const [c, ...f] = o.split('.'), d = f.includes('desc') ? -1 : 1; return { c, d, n: f.includes('nullsfirst') ? -1 : f.includes('nullslast') ? 1 : d }; });
  return by.length ? rows.sort((x, y) => { for (const { c, d, n } of by) { const a = x[c], b = y[c]; if (a === b || (a == null && b == null)) continue; if (a == null) return n; if (b == null) return -n; if (a < b) return -d; if (a > b) return d; } return 0; }) : rows;
}
async function dbParts(t, q, k) {
  const ids = [...new Set(q[k].slice(4, -1).split(','))], parts = [], out = []; for (let i = 0; i < ids.length; i += 100) parts.push(ids.slice(i, i + 100));
  for (let i = 0; i < parts.length; i += 4) (await Promise.all(parts.slice(i, i + 4).map(x => db.get(t, Object.assign({}, q, { [k]: 'in.(' + x.join(',') + ')' }))))).forEach(r => out.push(...r));
  return dbSort(out, q.order);
}
// two people on one record: a change is compared with what this screen had read. A field that someone else changed in between is
// shown with its present value, and nothing is overwritten unless the user says so.
const SEEN = new Map();
function rowsSeen(t, rows) {
  if (DEMO || !Array.isArray(rows) || rows.length > 6000) return; let m = SEEN.get(t); if (!m || m.size > 20000) SEEN.set(t, m = new Map());
  for (const r of rows) if (r && typeof r.id === 'string') m.set(r.id, m.has(r.id) ? Object.assign({}, m.get(r.id), r) : r);
}
const clashOf = (was, now, patch) => Object.keys(patch).filter(k => k in was && k in now && JSON.stringify(now[k]) !== JSON.stringify(was[k]) && String(now[k] == null ? '' : typeof now[k] === 'object' ? JSON.stringify(now[k]) : now[k]) !== String(patch[k] == null ? '' : typeof patch[k] === 'object' ? JSON.stringify(patch[k]) : patch[k]));
async function editClash(t, q, patch) {
  const id = q && typeof q.id === 'string' && /^eq\./.test(q.id) ? q.id.slice(3) : null, was = id && SEEN.has(t) ? SEEN.get(t).get(id) : null; if (DEMO || !was || !patch) return;
  const ks = Object.keys(patch).filter(k => k in was); if (!ks.length) return;
  const now = (await api('/rest/v1/' + dbT(t) + '?' + qs({ select: ks.join(','), id: q.id })).catch(() => []))[0]; if (!now) return;
  const c = clashOf(was, now, patch); if (!c.length) return;
  const nm = k => { const i = document.querySelector('#dlg[open] [name="' + k + '"]'), l = i && ((i.id && document.querySelector('#dlg label[for="' + i.id + '"]')) || i.closest('label')), x = l && l.textContent.replace('*', '').trim(), a = (window.WAAD_FN || {})[k]; return x || (a ? tr(a) : k.replace(/_/g, ' ')); }, v = x => x == null || x === '' ? '—' : x === true ? tr('نعم') : x === false ? tr('لا') : typeof x === 'object' ? '…' : String(x).slice(0, 60);
  if (!confirm(tr('غيّر شخص آخر هذا السجل بعد أن فتحته') + ':\n' + c.slice(0, 6).map(k => '• ' + nm(k) + ': ' + v(was[k]) + ' ← ' + v(now[k])).join('\n') + '\n\n' + tr('هل تريد حفظ تعديلك فوق تعديله؟'))) { rowsSeen(t, [Object.assign({ id }, now)]); throw new Error(tr('لم يُحفظ تعديلك. حدّث الصفحة لترى آخر نسخة من السجل')); }
}
// 0426: a company may ask for the reason of an edit. The server refuses the edit without one; it is asked for here, sent beside the same
// edit, and serves the rest of that save (one save may touch several records), never a later one
const WHY = { t: '', at: 0 };
const whyHead = s => btoa(String.fromCharCode(...new TextEncoder().encode(s)));
function whyAsk() {
  return new Promise(res => {
    const d = document.createElement('dialog'); d.id = 'whydlg'; d.setAttribute('aria-labelledby', 'whyh');
    d.innerHTML = `<form method="dialog" style="padding:20px"><h2 id="whyh" style="margin-top:0">${esc(tr('سبب التعديل'))}</h2><p class="small muted">${esc(tr('منشأتك تطلب سبب التعديل، ويُحفظ في سجل التغييرات.'))}</p>
      ${field('السبب', '<input name="why" id="whyi" maxlength="300" required autocomplete="off">')}
      <div class="row" style="gap:8px;margin-top:14px"><button class="btn pri" value="ok">${esc(tr('حفظ التعديل'))}</button><button type="button" class="btn" id="whyx">${esc(tr('إلغاء'))}</button></div></form>`;
    document.body.appendChild(d); const i = d.querySelector('[name=why]'), end = v => { d.close(); d.remove(); res(v); };
    d.querySelector('form').onsubmit = ev => { ev.preventDefault(); const v = i.value.trim(); if (v) end(v); else i.focus(); };
    d.querySelector('#whyx').onclick = () => end(''); d.oncancel = ev => { ev.preventDefault(); end(''); };
    d.showModal(); i.focus();
  });
}
let whyOpen = null;
async function whyPatch(path, patch) {
  const go = w => api(path, { method: 'PATCH', body: patch, headers: Object.assign({ Prefer: 'return=representation' }, w ? { 'x-reason': whyHead(w) } : {}) });
  const kept = () => WHY.t && Date.now() - WHY.at < 5000 ? WHY.t : '';
  try { const w = kept(), r = await go(w); if (w) WHY.at = Date.now(); return r; } catch (e) {
    if (e.hint !== 'edit_reason') throw e;
    let w = kept(); if (!w) { whyOpen = whyOpen || whyAsk().finally(() => { whyOpen = null; }); w = await whyOpen; }
    if (!w) throw new Error(tr('لم يُحفظ التعديل: السبب مطلوب'));
    WHY.t = w; WHY.at = Date.now(); const r = await go(w); WHY.at = Date.now(); return r; }
}
const db = {
  get: (t, q = {}) => { const long = dbLong(q); if (long) return dbParts(t, q, long).then(r => { rowsSeen(t, r); return r; }); const q1 = Object.assign({ select: t === 'attendance' ? ATT_COLS : '*' }, q), own = q.limit != null || q.offset != null;
    return api('/rest/v1/' + dbT(t) + '?' + qs(q1)).then(r => own ? r : dbAll(r, off => api('/rest/v1/' + dbT(t) + '?' + qs(Object.assign({}, q1, { offset: off, limit: DB_MAX })))))
      .then(r => own ? capSeen(t, q, r) : r).then(r => { rowsSeen(t, r); if (BILINGUAL[t]) learnNames(r, BILINGUAL[t]); return r; }); },
  ins: (t, rows) => S.view ? Promise.reject(viewErr()) : api('/rest/v1/' + dbT(t), { method: 'POST', body: rows, headers: { Prefer: 'return=representation' } }).then(r => { if (FILE_TBL.has(t)) (Array.isArray(r) ? r : [r]).forEach(x => x && x.id && fileMove(t, x.id)); return r; }),
  upd: async (t, q, patch) => { if (S.view) throw viewErr(); await editClash(t, q, patch); const r = await whyPatch('/rest/v1/' + dbT(t) + '?' + qs(q), patch); rowsSeen(t, r); return r; },
  del: (t, q) => S.view ? Promise.reject(viewErr()) : api('/rest/v1/' + dbT(t) + '?' + qs(q), { method: 'DELETE', headers: { Prefer: 'return=representation' } }),
  rpc: (fn, args = {}) => api('/rest/v1/rpc/' + fn, { method: 'POST', body: args }).then(r => { if ((Array.isArray(args.p_files) && args.p_files.length) || (args.p_payload && Array.isArray(args.p_payload.files) && args.p_payload.files.length)) fileMoveNew(); if (S.zatcaOn && /^post_(sales_invoice|credit_note|debit_note)|invoice_from|to_invoice/.test(fn)) zatcaKick(); capRpc(r); return r; }).catch(e => typeof apprCatch === 'function' ? apprCatch(e, fn, args) : Promise.reject(e)),   // approvals.js is in the rest of the page: before it lands the error stays as it is (a 401 is still a 401)
};
// ZATCA Phase 2: a company linked to Fatoora sends its sales documents from the server (function «zatca», chain order).
// The app only asks it to start: right after a sales invoice / credit / debit note is posted, and when a finance user opens it.
// «ثبّت وعد على جوالك»: the app is installable (web app). Chrome / Edge / Android offer their own prompt;
// iPhone has none, so the steps are shown instead.
let installEvt = null;
window.addEventListener('beforeinstallprompt', e => { e.preventDefault(); installEvt = e; });
const isStandalone = () => (window.matchMedia && matchMedia('(display-mode: standalone)').matches) || navigator.standalone === true;
// «تفعيل التنبيهات»: notifications on this device (0106) — the notify job sends them every few minutes
const pushOk = () => 'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window;
const b64u = s => { const b = atob((s + '='.repeat((4 - s.length % 4) % 4)).replace(/-/g, '+').replace(/_/g, '/')); return Uint8Array.from(b, c => c.charCodeAt(0)); };
// the store apps: the phone's own notifications (APNs / FCM, 0174) instead of Web Push; quiet = re-register at start
// when already allowed, without asking. A tap on a notification opens its screen.
const pushNative = () => (window.Capacitor && typeof Capacitor.isNativePlatform === 'function' && Capacitor.isNativePlatform() && Capacitor.Plugins && Capacitor.Plugins.PushNotifications) || null;
async function pushNativeEnable(quiet) {
  const pn = pushNative(); if (!pn || !S.session) return;
  try {
    let p = await pn.checkPermissions();
    if (p.receive !== 'granted') { if (quiet) return; p = await pn.requestPermissions(); }
    if (p.receive !== 'granted') { if (!quiet) toast(tr('لم يُسمح بالتنبيهات؛ فعّلها من إعدادات الجوال')); return; }
    if (!pushNativeEnable.on) { pushNativeEnable.on = true;
      pn.addListener('registration', t => db.rpc('push_device_register', { p_platform: Capacitor.getPlatform(), p_token: t.value })
        .then(() => { if (!pushNativeEnable.quiet) toast(tr('تم تفعيل التنبيهات على هذا الجهاز')); }).catch(() => {}));
      pn.addListener('registrationError', () => { if (!pushNativeEnable.quiet) toast(tr('تعذّر تفعيل التنبيهات على هذا الجهاز')); });
      pn.addListener('pushNotificationActionPerformed', a => { const u = a && a.notification && a.notification.data && a.notification.data.url; if (u && /^#\//.test(u)) location.hash = u; }); }
    pushNativeEnable.quiet = !!quiet; await pn.register();
  } catch (e) { if (!quiet) toast(tr('تعذّر تفعيل التنبيهات على هذا الجهاز')); }
}
async function pushEnable() {
  if (pushNative()) return pushNativeEnable(false);
  if (window.Capacitor && IN_APP) return toast(tr('تنبيهات الجوال غير مفعّلة في هذه النسخة من التطبيق، وتجد تنبيهاتك داخل وعد'));   // an app built without its notification keys
  const ios = /iphone|ipad|ipod/i.test(navigator.userAgent);
  if (!pushOk() || (ios && !isStandalone())) return modal(tr('تفعيل التنبيهات'), `<p style="margin-top:0">${esc(tr(ios ? 'في الآيفون تعمل التنبيهات بعد تثبيت وعد على الشاشة الرئيسية (iOS 16.4 أو أحدث): ثبّته من القائمة، ثم افتحه من أيقونته وفعّل التنبيهات.' : 'متصفحك لا يدعم التنبيهات. جرّب Chrome أو Edge أو Safari حديث.'))}</p>`, { ok: 'تم' });
  const reg = await navigator.serviceWorker.getRegistration();
  if (!reg) return toast(tr('أعد فتح وعد ثم حاول مرة أخرى'));
  const key = await db.rpc('push_public_key').catch(() => null);
  if (!key) return toast(tr('التنبيهات تُجهَّز الآن، حاول بعد عشر دقائق'));
  const perm = await Notification.requestPermission();
  if (perm !== 'granted') return toast(tr('لم يُسمح بالتنبيهات في المتصفح؛ فعّلها من إعدادات الموقع'));
  try {
    let sub = await reg.pushManager.getSubscription();
    if (!sub) sub = await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: b64u(key) });
    const j = sub.toJSON(); await db.rpc('push_subscribe', { p_endpoint: j.endpoint, p_p256dh: j.keys.p256dh, p_auth: j.keys.auth });
    toast(tr('تم تفعيل التنبيهات على هذا الجهاز'));
  } catch (e) { toast(tr('تعذّر تفعيل التنبيهات على هذا الجهاز')); }
}
document.addEventListener('click', e => { if (e.target && e.target.closest && e.target.closest('#ainst')) installApp(); });
// Arabic-Indic digits typed or pasted anywhere become 0-9 (owner's decision: numbers are kept in English digits)
// 0368: the decimals and thousands signs too, at the caret and over the selection (numpure.js, shared with the website)
const toLatinDigits = NUMX.digits; NUMX.bind(document);
async function installApp() {
  if (installEvt) { installEvt.prompt(); const r = await installEvt.userChoice.catch(() => null); installEvt = null; if (r && r.outcome === 'accepted') toast(tr('تم تثبيت وعد')); return; }
  const ios = /iphone|ipad|ipod/i.test(navigator.userAgent);
  modal(tr('ثبّت وعد على جوالك'), `<ol style="padding-inline-start:20px;margin:0">${(ios
    ? ['افتح وعد في متصفح Safari.', 'اضغط زر المشاركة (المربع والسهم للأعلى) أسفل الشاشة.', 'اختر «إضافة إلى الشاشة الرئيسية» ثم «إضافة».']
    : ['افتح قائمة المتصفح (⋮ أعلى الشاشة).', 'اختر «تثبيت التطبيق» أو «إضافة إلى الشاشة الرئيسية».', 'يظهر وعد بأيقونته مثل أي تطبيق، ويفتح بدون شريط المتصفح.']).map(x => `<li style="margin-bottom:6px">${esc(tr(x))}</li>`).join('')}</ol>
    <p class="muted small">${esc(tr('مجاني وبدون متجر التطبيقات، ويتحدّث تلقائيا.'))}</p>`, { ok: 'تم' });
}
// a Supabase Edge Function, called with the user's own login (the function asks the database what they may do)
async function fnCall(name, body) {
  const r = await fetch(CFG.url + '/functions/v1/' + name, { method: 'POST', headers: { apikey: CFG.key, Authorization: 'Bearer ' + (S.session ? S.session.access_token : ''), 'Content-Type': 'application/json' },
    body: xClean(JSON.stringify(body)) }).catch(e => { throw new ApiError(arMsg(e.message), 0); });
  const j = await r.json().catch(() => ({}));
  if (!r.ok || j.error) throw new ApiError(j.error || j.message || ('HTTP ' + r.status), r.status);
  return j;
}
// attachments (0198): a file is saved in its row as before, then the «files» function moves it to Storage (best effort: if that
// fails it stays in the database and keeps working; the notify job moves it later). Reads take the row's copy or a one-minute link.
const FILE_TBL = new Set(['work_files', 'acct_files', 'pr_files', 'audit_evidence', 'calib_records', 'legal_files', 'it_files', 'supplier_files', 'law_firm_files', 'gov_docs', 'agreement_files', 'archive_docs', 'candidate_files', 'company_document_files', 'contract_files', 'custody_files', 'document_files',
  'project_docs', 'purchase_bill_files', 'request_attachments', 'supplier_inbox_files', 'travel_files', 'vehicle_files', 'mail_applications']);
function fileMove(table, id) { if (!DEMO && S.session) fnCall('files', { action: 'move', table, id }).catch(() => {}); }
// files saved by a database function (request and travel attachments): move the ones this user can see that still wait
function fileMoveNew() {
  if (DEMO || !S.session || !S.cid) return;
  ['request_attachments', 'travel_files'].forEach(t => db.get(t, { company_id: 'eq.' + S.cid, data: 'not.is.null', path: 'is.null', select: 'id', order: 'id', limit: 10 })
    .then(rows => rows.forEach(x => fileMove(t, x.id))).catch(() => {}));
}
// a file's bytes wherever it lives: { name, mime, u (Uint8Array) }
async function fileBytes(table, id, row) {
  const a = row || (await db.get(table, { id: 'eq.' + id, select: 'file_name,mime,data,path' }))[0];
  if (!a) throw new Error(tr('المرفق غير موجود'));
  if (a.data) { const bin = atob(a.data), u = new Uint8Array(bin.length); for (let i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i); return { name: a.file_name, mime: a.mime, u }; }
  if (!a.path) throw new Error(tr('المرفق غير موجود'));
  const l = await fnCall('files', { action: 'url', table, id });
  const r = await fetch(l.url).catch(() => null); if (!r || !r.ok) throw new Error(tr('تعذّر تحميل المرفق، حاول مرة أخرى'));
  return { name: a.file_name, mime: a.mime, u: new Uint8Array(await r.arrayBuffer()) };
}
let zatcaTimer = null;
function zatcaKick() {
  clearTimeout(zatcaTimer);
  zatcaTimer = setTimeout(() => { if (DEMO || !S.session || !S.cid) return;   // the public demo saves nothing and has no server (speed review: a CSP error on every open)
    fetch(CFG.url + '/functions/v1/zatca', { method: 'POST', keepalive: true, headers: { apikey: CFG.key, Authorization: 'Bearer ' + S.session.access_token, 'Content-Type': 'application/json' },
      body: JSON.stringify({ action: 'process', company: S.cid }) }).catch(() => {}); }, 1500);
}
const authApi = {
  // 0359: every call the sign-in service may ask a robot check for (sign-in, sign-up, recovery) goes through post(): with a site key configured
  // it carries a fresh single-use token (captcha.js); without one the request is exactly what it always was
  async post(path, body) { const t = await capToken(); if (t) body.gotrue_meta_security = { captcha_token: t };
    const r = await fetch(CFG.url + '/auth/v1/' + path, { method: 'POST', headers: { apikey: CFG.key, 'Content-Type': 'application/json' }, body: JSON.stringify(body) }).catch(e => { throw new ApiError(arMsg(e.message), 0); });
    return [r, await r.json().catch(() => ({}))]; },
  // the wrong password, and nothing else a 400 may mean (a robot check not passed, an e-mail not confirmed)
  wrongPw: (r, j) => r.status === 400 && (j.error_code === 'invalid_credentials' || /invalid login credentials/i.test(j.msg || j.error_description || j.message || '')),
  async signIn(email, password) { const [r, j] = await authApi.post('token?grant_type=password', { email, password });
    if (!r.ok) { if (authApi.wrongPw(r, j) && typeof db !== 'undefined') db.rpc('login_fail_note', { p_email: email }).catch(() => {}); throw new ApiError(authMsg(j), r.status); } setSession(j); },   // 0332: failed attempts in the company's sign-in log
  async checkPassword(email, password) { const [r, j] = await authApi.post('token?grant_type=password', { email, password }); if (r.ok) return true; if (authApi.wrongPw(r, j)) return false; throw new ApiError(authMsg(j), r.status); },
  async signUp(email, password) { const [r, j] = await authApi.post('signup', { email, password }); if (!r.ok) throw new ApiError(authMsg(j), r.status); if (j.access_token) { setSession(j); return true; } authPending(); return false; },
  async recover(email) { authPending(); const [r, j] = await authApi.post('recover?redirect_to=' + encodeURIComponent(location.origin + location.pathname), { email }); if (!r.ok) throw new ApiError(authMsg(j), r.status); },
  async setPassword(password) { await api('/auth/v1/user', { method: 'PUT', body: { password } }); },
  // HR creates a staff account without touching its own session
  async createStaff(email, password) { const [r, j] = await authApi.post('signup', { email, password }); if (!r.ok && !/already registered|already exists/i.test(j.msg || j.message || '')) throw new ApiError(authMsg(j), r.status); return { confirmed: !!j.access_token, existed: !r.ok, token: j.access_token || null }; },
  async signOut() { try { await api('/auth/v1/logout', { method: 'POST', retry: false }); } catch (e) {} setSession(null); LS.set('waad.cid', null); S.cid = null; LS.set('waad.offctx', null);
    if (typeof offPackPut === 'function') { offPackPut('visits', null); offPackPut('trips', null); }   // 0356: customers and prices kept for the field
    try { Object.keys(localStorage).filter(k => k.startsWith('waad.docdraft.')).forEach(k => localStorage.removeItem(k)); } catch (e) { /* no storage */ } },   // unposted invoices never stay for the next person
};

/* ===== helpers ===== */
const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => tblBind([...r.querySelectorAll(s)], s, r);
const NOTANWEEN = /[\u064B-\u064D]/g;
// a name from the company's data (a customer, a supplier, an item, an employee): shown as written, never run through the dictionary
// (the 2026-12-14 trial: «شركة الأفق للتجارة» became «地平线贸易公司»); the English name, if the record has one, on an English screen
const escN = (ar, en) => `<span data-nt>${esc((LANG === 'en' && en) || ar)}</span>`;
// CSV text cells: a value a spreadsheet would read as a formula (= + - @ tab CR first) gets a leading apostrophe (WAD-31);
// numbers, and plain signed numbers such as "+966 50 123 4567" or "-12.50", stay exactly as they are
const csvSafe = v => { if (typeof v === 'number') return v; const t = xClean(String(v == null ? '' : v)); return /^[=+\-@\t\r]/.test(t) && !/^[+-]?\d[\d .,]*$/.test(t) ? "'" + t : t; };
const esc = v => String(v == null ? '' : v).replace(NOTANWEEN, '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
// amounts carry the Saudi riyal sign (U+20C1, SAMA guidelines: left of the number with a space, left of a minus sign) inside an LTR isolate;
// moneyN is the number alone (inputs, calculations)
const moneyN = v => (v == null || v === '' ? '—' : (Math.abs(+v) < 0.005 ? 0 : Number(v)).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 }));
const curSign = () => { const c = typeof S !== 'undefined' && S.company && S.company.book_currency; return c && c !== 'SAR' ? c + '\u00A0' : '\u20C1\u00A0'; };   // 0229: a group company keeping its books in another currency
// 0376: in a message that leaves Waad the riyal is a word: most phones have no glyph yet for the new sign (an empty box)
const sarWords = s => { const t = String(s == null ? '' : s), w = /[\u0621-\u064a]/.test(t) ? 'ريال' : tr('ريال');   // the message's own language, not the screen's
  return t.replace(/\u2066?\u20C1[\u00A0 ]?(-?[\d,.]*\d)\u2069?/g, (m, n) => n + ' ' + w).replace(/\u20C1/g, w); };
// a big amount in short on the dashboards: 12.4 مليون / 729 ألف (12.4M / 729K in the other languages); below 100,000 it stays whole
const moneyS = v => { const a = Math.abs(+v || 0); if (v == null || v === '' || a < 1e5) return money(v);
  const m = a >= 999500, x = m ? (v / 1e6).toLocaleString('en-US', { minimumFractionDigits: 1, maximumFractionDigits: 1 }) : String(Math.round(v / 1e3));
  return LANG === 'ar' ? '\u2067\u2066' + x + '\u2069 ' + (m ? 'مليون' : 'ألف') + '\u00A0' + curSign().trim() + '\u2069' : '\u2066' + curSign() + x + (m ? 'M' : 'K') + '\u2069'; };
const money = v => (v == null || v === '' ? '—' : '\u2066' + curSign() + moneyN(v) + '\u2069');
const n0 = v => Number(v || 0);
// half away from zero on the decimal value, as the database rounds (review 2026-12-15: 16.675 gave 16.67 here and 16.68 in the books)
const r2 = v => { const n = n0(v), a = Math.abs(n), c = Number((Number(a.toPrecision(12)) * 100).toPrecision(12)); return Math.sign(n) * Math.round(c) / 100 || 0; };
// 0366: a moment as the database sends it («2026-12-26T01:48:00+00:00») in Riyadh time, «YYYY-MM-DD HH:MM». The offset depends on the
// database's own setting, so the text is never cut as it came; a day, or a time written without an offset (a meeting's hour), stays as it is
const saT = v => { const s = v == null ? '' : v instanceof Date ? v.toISOString() : String(v), m = s.match(/^(\d{4}-\d\d-\d\d)[T ](\d\d:\d\d(?::\d\d)?)(?:\.\d+)?\s?(Z|[+-]\d\d)(?::?(\d\d))?$/i);
  if (!m) return s.slice(0, 16).replace('T', ' ');
  const t = Date.parse(m[1] + 'T' + m[2] + (/z/i.test(m[3]) ? 'Z' : m[3] + ':' + (m[4] || '00'))); return isNaN(t) ? s.slice(0, 16).replace('T', ' ') : new Date(t + 3 * 3600e3).toISOString().slice(0, 16).replace('T', ' '); };
const today = () => new Date(Date.now() + 3 * 3600e3).toISOString().slice(0, 10);   // Riyadh (UTC+3, no DST), like the database
// somebody whose last day is still to come is at work like the others, and can be chosen (0369)
const onJob = e => !e.end_date || e.end_date >= today();
const atWork = e => onJob(e) && !(e.hire_date > today());   // 0379: the database's at_work: whoever starts later is on file, not counted
const firstOfMonth = () => today().slice(0, 8) + '01';
// a number with its word in correct Arabic (1 / 2 / 3–10 / 11+); in English the plain plural
const AR_PL = { 'يوم': ['يوم واحد', 'يومين', 'أيام', 'يوما', 'day', 'days'], 'ساعة': ['ساعة واحدة', 'ساعتين', 'ساعات', 'ساعة', 'hour', 'hours'],
  'دقيقة': ['دقيقة واحدة', 'دقيقتين', 'دقائق', 'دقيقة', 'minute', 'minutes'], 'موظف': ['موظف واحد', 'موظفين', 'موظفين', 'موظفا', 'employee', 'employees'],
  'شهر': ['شهر واحد', 'شهرين', 'أشهر', 'شهرا', 'month', 'months'], 'تذكرة': ['تذكرة واحدة', 'تذكرتين', 'تذاكر', 'تذكرة', 'ticket', 'tickets'], 'قرار': ['قرار واحد', 'قرارين', 'قرارات', 'قرارا', 'resolution', 'resolutions'],
  'طلب': ['طلب واحد', 'طلبين', 'طلبات', 'طلبا', 'request', 'requests'], 'منشور': ['منشور واحد', 'منشورين', 'منشورات', 'منشورا', 'post', 'posts'] };
// «3 of 11»: in Arabic one word serves a start and a share; the other languages need the second
const trOf = () => LANG === 'en' ? tr('من أصل') : 'من';
const arCount = (n, u) => { const f = AR_PL[u]; n = +n || 0; if (!f) return n + ' ' + tr(u);
  if (LANG === 'en') return n + ' ' + xT(n === 1 ? u : f[3], n === 1 ? f[4] : f[5]);   // a worker's language: its word for the unit
  return n === 0 ? '0 ' + u : n === 1 ? f[0] : n === 2 ? f[1] : n >= 3 && n <= 10 ? n + ' ' + f[2] : n + ' ' + f[3]; };
// the Hijri date (Umm al-Qura, the calendar the browser carries) beside the Gregorian one when the company chose it (0303 print settings)
const HIJ = new Map();
function hijriNum(d) { d = String(d || '').slice(0, 10); if (!/^\d{4}-\d{2}-\d{2}$/.test(d)) return ''; if (HIJ.has(d)) return HIJ.get(d);
  let v = ''; try { const p = {}; new Intl.DateTimeFormat('en-u-ca-islamic-umalqura-nu-latn', { timeZone: 'UTC', year: 'numeric', month: '2-digit', day: '2-digit' }).formatToParts(new Date(d + 'T12:00:00Z')).forEach(x => p[x.type] = x.value);
    v = p.year && p.month && p.day ? `${String(p.year).replace(/\D/g, '')}/${p.month}/${p.day}${LANG === 'en' ? ' AH' : 'هـ'}` : ''; } catch (e) { v = ''; }
  HIJ.set(d, v); return v; }
const hijriOn = () => !!(typeof S !== 'undefined' && S.company && S.company.print_prefs && S.company.print_prefs.hijri);
const fdate = d0 => { if (!d0) return '—'; const d = saT(d0).slice(0, 10); return hijriOn() && /^\d{4}-\d{2}-\d{2}/.test(d) ? d + ' · ' + hijriNum(d) : d; };
const ROLES = { owner: 'المالك / المدير العام', admin: 'مدير النظام', hr: 'الموارد البشرية', finance: 'المدير المالي', accountant: 'محاسب', storekeeper: 'أمين مستودع', manager: 'مدير قسم', employee: 'موظف', itadmin: 'مدير التقنية' };
const STEP = { m: 'المدير المباشر', n: 'مدير المدير المباشر', u: 'شخص محدد', b: 'مسؤول المشتريات', p: 'الموارد البشرية', h: 'مدير الموارد البشرية', f: 'المالية', g: 'المدير العام' };
const EOS_REASONS = { resign: 'استقالة العامل (م85)', agree: 'اتفاق الطرفين (م74/1)', expiry: 'انتهاء العقد محدد المدة (م74/2)', employer: 'إنهاء من صاحب العمل لسبب مشروع (م75)', noreason: 'إنهاء دون سبب مشروع (م77)', art81: 'ترك العمل مع بقاء الحقوق (م81)', resignw: 'استقالة العاملة للزواج أو الولادة (م87)', resignfm: 'ترك العمل لقوة قاهرة (م87)', force: 'القوة القاهرة (م74)', ret: 'بلوغ سن التقاعد (م74)', disab: 'العجز الكلي (م74)', death: 'الوفاة (م74)', art80: 'فسخ بدون مكافأة (م80)', probation: 'إنهاء خلال فترة التجربة (م54)', closure: 'إغلاق المنشأة نهائيا (م74/6)', activity: 'إنهاء النشاط الذي يعمل فيه (م74/7)' };
const endWhy = r => EOS_REASONS[r] || (r === 'transfer' ? 'نقل إلى شركة أخرى في المجموعة' : r);   // a code in words, a typed reason as it is
const KIND = { leave: 'إجازة', permit: 'استئذان', cert: 'تعريف بالراتب', advance: 'سلفة', resign: 'استقالة', settle: 'مخالصة', expense: 'مطالبة مصروفات', update: 'تحديث بيانات', punch: 'نسيان بصمة', ticket: 'تذكرة سفر', visa: 'تأشيرة خروج وعودة', purchase: 'طلب شراء', trip: 'رحلة عمل (انتداب)', overtime: 'عمل إضافي', remote: 'عمل عن بعد', move: 'نقل أو ترقية', custom: 'طلب' };
const STATUS = { pending: ['بانتظار', 'wait'], returned: ['أُعيد للتعديل', 'wait'], approved: ['معتمد', 'ok'], rejected: ['مرفوض', 'bad'], cancelled: ['ملغى', ''], draft: ['مسودة', 'wait'], paid: ['مصروف', 'ok'], posted: ['مرحّلة', 'ok'], void: ['ملغاة', 'bad'] };
const badge = s => { const [t, c] = STATUS[s] || [s, '']; return `<span class="badge ${c}">${esc(t)}</span>`; };
const has = (...roles) => roles.some(r => (S.roles || new Set([S.role])).has(r));
// 0193 (owner's decision, 2026-12-03): each department sees its own sections. Owner/admin: everything. HR: the HR perms. Finance: every
// perm outside HR (sales/purchasing/stock records feed the books: invoices, bills, payments, stock value) + the payroll it signs.
// The menu goes further: finance's menu shows finance, not the sales/purchasing/stock departments (navCan).
const FIN_ALL = ['owner', 'admin'];
const permMod = p => ['sales', 'mkt', 'price'].includes(p) ? 'sales' : p === 'purch' ? 'purch' : ['stock', 'stockadj', 'items'].includes(p) ? 'stock' : (p === 'payroll' || String(p).startsWith('hr_')) ? 'hr' : p === 'proj' ? 'proj' : 'finance';
const deptCan = p => (has('hr') && permMod(p) === 'hr') || (has('finance') && (permMod(p) !== 'hr' || ['payroll', 'hr_pay'].includes(p)));
const can = p => has(...FIN_ALL) || deptCan(p) || S.perms.has(p);
const navCan = p => has(...FIN_ALL) || S.perms.has(p) || (has('hr') && permMod(p) === 'hr') || (has('finance') && permMod(p) === 'finance');   // a department's own menu
// the job shown beside the company's name: an accountant role narrowed to one department is named after it (0368: a sales representative read «محاسب»)
const roleLabel = () => { if (S.view) return 'اطلاع فقط'; const p = S.perms, one = S.role === 'accountant' && p && p.size && !['je', 'ledger', 'reports', 'coa'].some(x => p.has(x));
  return one && p.has('sales') ? 'المبيعات' : one && p.has('purch') ? 'المشتريات' : one && p.has('mkt') ? 'التسويق' : ROLES[S.role] || S.role; };
const isFin = () => has(...FIN_ALL, 'finance', 'accountant', 'storekeeper') || (S.perms && [...S.perms].some(p => !p.startsWith('hr_')));
// an HR-section permission HR gave this job or person (0112); HR, the owner, the admin and the finance manager have them all
// delegated «do» permissions (0214): correct attendance, prepare the payroll
const attEditor = () => isHR() || hrCan('hr_att_edit');
const payPrep = () => isHR() || hrCan('hr_pay_prep');
const hrCan = p => has('owner', 'admin', 'hr') || (has('finance') && ['hr_pay', 'payroll'].includes(p)) || !!(S.perms && S.perms.has(p));   // finance shares only the payroll (0193)
const hrAny = () => !!(S.perms && [...S.perms].some(p => p.startsWith('hr_')));
const isHR = () => has('owner', 'admin', 'hr');

function toast(m) { const t = $('#toast'); t.textContent = String(m == null ? '' : m).replace(NOTANWEEN, ''); t.hidden = false; clearTimeout(toast.t); toast.t = setTimeout(() => t.hidden = true, 3200); }
// a server message naming a permission by its code («reports») names it in words (FPERMS, hr.js), as the permissions page does
const errWords = m => String(m).replace(/«([a-z_]+)»/g, (x, k) => (typeof FPERMS !== 'undefined' && FPERMS[k] ? '«' + FPERMS[k] + '»' : x));
function showErr(where, e) { const box = typeof where === 'string' ? $(where) : where; const m = errWords(e && e.message ? e.message : String(e)); if (box) { box.innerHTML = `<div class="err" role="alert">${esc(m)}</div>`; try { box.scrollIntoView({ block: 'nearest', behavior: 'smooth' }); } catch (x) {} } else toast(m); }
// a group of radio buttons gives the chosen one's value, or '' when none is chosen (the security review WAD-02: every radio overwrote
// the one before, so a 1–5 rating always read 5, chosen or not)
function formData(f) { const o = {}; for (const el of f.elements) { if (!el.name) continue; if (el.type === 'checkbox') o[el.name] = el.checked;
  else if (el.type === 'radio') { if (el.checked) o[el.name] = el.value; else if (!(el.name in o)) o[el.name] = ''; } else o[el.name] = el.value.trim(); } return o; }
const blank = v => v === '' || v == null ? null : v;
const snSplit = v => [...new Set(String(v || '').split(/[\n,;،]+/).map(x => x.trim()).filter(Boolean))];
async function busy(btn, fn) { if (btn) { btn.disabled = true; } try { return await fn(); } finally { if (btn) btn.disabled = false; } }
// cards: on a phone each row becomes a card with the column names as labels (no sideways scrolling)
// long lists (review 2026-12-15, 5,000 employees: 65,906 elements and a 6 s freeze on a phone): past TBL_AT rows only the first TBL_PAGE
// are drawn, with «عرض المزيد» / «عرض الكل» and a search over every row (rows keep their own index, so bindRows still finds them);
// sticky: the first column stays in view while a wide table scrolls sideways (the payroll run on a phone)
const TBL_AT = 300, TBL_PAGE = 200, TBLS = new Map(); let TBL_N = 0;
// 0342: a long table's rows live in TBLS; only tables no longer on the page are forgotten (the oldest first), so an export or a
// printout of a table still shown never falls back to the 200 rows drawn
function tblPrune(keep) { for (const k of [...TBLS.keys()]) { if (TBLS.size <= 40) return; if (k !== keep && !document.querySelector(`[data-tm="${k}"]`)) TBLS.delete(k); }
  while (TBLS.size > 400) TBLS.delete(TBLS.keys().next().value); }
// 0370: a screen gives its buttons, ticks and boxes their action once, `$$('[data-x]', page).forEach(b => b.onclick = …)`; rows of a long table drawn
// later (more, all, a search) had none. The list remembers such a binding for the tables it covered and tblDraw gives it to the new rows. Only a
// function that sets a handler is remembered, so a loop that saves or counts never runs again by itself
const TBL_BINDS = /\.on(?:click|change|input|keydown|keyup|blur|focus|submit)\s*=[^=]|\.addEventListener\(/;
function tblBind(a, s, r) {
  if (typeof TBLS === 'undefined' || !TBLS.size || !r || !r.querySelectorAll) return a;
  const ws = [...(r.matches && r.matches('[data-tm]') ? [r] : []), ...r.querySelectorAll('[data-tm]')]; if (!ws.length) return a;
  Object.defineProperty(a, 'forEach', { value: fn => { Array.prototype.forEach.call(a, fn); const src = String(fn); if (!TBL_BINDS.test(src)) return;
    for (const w of ws) { const t = TBLS.get(w.dataset.tm); if (!t) continue; (t.binds = t.binds || new Map()).set(s + '\n' + src, [s, fn]); } } });
  return a;
}
// a figure cell reads left to right; one that holds an Arabic word beside its number («3 أيام») keeps the page's direction, or the two change places
const numCls = h => (/[\u0621-\u064a]/.test(String(h).replace(/<[^>]*>/g, '')) ? 'r' : 'r num');
const tblRow = (t, i) => `<tr${t.onRow ? ` class="click" data-row="${i}"` : ''}>${t.cols.map(c => { const h = c.h ? c.h(t.rows[i]) : esc((/^(title|subject|body|description|resolution)$/.test(c.k) ? uT : uN)(t.rows[i][c.k])); return `<td class="${c.r ? numCls(h) : ''}"${t.cards && c.t ? ` data-l="${esc(tr(c.t))}"` : ''}>${h}</td>`; }).join('')}</tr>`;
function tbl(cols, rows, { empty = 'لا توجد بيانات', onRow, foot, cards, sticky, page = true, search = true } = {}) {
  if (!rows || !rows.length) return `<div class="tw"><div class="empty"><svg class="eico" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 7h16v12H4zM4 7l2-3h12l2 3M9 12h6"/></svg><div>${esc(empty)}</div></div></div>`;
  const t = { cols, rows, onRow, cards, idx: rows.map((_, i) => i), shown: rows.length }, paged = page && rows.length > TBL_AT;
  let id = '';
  if (paged) { id = 't' + (++TBL_N); t.shown = TBL_PAGE; t.search = search; TBLS.set(id, t); if (TBLS.size > 40) tblPrune(id); }
  return (paged && search ? tblTop(id) : '') + `<div class="tw${cards ? ' tcards' : ''}${sticky ? ' tstick' : ''}"${paged ? ` data-tm="${id}"` : ''}><table><thead><tr>${cols.map(c => `<th class="${c.r ? 'r' : ''}">${esc(c.t)}</th>`).join('')}</tr></thead><tbody>${t.idx.slice(0, t.shown).map(i => tblRow(t, i)).join('')}</tbody>${foot ? `<tfoot><tr>${foot}</tr></tfoot>` : ''}</table></div>${paged ? tblBar(id) : ''}`;
}
// 0370: the search stands above the list, where it is seen; it was under the first 200 rows
const tblTop = id => `<div class="tmbar tmtop row"><input type="search" class="lsq" data-tmq="${id}" placeholder="${esc(tr('بحث في كل الصفوف'))}" aria-label="${esc(tr('بحث في كل الصفوف'))}" autocomplete="off"></div>`;
const tblBar = id => { const t = TBLS.get(id), n = t.idx.length, k = Math.min(t.shown, n);
  return `<div class="tmbar row" data-tmb="${id}">
    <span class="small muted">${esc(tr('المعروض'))} <span class="num">${k.toLocaleString('en')}</span> ${esc(trOf())} <span class="num">${n.toLocaleString('en')}</span>${n < t.rows.length ? ' · ' + esc(tr('مطابقة للبحث من')) + ` <span class="num">${t.rows.length.toLocaleString('en')}</span>` : ''}${n < t.rows.length && document.querySelector(`.tw[data-tm="${id}"] tfoot`) ? ' · ' + esc(tr('المجموع لكل الصفوف')) : ''}</span>
    ${k < n ? `<button type="button" class="btn sm" data-tmore="${id}">${esc(tr('عرض المزيد'))}</button><button type="button" class="btn sm" data-tmall="${id}">${esc(tr('عرض الكل'))}</button>` : ''}${typeof exportMenu === 'function' ? `<button type="button" class="btn sm" data-tmx="${id}">${esc(tr('تصدير كل الصفوف'))}</button>` : ''}</div>`; };
// draw the rows of a paged table again (more, all, or a search), then the row clicks bindRows gave it
// 0340 (strict CSP, no inline handlers): a link or box marked data-stop inside a clickable row does not open the row
const rowSkip = ev => !!(ev && ev.target && ev.target.closest && ev.target.closest('[data-stop]'));
// what inline onclick / onerror / onsubmit handlers did, now as data- attributes: data-go="#/…", data-ia="boot|back|sel|dlgx",
// img data-rmerr, form data-nosub (the page's CSP allows no inline handler: an injected one does not run either)
document.addEventListener('click', e => { const t = e.target.closest && e.target.closest('[data-go],[data-ia]'); if (!t) return;
  if (t.dataset.go) { if (t.dataset.go[0] === '#') { e.preventDefault(); location.hash = t.dataset.go; } return; }   // the sign-in screen's data-go="in|up|staff" is its own
  const a = t.dataset.ia;
  if (a === 'boot') boot(); else if (a === 'back') { e.preventDefault(); if (history.length > 1) history.back(); else location.hash = '#/home'; }
  else if (a === 'sel' && t.select) t.select(); else if (a === 'dlgx') { const d = document.getElementById('dlg'); if (d && d.open) d.close(); } });
document.addEventListener('error', e => { const t = e.target; if (t && t.tagName === 'IMG' && t.hasAttribute('data-rmerr')) t.remove(); }, true);
document.addEventListener('submit', e => { if (e.target && e.target.matches && e.target.matches('form[data-nosub]')) e.preventDefault(); }, true);
function tblDraw(id, from) {
  const t = TBLS.get(id), tw = document.querySelector(`.tw[data-tm="${id}"]`); if (!t || !tw) return;
  const tb = $('tbody', tw);
  // 0370: what was ticked or typed in a row stays when the rows are drawn again, and a ticked row stays on the list while another is searched for
  const boxes = tr => [...tr.querySelectorAll('input,select,textarea')], dr = t.drawn || (t.drawn = [...tb.children].map((_, j) => j));
  if (!from) { t.keep = t.keep || new Map(); [...tb.children].forEach((tr, j) => { const st = boxes(tr).map(x => x.type === 'checkbox' || x.type === 'radio' ? (x.checked !== x.defaultChecked ? { c: x.checked } : null) : x.tagName !== 'SELECT' && x.value !== x.defaultValue ? { v: x.value } : null);
      if (st.some(Boolean)) t.keep.set(dr[j], st); else t.keep.delete(dr[j]); });
    const pin = [...t.keep].filter(([i, st]) => st.some(x => x && x.c) && !t.idx.includes(i)).map(x => x[0]); if (pin.length) t.idx = pin.concat(t.idx); t.drawn = []; }
  const list = t.idx.slice(from, t.shown);
  // in steps, so a phone stays responsive while a few thousand rows are drawn
  const step = a => { if (!tw.isConnected) return; const had = tb.children.length; tb.insertAdjacentHTML('beforeend', list.slice(a, a + TBL_PAGE).map(i => tblRow(t, i)).join(''));
    t.drawn.push(...list.slice(a, a + TBL_PAGE));
    if (t.keep && t.keep.size) [...tb.children].slice(had).forEach((tr, j) => { const st = t.keep.get(list[a + j]); if (st) boxes(tr).forEach((x, k) => { if (st[k]) { if ('c' in st[k]) x.checked = st[k].c; else x.value = st[k].v; } }); });
    if (t.binds) { const fresh = new Map([...tb.children].slice(had).map((r, j) => [r, list[a + j]]));   // the index is the row's own in the whole list
      t.binds.forEach(([s, fn]) => tb.querySelectorAll(s).forEach(el => { const i = fresh.get(el.closest('tbody > tr')); if (i != null) fn(el, i, []); })); }
    if (t.fn) $$('tr[data-row]', tb).forEach(r => { if (!r.onclick) r.onclick = ev => { if (!rowSkip(ev)) t.fn(t.rows[+r.dataset.row]); }; });
    if (a + TBL_PAGE < list.length) setTimeout(() => step(a + TBL_PAGE), 0); };
  if (!from) tb.innerHTML = '';
  const tl = tb.closest('table'); if (t.idx.length < t.rows.length) tl.dataset.lfq = JSON.stringify([t.q || '', t.idx.length, t.rows.length]); else delete tl.dataset.lfq;   // paper and files say that only the search's rows are there
  step(0);
  const bar = document.querySelector(`[data-tmb="${id}"]`); if (bar) bar.outerHTML = tblBar(id);
}
document.addEventListener('click', e => { const b = e.target.closest && e.target.closest('[data-tmore],[data-tmall]'); if (!b) return;
  const id = b.dataset.tmore || b.dataset.tmall, t = TBLS.get(id); if (!t) return; const from = Math.min(t.shown, t.idx.length);
  t.shown = b.dataset.tmall ? t.idx.length : t.shown + TBL_PAGE * 2; tblDraw(id, from); });
document.addEventListener('input', e => { const id = e.target.dataset && e.target.dataset.tmq, t = id && TBLS.get(id); if (!t) return;
  clearTimeout(t.qt); t.qt = setTimeout(() => { const v = arWords(e.target.value); t.q = e.target.value;
    if (v.length && !t.txt) t.txt = t.rows.map(r => t.cols.map(c => String(c.h ? c.h(r) : r[c.k] == null ? '' : r[c.k]).replace(/<[^>]*>/g, ' ')).join(' ')).map(lfKey);
    t.idx = v.length ? t.rows.map((_, i) => i).filter(i => arHas(t.txt[i], v)) : t.rows.map((_, i) => i); t.shown = TBL_PAGE; tblDraw(id, 0); }, 250); });
function bindRows(root, rows, fn) { $$('tr[data-row]', root).forEach(tr => tr.onclick = ev => { if (!rowSkip(ev)) fn(rows[+tr.dataset.row]); });
  if (root) [...(root.matches && root.matches('[data-tm]') ? [root] : []), ...$$('[data-tm]', root)].forEach(w => { const t = TBLS.get(w.dataset.tm); if (t && t.rows === rows) t.fn = fn; }); }
// a link that names one record (#/it?id=…, the search uses them) opens it once; the address then goes back to the list
function openById(rows, fn) {
  const [h, qs] = location.hash.split('?'), q = new URLSearchParams(qs || ''), r = q.get('id') && rows.find(x => x.id === q.get('id')); if (!r) return;
  q.delete('id'); history.replaceState(null, '', h + (q.toString() ? '?' + q : '')); setTimeout(() => fn(r), 0);
}
// 0371 (data loss): a form's list holds what its reader may see. When the saved person, customer or document was not in it, the list stood on its
// first line and saving wrote that: the employee of a legal case was emptied without a word. Every option of a list now carries the saved
// value it did not match (a short number in SAVED_W), and a list where nothing matched gets that value as a line of its own, chosen.
// none(saved, text) = the empty first line, for a list that may arrive with nothing in it.
const SAVED_W = [], SAVED_N = new Map(), UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const savedMark = v => { if (typeof v !== 'string' || !UUID_RE.test(v)) return ''; if (!SAVED_N.has(v)) { SAVED_N.set(v, SAVED_W.length); SAVED_W.push(v); } return ` data-savedw="${SAVED_N.get(v)}"`; };
const opt = (v, t, sel) => `<option value="${esc(v)}"${String(sel) === String(v) ? ' selected' : savedMark(sel)}>${esc(t)}</option>`;
const none = (sel, t = '—') => `<option value=""${savedMark(sel)}>${esc(t)}</option>`;
function keepSaved(root) {
  const seen = new Set(); root.querySelectorAll('option[data-savedw]').forEach(o => { const s = o.closest('select'); if (s) seen.add(s); });
  seen.forEach(s => { const os = [...s.options], w = os.find(o => o.dataset.savedw); if (!w) return; const v = SAVED_W[+w.dataset.savedw]; os.forEach(o => o.removeAttribute("data-savedw"));
    if (s.multiple || os.some(o => o.hasAttribute('selected') || o.value === v)) return;
    const n = savedName(v), o = new Option(n || tr('المحفوظ حاليا (خارج قائمتك)'), v, true, true); o.dataset.saved = '1'; if (n) o.dataset.nt = ''; else if (typeof namesOf === 'function') namesOf([v]).then(() => { const t = savedName(v); if (t && o.isConnected) { o.dataset.nt = ''; o.textContent = t; } }).catch(() => {}); const moved = s.selectedIndex > 0; const at = s.value; s.add(o, os.length && os[0].value === '' ? 1 : 0); if (moved) s.value = at; });
}
// whose name it is, when some list of names already on hand has it
const savedName = v => { const e = (cache.emps || []).find(x => x.id === v) || (cache.names || []).find(x => x.id === v || x.user_id === v); return e ? (LANG === 'en' && e.full_name_en) || uT(e.full_name) : ''; };
new MutationObserver(ms => { for (const m of ms) for (const n of m.addedNodes) { if (n.nodeType !== 1 || !n.isConnected) continue;
  if (n.tagName === 'OPTION' ? n.dataset.savedw : n.querySelector('option[data-savedw]')) keepSaved(n.closest('select') ? n.closest('select').parentNode : n);
  if (S.cid && !ADMIN && !DEMO && waadReadyOk && n.closest('#page') && (n.tagName === 'A' || n.querySelector('a[href^="#/"]'))) deadLinks(n.tagName === 'A' ? n.parentNode : n); } }).observe(document.documentElement, { childList: true, subtree: true });
// a date inside Arabic words came out back to front («02-01-2027» for 2027-01-02): each one is kept in its own left-to-right run, on the screen and on paper
const DATE_RUN = /(^|[^\d\u2066-])(\d{4}-\d\d(?:-\d\d)?(?:[ T]\d\d:\d\d(?::\d\d)?)?|\d{2,}(?:\.\d+)? \/ \d+(?:\.\d+)?)(?![\d-])/g;
function dateRuns(root) {
  const one = n => { const t = n.data; if (t.length < 7 || !/\d{4}-\d\d|\d \/ \d/.test(t)) return;
    const p = n.parentNode; if (!p || /^(SCRIPT|STYLE|TEXTAREA|OPTION|TITLE|CODE|PRE)$/.test(p.nodeName) || p.isContentEditable || /^T[DH]$/.test(p.nodeName) && /^\s*[\d-]+\s*$/.test(t)) return; const v = t.replace(DATE_RUN, '$1\u2066$2\u2069'); if (v !== t) n.data = v; };
  if (root.nodeType === 3) return one(root); if (root.nodeType !== 1 && root.nodeType !== 11) return;
  const w = document.createTreeWalker(root, 4), all = []; let n; while (n = w.nextNode()) all.push(n); all.forEach(one);
}
new MutationObserver(ms => { if (document.documentElement.dir !== 'rtl') return; for (const m of ms) for (const n of m.addedNodes) if (n.isConnected) dateRuns(n); }).observe(document.documentElement, { childList: true, subtree: true });
// a field: its label is tied to its control (for / id), so screen readers announce what each input is (WCAG 1.3.1, 4.1.2)
let FIELD_N = 0;
const field = (label, input, cls = '') => { input = String(input); let id = (input.match(/<(?:input|select|textarea)\b[^>]*\sid="([^"]+)"/) || [])[1];
  if (!id && /<(?:input|select|textarea)\b/.test(input)) { id = 'fld' + (++FIELD_N); input = input.replace(/<(input|select|textarea)\b/, m => m + ` id="${id}"`); }
  return `<div class="${cls}"><label${id ? ` for="${id}"` : ''}>${esc(label)}${/\srequired(?=[\s>="])/.test(input) ? ' <span class="req" aria-hidden="true">*</span>' : ''}</label>${input}</div>`; };
const inp = (name, v = '', extra = '') => `<input name="${name}" value="${esc(v == null ? '' : v)}" ${extra}>`;
// password field with a show/hide eye toggle (used on login and wherever a password is typed)
const pwInput = (name, ac = 'current-password', extra = 'required') => `<div class="pwrap"><input name="${name}" type="password" autocomplete="${ac}" dir="ltr" ${extra}><button type="button" class="peye" tabindex="-1" aria-label="إظهار كلمة المرور" title="إظهار كلمة المرور"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M1 12s4-7 11-7 11 7 11 7-4 7-11 7S1 12 1 12z"/><circle cx="12" cy="12" r="3"/><line class="pe-slash" x1="4" y1="20" x2="20" y2="4"/></svg></button></div>`;
document.addEventListener('click', e => { const b = e.target.closest && e.target.closest('.peye'); if (!b) return; const i = b.parentNode.querySelector('input'); if (!i) return; const show = i.type === 'password'; i.type = show ? 'text' : 'password'; b.classList.toggle('on', show); const lbl = show ? 'إخفاء كلمة المرور' : 'إظهار كلمة المرور'; b.setAttribute('aria-label', lbl); b.title = lbl; });

/* modal */
// conversations in the reader's language (0248): any element marked data-xm="<src>:<id>" (src: chat, grievance, note, ticket, it,
// visitor, law) that is not the reader's own (data-mine) is translated once on the server («translate» function) and shown with
// «مترجم آليا · عرض الأصل». Run after a page or a dialog is drawn (route, modal) and by screens that redraw themselves.
const MSG_TR = {};
async function msgTr(root) {
  if (!root || !root.querySelectorAll || !S.company || S.company.chat_translate === false || !S.session) return;
  const lang = XL || LANG, els = [...root.querySelectorAll('[data-xm]:not([data-mine]):not([data-xmd])')]; if (!els.length) return;
  const by = {}; els.forEach(e => { const [src, id] = e.dataset.xm.split(':'); if (src && id) (by[src] = by[src] || new Set()).add(id); });
  for (const [src, set] of Object.entries(by)) {
    const need = [...set].filter(id => !MSG_TR[src + ':' + lang + ':' + id]).slice(-50);
    if (!need.length) continue;
    try { const r = await fnCall('translate', { src, ids: need, lang }); if (r.off) { S.company.chat_translate = false; return; }
      Object.entries(r.tr || {}).forEach(([id, v]) => { MSG_TR[src + ':' + lang + ':' + id] = v; }); } catch (e) { /* shown as written */ }
  }
  els.forEach(el => { const [src, id] = el.dataset.xm.split(':'), v = MSG_TR[src + ':' + lang + ':' + id]; if (!v || v.same || el.dataset.xmd || !el.isConnected) return;
    const orig = el.textContent; el.dataset.xmd = '1'; el.textContent = v.t; el.dir = 'auto';
    const n = document.createElement('div'); n.className = 'small muted'; n.innerHTML = `${esc(tr('مترجم آليا'))} · <a href="#" role="button">${esc(tr('عرض الأصل'))}</a>`;
    n.querySelector('a').onclick = e => { e.preventDefault(); const o = el.textContent === v.t; el.textContent = o ? orig : v.t; e.target.textContent = tr(o ? 'عرض الترجمة' : 'عرض الأصل'); };
    el.after(n); });
}
function modal(title, body, { ok = 'حفظ', onOk, wide } = {}) {
  if (S.ro7 && !(S.view && viewReads(ok, title))) onOk = null;   // 0307: reading the board's or the legal team's records without writing them
  const d = $('#dlg');
  // one window serves them all: what an earlier window listened to must stop with it (the Saudization plan kept recalculating inside every later window)
  if (d._ac) d._ac.abort(); d._ac = new AbortController();
  if (!d._on) { d._on = d.addEventListener; d.addEventListener = (t, f, o) => d._on.call(d, t, f, t === 'close' || t === 'cancel' ? o : Object.assign(o && typeof o === 'object' ? { ...o } : { capture: !!o }, { signal: d._ac.signal })); }
  d.style.width = wide ? 'min(960px,calc(100vw - 32px))' : '';
  d.innerHTML = `<form method="dialog" id="mform" novalidate><div class="dh"><b>${esc(title)}</b><button type="button" class="x" aria-label="إغلاق" id="mx">×</button></div><div class="db">${body}<div id="merr"></div></div>${onOk ? `<div class="df"><button type="button" class="btn" id="mc">إلغاء</button><button class="btn ${/^(حذف|إزالة|Delete)/.test(ok) ? 'danger' : 'pri'}" id="mok">${esc(ok)}</button></div>` : ''}</form>`;
  $$('input,select,textarea', d).forEach(nameControl);
  const close = () => d.close();
  $('#mx', d).onclick = close; if ($('#mc', d)) $('#mc', d).onclick = close;
  $('#mform', d).onsubmit = async ev => { ev.preventDefault(); if (!onOk) return close(); const b = $('#mok', d); try { needNumber(d); await busy(b, () => onOk(formData($('#mform', d)), d)); close(); } catch (e) { showErr($('#merr', d), emptyPick(d, e)); } };
  d.showModal(); msgTr(d); const first = $('input:not([type=hidden]):not([type=checkbox]):not([type=radio]):not([type=date]):not([readonly]),textarea', d); if (first) first.focus();   // never a dropdown: on phones that opens it
  setTimeout(() => { markWide(d); if (typeof longSelects === 'function') longSelects(d); }, 60);
  return d;
}
// a required number left blank became 0 (a till closed with a full shortage): name it and stop. The form is novalidate, so the star alone did nothing
function needNumber(d) {
  const x = $$('input[type=number][required]', d).find(i => i.value === '' && i.offsetParent !== null && !i.disabled); if (!x) return;
  const lb = d.querySelector('label[for="' + x.id + '"]'), lab = ((lb && lb.textContent) || '').replace('*', '').trim(); x.focus();
  throw new Error(tr('اكتب') + ' «' + (lab || tr('الرقم')) + '»');
}
// a list left empty reaches the server as '' and came back as «the link is wrong»: name the list instead (and say when it has nothing to pick)
function emptyPick(d, e) {
  // a date or time left empty or half typed: «Invalid time value» from the browser → name the field in Arabic
  if (e && (e instanceof RangeError || /Invalid time value/i.test(e.message || ''))) {
    const dt = $$('input[type=date],input[type=datetime-local],input[type=time]', d).find(x => !x.value && x.offsetParent !== null);
    const lb = dt && d.querySelector('label[for="' + dt.id + '"]'), lab = ((lb && lb.textContent) || '').replace('*', '').trim();
    return new Error(lab ? tr('اكتب') + ' «' + lab + '» ' + tr('كاملا') : tr('اكتب التاريخ والوقت كاملين'));
  }
  // 0369: a refusal that names nothing («not authorised», «a value is not valid») while a needed field is still empty: name the field
  const nameOf = x => { const l = x.id && d.querySelector('label[for="' + x.id + '"]'); return ((l && l.textContent) || x.getAttribute('aria-label') || '').replace('*', '').trim(); };
  if (e && (['23514', '23502', '42501', '22007', '22008'].includes(e.code) || /^(غير مصرح|بيانات غير مكتملة|قيمة غير صالحة)/.test(e.message || ''))) {
    const em = $$('input:not([type=checkbox]):not([type=radio]):not([type=file]):not([type=search]),select,textarea', d).filter(x => !x.value.trim() && x.offsetParent !== null && !x.disabled && nameOf(x)), rq = em.filter(x => x.required || (x.tagName === 'SELECT' && /^(الموظف|العامل|الزميل)/.test(nameOf(x)))), x = rq[0];
    if (x) { x.focus(); return new Error(tr(x.tagName === 'SELECT' ? 'اختر' : 'اكتب') + ' «' + nameOf(x) + '»'); }
    // the database names its rule after the column (warehouses_code_check): say which box it is
    const bx = e.rule && $$('input,select,textarea', d).filter(i => i.name && i.value && i.offsetParent !== null && nameOf(i) && ('_' + e.rule).includes('_' + i.name + '_check')).sort((a, b) => b.name.length - a.name.length)[0];
    if (bx) { bx.focus(); return new Error(tr('قيمة غير صالحة في خانة') + ' «' + nameOf(bx) + '»: ' + bx.value.slice(0, 40)); }
    const ds = $$('input[type=date]', d).filter(i => i.value && i.offsetParent !== null), i2 = ds.findIndex((i, k) => k && i.value < ds[k - 1].value && /نهاية|إلى|ينتهي|موعد|استحقاق|الرد|end|until|due/i.test(nameOf(i) + i.name));
    if (e.code === '23514' && i2 > 0) return new Error(tr('تاريخ النهاية قبل البداية') + ': «' + nameOf(ds[i2]) + '»');
    if (em.length && e.code !== '42501' && !/^غير مصرح/.test(e.message || '')) return new Error(tr('قيمة غير صالحة أو ناقصة. الحقول الفارغة') + ': ' + em.slice(0, 4).map(k => '«' + nameOf(k) + '»').join('، '));
    return e; }
  if (!e || e.code !== '22P02') return e;
  const sel = $$('select', d).find(x => !x.value && x.offsetParent !== null); if (!sel) return e;
  const lb = d.querySelector('label[for="' + sel.id + '"]'), lab = ((lb && lb.textContent) || '').replace('*', '').trim();
  const none = ![...sel.options].some(o => o.value);
  return new Error(lab ? tr('اختر') + ' «' + lab + '»' + (none ? ' · ' + tr('القائمة فارغة: أضفه أولا من شاشته') : '') : tr('اختر قيمة لكل قائمة في النموذج'));
}
// 0245: a company not registered for VAT charges none (ZATCA tax invoicing guideline 4.1.3; VAT Law Article 44)
const vatReg = () => !!String((S.company || {}).vat_no || '').trim();
const sVat = v => vatReg() ? v : 0;
const noVatNote = () => vatReg() ? '' : `<div class="note">${esc(tr('منشأتك غير مسجلة في ضريبة القيمة المضافة: لا تُحصَّل الضريبة وتصدر فاتورة عادية. عند التسجيل أضف الرقم الضريبي في إعدادات المنشأة.'))}</div>`;
// a control without a label takes its table column's title, or the label just before it (screen readers)
function nameControl(e) {
  // an Arabic hint inside a box that is written left to right («4 أرقام» read as «أرقام 4»)
  if (LANG === 'ar' && e.placeholder && /^(ltr|auto)$/.test(e.dir) && /^[^\u200f].*[\u0621-\u064a]/.test(e.placeholder)) e.placeholder = '\u200f' + e.placeholder;
  if (!e.matches || !e.matches('input:not([type=hidden]),select,textarea') || (e.labels && e.labels.length) || e.getAttribute('aria-label') || e.getAttribute('aria-labelledby') || e.title) return;
  const td = e.closest('td'), th = td && td.closest('table') && td.closest('table').querySelectorAll('thead th')[td.cellIndex]; let t = th ? th.textContent.trim() : '';
  if (!t) { const w = e.closest('label,div'), l = w && w.querySelector('label'); t = l && (!l.control || l.control === e) ? l.textContent.trim() : ''; }
  if (!t && e.placeholder) return;
  if (!t) { const b = e.previousElementSibling, n = e.name || ''; t = b && !b.matches('input,select,textarea,button,a') && b.textContent.trim().length < 40 ? b.textContent.trim() : '';   // else the words before it, a filter's first choice, or its kind
    if (!t) t = n === 'from' ? tr('من') : n === 'to' ? tr('إلى') : e.tagName === 'SELECT' && e.options[0] && e.options[0].text.trim().length > 1 ? e.options[0].text.trim() : tr(/date|month/.test(e.type) ? 'التاريخ' : e.type === 'number' ? 'القيمة' : e.type === 'checkbox' ? 'اختيار' : 'الوصف'); }
  if (t) e.setAttribute('aria-label', t);
}
document.addEventListener('focusin', e => nameControl(e.target));
/* accessibility of what a screen draws late (WCAG 2.1: 2.1.1, 2.4.2, 2.4.6, 4.1.2): a row or a figure that opens by a click opens by Enter and by the space bar too,
   every box has its name, every screen its main heading and its own title. One pass after the screen has settled. */
const clickTag = e => e && e.matches && e.matches('tr.click,[data-row],.click') && !/^(A|BUTTON|INPUT|SELECT|TEXTAREA|SUMMARY)$/.test(e.tagName);
function a11yPass() {
  const page = $('#page'), auth = $('.auth');
  if (auth && !page) { if (!$('main,[role=main]')) auth.setAttribute('role', 'main'); const h = auth.querySelector('h1') || auth.querySelector('h2,h3'); if (h && h.tagName !== 'H1' && !h.hasAttribute('aria-level')) { h.setAttribute('role', 'heading'); h.setAttribute('aria-level', '1'); } }
  [auth, page, $('#dlg')].forEach(r => { if (!r) return; $$('input:not([type=hidden]):not([aria-label]),select:not([aria-label]),textarea:not([aria-label])', r).forEach(nameControl);
    $$('tr.click:not([tabindex]),tr[data-row]:not([tabindex]),.click:not([tabindex])', r).forEach(e => { if (!clickTag(e)) return; e.tabIndex = 0; if (e.tagName !== 'TR' && !e.hasAttribute('role')) e.setAttribute('role', 'button'); }); });
  if (!page || !S.session) return;
  let h = page.querySelector('h1'); const on = $('#nav a.on') || $('.ctabs a.on') || $(`#nav a[href="${CSS.escape((location.hash || '#/home').split(/[?]/)[0])}"]`);
  if (!h && on && page.children.length) { h = document.createElement('h1'); h.className = 'vh'; h.textContent = on.textContent.replace(/\d+$/, '').trim(); page.prepend(h); }
  const t = h && h.textContent.trim().slice(0, 60); if (t && !ADMIN) { const w = t + ' · ' + (LANG === 'en' ? 'Waad' : 'وعد'); if (document.title !== w) document.title = w; }
}
let A11Y_T = 0; new MutationObserver(() => { clearTimeout(A11Y_T); A11Y_T = setTimeout(a11yPass, 300); }).observe(document.documentElement, { childList: true, subtree: true });
document.addEventListener('keydown', e => { if ((e.key === 'Enter' || e.key === ' ') && !e.defaultPrevented && clickTag(e.target)) { e.preventDefault(); e.target.click(); } });
document.addEventListener('click', e => { const a = e.target.closest && e.target.closest('[data-skip]'); if (!a) return; e.preventDefault(); const p = document.getElementById(a.dataset.skip); if (p) { p.tabIndex = -1; p.focus(); } });
// 0369: a delete button inside a window asks on the button itself: the first press turns it into a question for a few seconds
function sureBtn(b, fn, ask) { if (!b) return; let t = 0; const was = b.innerHTML; b.onclick = async ev => { if (!t) { b.textContent = ask || tr('متأكد؟ اضغط مرة أخرى للحذف'); t = setTimeout(() => { t = 0; if (b.isConnected) b.innerHTML = was; }, 5000); return; } clearTimeout(t); t = 0; b.innerHTML = was; await fn(ev); }; }
const confirmBox = (title, msg, okText = 'تأكيد') => new Promise(res => { modal(title, `<p>${esc(msg)}</p>`, { ok: okText, onOk: async () => res(true) });
  if (/^(إلغاء|Cancel)/.test(okText) && $('#dlg #mc')) $('#dlg #mc').textContent = tr('رجوع');   // «إلغاء» beside «إلغاء الطلب» read as the same thing
  $('#dlg').addEventListener('close', () => res(false), { once: true }); });

/* ===== printing: every printout carries the company letterhead (logo, name, CR, VAT) ===== */
// the company's print settings (0303): accent colour, logo place, the CR/VAT line, a classification label and a footer line
const printPrefs = () => (S.company && S.company.print_prefs) || {};
function printHead(title) {
  if (printPrefs().layout && typeof printHeadLayout === 'function') return printHeadLayout(title);   // 0339: the company's own letterhead order (platf3.js)
  const c = S.company || {}, pp = printPrefs(), ids = pp.ids === false ? '' : [c.cr_no && 'السجل التجاري ' + c.cr_no, c.vat_no && 'الرقم الضريبي ' + c.vat_no].filter(Boolean).join(' · ');
  const col = /^#[0-9a-f]{6}$/i.test(pp.color || '') ? pp.color : '', lg = pp.logo || 'start';
  const logo = c.logo && lg !== 'none' ? `<img class="ph-logo" src="${esc(c.logo)}" alt="">` : '';
  return `${pp.label ? `<div class="plabel" style="text-align:center;font-weight:700;color:#b91c1c;letter-spacing:1px;margin-bottom:2mm">${esc(uN(pp.label))}</div>` : ''}<div class="ph"${col ? ` style="border-bottom-color:${col}"` : ''}><div class="ph-brand"${lg === 'center' ? ' style="flex-direction:column;align-items:center;text-align:center;flex:1"' : lg === 'end' ? ' style="flex-direction:row-reverse"' : ''}>${logo}<div><div class="ph-co"${col ? ` style="color:${col}"` : ''}>${esc(uN(c.name) || '')}</div>${ids ? `<div class="ph-ids">${esc(ids)}</div>` : ''}${c.address ? `<div class="ph-ids">${esc(uN(c.address))}</div>` : ''}</div></div>
    <div class="ph-meta">${title ? `<div class="ph-t">${esc(title).replace(/\d+[-\/]\d+[-\/]\d+/g, m => `<span style="white-space:nowrap">${m}</span>`)}</div>` : ''}<div>تاريخ الطباعة: <span class="num">${esc(today())}</span>${pp.hijri ? ` <span class="num">(${esc(hijriNum(today()))})</span>` : ''}</div></div></div>`;
}
const printFoot = () => { const pp = Object.assign({}, printPrefs()); if (typeof EXPORT_MARK !== 'undefined' && EXPORT_MARK) pp.label = [pp.label, EXPORT_MARK].filter(Boolean).join(' · ');   // 0332: the exporter's name on the paper
  return pp.footer || pp.label ? `<div class="pfoot" style="margin-top:8mm;border-top:0.6pt solid #ccc;padding-top:2mm;font-size:8.5pt;color:#555;display:flex;justify-content:space-between;gap:6mm"><span>${esc(pp.footer || '')}</span><b style="color:#b91c1c">${esc(uN(pp.label) || '')}</b></div>` : ''; };
// a table drawn in pages (tbl) copied for printing or a file: the copy gets every row (after its search), not only those drawn
function expandPaged(orig, cp) {
  const os = [...(orig.matches && orig.matches('[data-tm]') ? [orig] : []), ...orig.querySelectorAll('[data-tm]')], cs = [...(cp.matches && cp.matches('[data-tm]') ? [cp] : []), ...cp.querySelectorAll('[data-tm]')];
  os.forEach((w, k) => { const t = TBLS.get(w.dataset.tm), c = cs[k], tb = c && c.querySelector('tbody'); if (!t || !tb) return; tb.innerHTML = t.idx.map(i => tblRow(t, i)).join(''); });
  cp.querySelectorAll('.tmbar').forEach(x => x.remove()); if (typeof lfPrint === 'function') lfPrint(cp);
}
// print only `node` (one prepared sheet, or a copy of part of the page): everything else is hidden for this job
let PRINT_CAPTURE = null;   // docgen.js docCapture: take the prepared sheet instead of printing it (PDF file, private link)
function printWith(node, pageCss) {
  if (node && document.documentElement.dir === 'rtl') dateRuns(node);
  if (PRINT_CAPTURE) { const f = PRINT_CAPTURE; PRINT_CAPTURE = null; return f(node, pageCss); }
  if (node && node.classList && node.classList.contains('pdoc') && !node.querySelector('.pfoot')) { const ft = printFoot(); if (ft) node.insertAdjacentHTML('beforeend', ft); }
  // 0336: the classification (e.g. «سري») across every printed page when the company turns the watermark on
  if (node && node.prepend && printPrefs().wm && printPrefs().label && !node.querySelector('.pwm')) { const w = document.createElement('div'); w.className = 'pwm'; w.setAttribute('aria-hidden', 'true'); w.textContent = printPrefs().label; node.prepend(w); }
  if (node && node.querySelector && node.querySelector('[data-tm]')) expandPaged(node, node);   // 0342: a copied long table prints every row, not the 200 drawn
  if (node && node.querySelectorAll && typeof lfPrint === 'function') lfPrint(node);   // 0389: the rows of the search only, and the paper says so
  let pa = document.getElementById('printarea'); if (!pa) { pa = document.createElement('div'); pa.id = 'printarea'; document.body.appendChild(pa); }
  if (PRINT_END) PRINT_END();   // a second press while the first still waits for its fonts
  const st = document.createElement('style'); st.textContent = pageCss; document.head.appendChild(st);
  document.body.classList.add('printing'); let over = false; if (node.querySelectorAll) for (const x of node.querySelectorAll('.xsh')) x.hidden = true;   // «swipe the table» is for the screen
  const done = () => { over = true; PRINT_END = null; document.body.classList.remove('printing'); st.remove(); pa.replaceChildren(); window.removeEventListener('afterprint', done); };
  pa.replaceChildren(node); PRINT_END = done;
  window.addEventListener('afterprint', done);
  printWhenReady(pa, () => { if (over) return; const go = () => { if (!over) window.print(); }, b = paperBox(pageCss); if (!b || !node.querySelector || !node.querySelector('table,.kpi')) return go();
    const turn = r => { if (r === 'land') st.textContent = pageCss.replace(/size:\s*([^;}]+)/, (m, s) => 'size:' + s.replace(/\bportrait\b/, '').trim() + ' landscape'); go(); };
    // a wide screen lays the sheet out as the paper does; a phone's own rules (cards instead of tables) do not, so there it is measured in a frame
    if (window.innerWidth >= 800) turn(paperTry(pa, node, b)); else paperFrame(node, b.w, () => paperTry(node.parentElement, node, b)).then(r => { pa.replaceChildren(node); turn(r); }, () => { if (node.parentElement !== pa) pa.replaceChildren(node); go(); }); });
}
// G28: no figure is ever cut on paper. A printed table used to keep the screen's scroll box: what did not fit its half of the page was cut
// off, and paper cannot be swiped. Every sheet (print window and PDF file alike) goes through paperFit: words wrap, a table that does not fit
// beside another takes the whole width, it is drawn smaller down to 7 pt, then the page turns to landscape,
// then its columns are split into parts with the first one again. Amounts never wrap.
const PX_MM = 96 / 25.4, PAPERS = { a4: [210, 297], a5: [148, 210], a3: [297, 420], letter: [215.9, 279.4], legal: [215.9, 355.6] };
function paperBox(css) {   // the printable width in px of «@page{size:A4 portrait;margin:12mm}»; null when it names no known sheet
  const s = (String(css).match(/size:\s*([^;}]+)/) || [])[1] || '', p = PAPERS[(s.match(/[a-z]+\d?/i) || [''])[0].toLowerCase()], mm = parseFloat((String(css).match(/margin:\s*([\d.]+)mm/) || [])[1] || 0); if (!p) return null;
  const land = /landscape/.test(s); return { w: Math.floor(((land ? p[1] : p[0]) - 2 * mm) * PX_MM), wide: land ? null : Math.floor((p[1] - 2 * mm) * PX_MM) }; }
const PT7 = 9.34;   // 7 pt on paper, in px: no table is drawn smaller; what still does not fit is split
const boxOf = t => t.closest('.tw') || t.parentElement, overBox = t => { const b = boxOf(t); return !!b && b.clientWidth > 0 && b.scrollWidth > b.clientWidth + 1; };   // the box is not zoomed itself, so every browser measures it alike
// the sheet is laid out at the paper's width. Answers false when a table would have to be drawn below 7 pt (nothing is final then), unless `last`:
// the columns of such a table then go under each other in parts, each with the first column again
function paperFit(doc, last) {
  const room = el => { const c = getComputedStyle(el); return el.clientWidth - parseFloat(c.paddingLeft) - parseFloat(c.paddingRight); };
  const ts = [...doc.querySelectorAll('table')].filter(t => !t.parentElement.closest('table')), fixed = t => !!t.closest('.dl,.a4');   // a designed sheet keeps its one table
  for (const t of ts) if (overBox(t)) { t.classList.add('pfit'); for (const c of t.querySelectorAll('td')) if (/\d/.test(c.textContent) && !/[A-Za-z\u0621-\u064a]/.test(c.textContent)) c.style.whiteSpace = 'nowrap'; }   // a date breaks at its hyphens
  for (const t of ts) if (overBox(t)) { for (let c = t, p = t.parentElement; p && p !== doc.parentElement; c = p, p = p.parentElement) if (/grid/.test(getComputedStyle(p).display)) c.style.gridColumn = '1 / -1'; }
  const minZ = t => { let f = 99; for (const r of [...t.rows].slice(0, 6)) for (const c of r.cells) for (const e of [c, ...c.querySelectorAll('*')]) if ([...e.childNodes].some(n => n.nodeType === 3 && n.data.trim())) f = Math.min(f, parseFloat(getComputedStyle(e).fontSize)); return Math.min(1, PT7 / f); };
  const zoomTo = (t, floor) => { for (let i = 0; i < 4 && overBox(t); i++) { const z = (+t.style.zoom || 1) * boxOf(t).clientWidth / boxOf(t).scrollWidth * (i ? 0.985 : 0.995); if (z < floor) { t.style.zoom = floor.toFixed(3); return !overBox(t); } t.style.zoom = z.toFixed(3); } return !overBox(t); };
  for (const t of ts) if (overBox(t)) { if (fixed(t)) { zoomTo(t, 0.01); continue; } const m = minZ(t); if (zoomTo(t, m)) continue; if (!last) return false; for (const p of splitCols(t, m)) if (overBox(p)) zoomTo(p, 0.01); }   // one amount wider than the sheet is the only thing left to shrink
  // a headline amount wider than its box
  for (const k of doc.querySelectorAll('.kpi')) for (const v of k.querySelectorAll('.v,b')) { const r = room(k), w = v.scrollWidth; if (w > r * 0.93 && r > 0 && /\d/.test(v.textContent)) { v.style.fontSize = Math.max(PT7, Math.floor(parseFloat(getComputedStyle(v).fontSize) * Math.min(1, r / w * 0.9))) + 'px'; v.style.whiteSpace = 'nowrap'; } }
  return true; }
// a table as several, side by side columns put under each other; the first column comes again in each. Cells over several columns or rows keep
// the part of their span that lies in the piece
function splitCols(t, zoom) {
  t.style.zoom = zoom.toFixed(3); const secs = [...t.children].filter(s => s.rows), map = new Map(); let n = 0;
  for (const s of secs) { const busy = []; [...s.rows].forEach((r, ri) => { let c = 0; for (const x of r.cells) { while (busy[c] > ri) c++; map.set(x, [c, x.colSpan]); for (let k = 0; k < x.colSpan; k++) busy[c + k] = ri + (x.rowSpan || 1); c += x.colSpan; n = Math.max(n, c); } }); }
  const w = Array(n).fill(0); for (const [x, [c, sp]] of map) if (sp === 1) w[c] = Math.max(w[c], x.offsetWidth); const all = w.reduce((a, x) => a + x, 0) || 1;
  const avail = boxOf(t).clientWidth / boxOf(t).scrollWidth * all * 0.97, parts = []; let cur = [0], sum = w[0];
  for (let c = 1; c < n; c++) { if (cur.length > 1 && sum + w[c] > avail) { parts.push(cur); cur = [0]; sum = w[0]; } cur.push(c); sum += w[c]; } parts.push(cur);
  if (parts.length < 2) return [t];
  const wrap = t.closest('.tw'), at = wrap || t, out = []; let after = at;
  for (const cols of parts) { const q = t.cloneNode(false), inc = new Set(cols); q.removeAttribute('id'); q.dataset.part = out.length + 1;
    for (const s of secs) { const s2 = s.cloneNode(false); for (const r of s.rows) { const r2 = r.cloneNode(false); for (const x of r.cells) { const [c, sp] = map.get(x); let k = 0; for (let i = c; i < c + sp; i++) if (inc.has(i)) k++; if (!k) continue; const y = x.cloneNode(true); if (sp > 1) y.colSpan = k; r2.appendChild(y); } s2.appendChild(r2); } q.appendChild(s2); }
    const b = wrap ? wrap.cloneNode(false) : q; if (wrap) b.appendChild(q); if (out.length) b.style.marginTop = '10px'; after.after(b); after = b; out.push(q); }
  at.remove(); return out; }
const paperReset = doc => { doc.querySelectorAll('.pfit').forEach(t => t.classList.remove('pfit')); doc.querySelectorAll('table').forEach(t => { t.style.zoom = ''; }); doc.querySelectorAll('.kpi .v,.kpi b').forEach(v => { v.style.fontSize = ''; }); };
// fits the sheet to the width of its paper; 'land' when a wide table is readable only on the paper turned round
function paperTry(host, node, b) {
  const old = host.getAttribute('style'); let out = ''; const fr = host.ownerDocument !== document && host.ownerDocument.defaultView.frameElement, at = w => { if (fr) fr.style.width = w + 'px'; host.style.cssText = `display:block;position:absolute;left:${fr ? 0 : -20000}px;top:0;width:${w}px`; };
  try { at(b.w); if (!paperFit(node, !b.wide || !!node.querySelector('.dl,.a4') || /\b(dl|a4)\b/.test(node.className))) { paperReset(node); at(b.wide); out = 'land'; paperFit(node, true); } } catch (_) { /* printed as it is */ }
  if (old == null) host.removeAttribute('style'); else host.setAttribute('style', old); return out; }
// the sheet laid out in a hidden page of its own as wide as the paper, with the print rules on and its fonts loaded
async function paperFrame(node, w, use) {
  const f = document.createElement('iframe'); f.setAttribute('aria-hidden', 'true'); f.tabIndex = -1; f.style.cssText = `position:fixed;left:-20000px;top:0;width:${w}px;height:1123px;border:0`; document.body.appendChild(f);
  try { const d = f.contentDocument, h = document.documentElement; d.open(); d.write('<!DOCTYPE html><html><head></head><body></body></html>'); d.close(); d.documentElement.lang = h.lang; d.documentElement.dir = h.dir; d.documentElement.className = h.className;
    const st = d.createElement('style'); st.textContent = pdfCss(); d.head.appendChild(st); d.body.className = 'printing'; d.body.style.margin = '0';
    const pa = d.createElement('div'); pa.id = 'printarea'; pa.style.cssText = 'display:block'; d.body.appendChild(pa); pa.appendChild(node); void pa.offsetHeight;
    if (d.fonts) await Promise.race([Promise.all([d.fonts.ready].concat(printNeeds(pa).map(p => p.catch(() => { })))), new Promise(r => setTimeout(r, 3000))]);
    return await use(pa); } finally { if (node.ownerDocument !== document) document.adoptNode(node); f.remove(); } }
// 0369: a browser draws a text whose first font is still loading as empty space, so the first sheet of a session could come out without
// the name, the ID and the amounts. Every print path waits for the fonts (and pictures) its own text needs, three seconds at most.
let PRINT_END = null;
function printNeeds(root) {
  const want = new Map(), out = [], F = (root.ownerDocument || document).fonts;
  if (F && F.check) { for (const el of root.querySelectorAll('*')) { let t = ''; for (const c of el.childNodes) if (c.nodeType === 3) t += c.data; if (!t.trim()) continue;
      const cs = getComputedStyle(el), k = `${cs.fontStyle} ${cs.fontWeight} 16px ${cs.fontFamily}`; let set = want.get(k); if (!set) want.set(k, set = new Set()); for (const ch of t) set.add(ch); }
    for (const [k, set] of want) { const t = [...set].join(''); try { if (!F.check(k, t)) out.push(F.load(k, t)); } catch (_) { } } }
  for (const im of root.querySelectorAll('img')) if (im.getAttribute('src') && !im.complete) { im.loading = 'eager'; out.push(im.decode ? im.decode() : new Promise(r => { im.onload = im.onerror = r; })); }
  return out;
}
function printWhenReady(root, go, ms = 3000) {
  let need = []; try { need = printNeeds(root); } catch (_) { }
  if (!need.length) return go();   // everything is here: print inside the click itself
  let once = false; const run = () => { if (!once) { once = true; go(); } }; setTimeout(run, ms); Promise.all(need.map(p => p.catch(() => { }))).then(run);
}
// the riyal sign's font (inside this file) is ready before anybody prints, the browser's own Ctrl+P included
if (typeof document !== 'undefined' && document.fonts && document.fonts.load) for (const w of ['400', '600', '700']) { try { document.fonts.load(w + ' 16px WaadSAR', '\u20C1').catch(() => { }); } catch (_) { } }
function printBlock(node, title) {
  const doc = document.createElement('div'); doc.className = 'pdoc'; doc.innerHTML = printHead(title);
  const cp = node.cloneNode(true); cp.removeAttribute('id'); expandPaged(node, cp); cp.querySelectorAll('.btn,button,input[type=file],.wa,.tmbar').forEach(x => x.remove()); doc.appendChild(cp);
  printWith(doc, '@page{size:' + (printPrefs().paper || 'A4') + ' portrait;margin:12mm}');
}
// «المزيد» on phones: a page's secondary buttons fold into one menu (desktop shows them inline)
document.addEventListener('click', ev => { const t = ev.target.closest && ev.target.closest('.hmore-t'), open = document.querySelector('.hmore.open');
  if (t) { const m = t.parentElement, on = !m.classList.contains('open'); if (open && open !== m) open.classList.remove('open'); m.classList.toggle('open', on); t.setAttribute('aria-expanded', on); return; }
  if (open) { open.classList.remove('open'); const b = open.querySelector('.hmore-t'); if (b) b.setAttribute('aria-expanded', 'false'); } });
// a page that needs the signed-in person's employee record: say so, with the way to fix it
const noEmpNote = () => `<div class="note">${esc(tr('حسابك غير مربوط بسجل موظف.'))} ${isHR() ? `<a href="#/welcome">${esc(tr('اربطه الآن'))}</a>` : esc(tr('اطلب من الموارد البشرية ربطه.'))}</div>`;
// Waad's own invoice for a subscription payment (0114): a tax invoice with the QR code when Waad has a VAT number, else a plain invoice
async function waadInvoiceGet(id, credit) {
  const [v, sc] = await Promise.all([credit ? db.rpc('waad_credit_note', { p_refund: id }) : db.rpc('waad_invoice', { p_payment: id }), db.rpc('site_content').catch(() => ({}))]), ct = (sc && sc.contact) || {};
  return [v, { phone: /^9665\d{8}$/.test(ct.phone || '') ? '+966 ' + ct.phone.slice(3, 5) + ' ' + ct.phone.slice(5, 8) + ' ' + ct.phone.slice(8) : '', email: ct.email }];
}
async function waadInvoicePrint(id, credit) { printWith(waadInvoiceNode(...await waadInvoiceGet(id, credit)), '@page{size:A4 portrait;margin:12mm}'); }
// the browser's own print (Ctrl+P) on any page gets the same letterhead
window.addEventListener('beforeprint', () => {
  if (document.body.classList.contains('printing')) return;
  let h = document.getElementById('printhead'); if (!h) { h = document.createElement('div'); h.id = 'printhead'; document.body.prepend(h); }
  const t = document.querySelector('#page h1'); h.innerHTML = S.company && S.session ? printHead(t ? t.textContent.trim() : '') : '';
});

/* ===== theme ===== */
// three modes: follow the device (default), always light, always dark
const THEMES = { auto: ['المظهر: حسب الجهاز', '◐'], light: ['المظهر: نهاري', '☀'], dark: ['المظهر: ليلي', '☾'] };
// the system is dark by default; the admin site keeps its own setting and is light by default
const THEME_KEY = typeof ADMIN_SITE !== 'undefined' ? 'waad.atheme' : 'waad.theme', THEME_DEF = typeof ADMIN_SITE !== 'undefined' ? 'light' : 'dark';
const curTheme = () => { const t = LS.get(THEME_KEY); return THEMES[t] ? t : THEME_DEF; };
function applyTheme(t) { if (t === 'light' || t === 'dark') document.documentElement.dataset.theme = t; else delete document.documentElement.dataset.theme;
  for (const b of document.querySelectorAll('[data-theme-btn]')) { const [label, icon] = THEMES[curTheme()]; b.title = label; b.setAttribute('aria-label', label); if (b.dataset.themeBtn === 'menu') b.innerHTML = `<span class="ic">${icon}</span><span>${esc(label)}</span>`; else b.textContent = b.dataset.themeBtn === 'icon' ? icon : label; } }
applyTheme(curTheme());
function toggleTheme() { const order = THEME_DEF === 'light' ? ['light', 'dark', 'auto'] : ['dark', 'light', 'auto'], t = order[(order.indexOf(curTheme()) + 1) % 3]; LS.set(THEME_KEY, t === THEME_DEF ? null : t); applyTheme(t); toast(THEMES[t][0]); }

/* ===== auth screens ===== */
const LOGO_D = 'data:image/webp;base64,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', LOGO_L = 'data:image/webp;base64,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';   // the official Waad logo (dark and light backgrounds)
const brand = () => `<div class="brand"><img class="wlogo wl-d" src="${LOGO_D}" alt="وعد Waad"><img class="wlogo wl-l" src="${LOGO_L}" alt="وعد Waad"></div>`;
// company code can arrive in the link HR shares: …/waad/?c=1FB695
// 0240: a law firm's code in its link: …/app/?f=L4F2A9C opens the firm sign-in
(() => { try { const f = new URLSearchParams(location.search).get('f'); if (f && /^[LAla][A-Za-z0-9]{6}$/.test(f)) { LS.set('waad.fcode', f.toUpperCase()); LS.set('waad.fname', null); LS.set('waad.authtab', 'firm'); } } catch (e) {} })();
(() => { try { const c = new URLSearchParams(location.search).get('c'); if (c && /^[A-Za-z0-9]{4,10}$/.test(c) && c.toUpperCase() !== LS.get('waad.ccode')) { LS.set('waad.ccode', c.toUpperCase()); LS.set('waad.cname', null); } } catch (e) {} })();
const adminEmail = user => String(user).trim().toLowerCase() + '@admin.waad.app';   // Waad team accounts (admin site)
const staffEmail = (code, empNo) => String(empNo).trim().toLowerCase() + '.' + String(code).trim().toLowerCase() + '@staff.waad.app';
// the public website (landing page) sits one folder up from the app: site/app/ -> site/, pages.dev/app/ -> pages.dev/
const SITE_URL = /*@SITE_URL*/new URL('../', location.href.split('#')[0]).href/*@*/;
// inside the store apps (Google Play TWA / iPhone Capacitor shell; both open the system with ?src=app): no subscription,
// prices or payment prompts anywhere — subscribing happens on the website only (owner's decision, 2026-11-17)
const IN_APP = (() => { try {
  if (window.Capacitor && typeof Capacitor.isNativePlatform === 'function' && Capacitor.isNativePlatform()) return true;
  if (new URLSearchParams(location.search).get('src') === 'app' || /^android-app:\/\//.test(document.referrer)) sessionStorage.setItem('waad.inapp', '1');
  return sessionStorage.getItem('waad.inapp') === '1'; } catch (e) { return false; } })();
// inside the store apps the page never zooms (an iPhone zooms in on a field and stays zoomed, cutting the page off)
if (IN_APP) { const vp = document.querySelector('meta[name=viewport]'); if (vp) vp.content = 'width=device-width,initial-scale=1,maximum-scale=1,viewport-fit=cover'; }
// the admin site (site/admin/) is a separate build of the same code (build.py sets ADMIN_SITE): Waad's own team only
const ADMIN = typeof ADMIN_SITE !== 'undefined';
const DEV_FILE = /waad-(app|admin)\.html$/.test(location.pathname);   // the dev server serves the two builds side by side
const ADMIN_URL = DEV_FILE ? 'waad-admin.html' : /*@ADMIN_URL*/new URL('../admin/', location.href.split('#')[0]).href/*@*/;
const APP_URL = DEV_FILE ? 'waad-app.html' : /*@APP_URL*/new URL('../app/', location.href.split('#')[0]).href/*@*/;
// the iPhone / Android app (Capacitor) keeps its splash screen until the first screen is drawn
function appReady() { try { const sp = window.Capacitor && Capacitor.Plugins && Capacitor.Plugins.SplashScreen; if (sp && !appReady.done) { appReady.done = true; setTimeout(() => sp.hide({ fadeOutDuration: 350 }), 60); } } catch (e) {} }
// the sign-in opens on the logo, which fades into the company code (owner's decision: logo → code → employee | management);
// the phone apps already open on their own logo screen, so only the website draws it
function authSplash() {
  if (authSplash.done) return; authSplash.done = true;
  try { if (window.Capacitor && Capacitor.isNativePlatform && Capacitor.isNativePlatform()) return; } catch (e) {}
  const d = document.createElement('div'); d.id = 'asplash'; d.setAttribute('aria-hidden', 'true'); d.innerHTML = brand(); document.body.appendChild(d);
  // a CSS animation (shown for a second from the first frame drawn, then fades); removed when it ends, or after 4 s at most
  d.addEventListener('animationend', () => d.remove()); setTimeout(() => d.remove(), 4000);
}
function authView(tab = LS.get('waad.authtab') || 'staff', msg = '') {
  capWarm();   // 0359: nothing without a site key
  setTimeout(appReady, 0);
  if (ADMIN) return adminAuthView(msg);   // the admin site signs in with a username (platform.js)
  if (tab === 'firm' && typeof firmAuthView === 'function') return firmAuthView(msg);   // 0240: a partner law firm signs in with its firm code
  authSplash();
  const app = $('#app'); const ccode = LS.get('waad.ccode') || '', cname = LS.get('waad.cname') || '';
  // inside the store apps (owner's decision): company code first, then employee or management sign-in; no sign-up, no website link
  if (IN_APP && tab === 'up') tab = 'in';
  if (IN_APP && tab === 'in' && (!ccode || !cname)) tab = 'staff';
  if (tab === 'pick') tab = ccode && LS.get('waad.authtab') === 'in' ? 'in' : 'staff';   // right after the company code
  if (tab === 'staff' && ccode && !cname) {   // code from a link: resolve the company name first
    db.rpc('company_by_code', { p_code: ccode }).then(n => { if (n) { LS.set('waad.cname', n); } else { LS.set('waad.ccode', null); } authView(tab, msg); }).catch(() => { LS.set('waad.ccode', null); authView('staff', msg); });
    app.innerHTML = '<div class="auth"><div class="muted">جار التحميل…</div></div>'; return;
  }
  const step = tab === 'staff' ? (ccode ? 'login' : 'code') : tab;
  // after the code (owner's decision, web and apps alike): two buttons on top, employee on the right and management on the
  // left (swapped in English), the chosen one's form underneath
  const split = step === 'login' || (tab === 'in' && ccode && cname);
  let body = '', btn = 'دخول', foot = '';
  if (step === 'code') {
    body = `<h2 style="margin-bottom:4px">رمز المنشأة</h2><p class="muted small" style="margin-top:0">أدخل رمز منشأتك مرة واحدة، تزودك به الموارد البشرية، وسيتذكره النظام.</p>
      ${field('رمز المنشأة', `<input name="code" required dir="ltr" autocapitalize="characters" autocomplete="organization" style="text-transform:uppercase;letter-spacing:3px;font-size:18px;text-align:center" placeholder="1FB695">`)}`;
    btn = 'متابعة';
  } else if (step === 'login') {
    body = `${field('الرقم الوظيفي', `<input name="emp" required dir="ltr" inputmode="numeric" autocomplete="username" value="${esc(LS.get('waad.empno') || '')}">`)}<div style="height:10px"></div>
      ${field('كلمة المرور', pwInput('password', 'current-password'))}${rememberBox()}`;
    foot = `<p class="muted small" style="margin:10px 0 0;text-align:center">أول دخول؟ استخدم كلمة المرور التي زودتك بها الموارد البشرية، وسيُطلب منك تغييرها. </p><div style="margin-top:6px;text-align:center"><a href="#" id="sforgot" class="small">نسيت كلمة المرور؟</a></div>`;
  } else {
    body = `${field('البريد الإلكتروني', `<input name="email" type="email" autocomplete="email" required dir="ltr">`)}<div style="height:10px"></div>
      ${field('كلمة المرور', pwInput('password', tab === 'in' ? 'current-password' : 'new-password'))}${tab === 'in' ? rememberBox() : ''}
      ${tab === 'up' ? `<div style="height:10px"></div>${field('تأكيد كلمة المرور', pwInput('password2', 'new-password'))}
        <label class="row small" style="gap:6px;margin-top:10px;align-items:flex-start"><input type="checkbox" name="agree" style="width:auto;margin-top:3px"> <span>أوافق على <a href="#/terms">الشروط والأحكام</a> و<a href="#/privacy">سياسة الخصوصية</a></span></label>` : ''}`;
    btn = tab === 'up' ? 'إنشاء الحساب' : 'دخول';
    foot = tab === 'in' ? `<div style="margin-top:10px;text-align:center"><a href="#" id="forgot" class="small">نسيت كلمة المرور؟</a></div>${IN_APP && window.Capacitor ? `<p class="muted small" style="margin:8px 0 0;text-align:center">${esc(tr('تدخل من الموقع بحساب جوجل أو مايكروسوفت؟ اضغط «نسيت كلمة المرور» لتعيّن كلمة مرور وتدخل بها هنا.'))}</p>` : ''}`
      : `<p class="muted small" style="margin:10px 0 0">لصاحب منشأة جديدة، أو لمن وصلته دعوة بالبريد من الإدارة. الموظفون لا يسجلون هنا، يدخلون برمز المنشأة ورقمهم الوظيفي.</p>`;
  }
  const seg = split ? `<div class="row aseg" role="tablist"><button type="button" role="tab" aria-selected="${tab === 'staff'}" class="btn ${tab === 'staff' ? 'pri' : ''}" data-go="staff">دخول الموظف</button><button type="button" role="tab" aria-selected="${tab === 'in'}" class="btn ${tab === 'in' ? 'pri' : ''}" data-go="in">دخول الإدارة</button></div>` : '';
  const firm = split ? `<div class="note" style="display:flex;justify-content:space-between;align-items:center;gap:8px"><span>المنشأة: <b>${esc(cname)}</b></span><a href="#" id="chg" class="small">تغيير</a></div>` : '';
  const links = IN_APP ? '' : step === 'code' ? `<a href="#" data-go="in">صاحب منشأة؟ ادخل بالبريد</a> · <a href="#" data-go="up">منشأة جديدة؟ أنشئ حسابا</a>`
    : split ? `<a href="#" data-go="up">حساب جديد بالبريد</a>`
    : `<a href="#" data-go="staff">الدخول برمز المنشأة</a> · ${tab === 'in' ? '<a href="#" data-go="up">حساب جديد بالبريد</a>' : '<a href="#" data-go="in">لديك حساب؟ دخول بالبريد</a>'}`;
  app.innerHTML = `<div class="auth"><div class="abox"><div class="atools"><button type="button" class="btn sm" id="theme" data-theme-btn="icon"></button><button type="button" class="btn sm" id="lg" data-nt lang="${LANG === 'en' ? 'ar' : 'en'}" aria-label="${LANG === 'en' ? 'العربية' : 'English'}" title="${LANG === 'en' ? 'العربية' : 'English'}">${LANG === 'en' ? 'ع' : 'EN'}</button></div>${brand()}<div class="atag">${esc(tr('حلول دقيقة.. لوعد موثوق'))}</div><div class="card">
    ${seg}${tab !== 'staff' && !split ? `<h2>${tab === 'in' ? 'دخول الإدارة بالبريد' : 'حساب جديد بالبريد'}</h2>` : ''}
    ${msg ? `<div class="note">${esc(msg)}</div>` : ''}${firm}
    <form id="af" novalidate>${body}<div id="aerr"></div><div style="height:12px"></div><button class="btn pri full" id="ab">${btn}</button>${foot}</form><div id="sso"></div></div>
    ${links ? `<p class="muted small" style="text-align:center">${links}</p>` : ''}
    <p class="muted small afoot"><a href="#/privacy">سياسة الخصوصية</a> · <a href="#/terms">الشروط والأحكام</a></p><p class="muted small afoot acopy">نظام وعد السحابي لإدارة المنشآت © ${new Date().getFullYear()}</p></div></div>`;
  $('#lg').onclick = () => langPick();
  if ($('#sso') && tab !== 'staff') ssoButtons($('#sso'), tab).catch(() => {});   // Google / Microsoft: management only (owner)
  $$('[data-go]', app).forEach(a => a.onclick = e => { e.preventDefault(); authView(a.dataset.go); });
  $('#theme').onclick = e => { e.preventDefault(); toggleTheme(); }; applyTheme(curTheme());
  if ($('#chg')) $('#chg').onclick = e => { e.preventDefault(); LS.set('waad.ccode', null); LS.set('waad.cname', null); LS.set('waad.empno', null); authView('staff'); };
  if ($('#sforgot')) $('#sforgot').onclick = async e => { e.preventDefault(); const n = arDigits($('#af').emp.value).trim(); if (!/^[A-Za-z0-9_-]{1,20}$/.test(n)) return showErr('#aerr', 'اكتب رقمك الوظيفي أولا');
    try { await db.rpc('staff_password_help', { p_code: ccode, p_emp_no: n }); authView('staff', 'إذا كان الرقم مرتبطا بحساب دخول، وصل طلبك إلى الموارد البشرية في منشأتك، وستزودك بكلمة مرور مؤقتة.'); } catch (er) { showErr('#aerr', er); } };
  if ($('#forgot')) $('#forgot').onclick = async e => { e.preventDefault(); const em = $('#af').email.value.trim(); if (!em) return showErr('#aerr', 'يرجى إدخال البريد الإلكتروني أولا'); try { await Promise.all([authApi.recover(em), ADMIN ? null : db.rpc('member_password_help', { p_email: em }).catch(() => null)]); authView('in', ADMIN ? 'أرسلنا رابط إعادة تعيين كلمة المرور إلى بريدك (إن كان مسجلا).' : 'إذا كان بريدك مسجلا أرسلنا له رابطا لتعيين كلمة مرور جديدة. وإن كنت موظفا في منشأة وصل طلبك أيضا إلى الموارد البشرية، وستزودك بكلمة مرور مؤقتة. وإن كنت مالك المنشأة وصل طلبك إلى فريق وعد، ويتصل بك على جوالك المسجّل قبل إصدار كلمة مؤقتة.'); } catch (er) { showErr('#aerr', er); } };
  $('#af').onsubmit = async e => {
    e.preventDefault(); const f = formData(e.target);
    if (step === 'code') {
      const c = arDigits(f.code).replace(/\s/g, '').toUpperCase();   // Arabic-Indic digits from an Arabic keyboard become 0-9
      if (!/^[A-Z0-9]{4,10}$/.test(c)) return showErr('#aerr', 'أدخل رمز المنشأة كما وصلك');
      try { await busy($('#ab'), async () => { const n = await db.rpc('company_by_code', { p_code: c });
        if (!n && /^[LA][A-Z0-9]{6}$/.test(c)) { const fn = await db.rpc('law_firm_by_code', { p_code: c }).catch(() => null); if (fn) { LS.set('waad.fcode', c); LS.set('waad.fname', fn); LS.set('waad.authtab', 'firm'); return authView('firm'); } }   // 0240: a law firm's code (L…); 0380: an accounting office's (A…)
        if (!n) throw new Error('رمز المنشأة غير صحيح، تأكد منه مع الموارد البشرية'); LS.set('waad.ccode', c); LS.set('waad.cname', n); authView('pick'); }); } catch (er) { showErr('#aerr', er); }
      return;
    }
    if (step === 'login') {
      f.emp = arDigits(f.emp).trim();
      if (!/^[A-Za-z0-9_-]{1,20}$/.test(f.emp)) return showErr('#aerr', 'أدخل الرقم الوظيفي (أرقام إنجليزية)');
      if (!f.password) return showErr('#aerr', 'أدخل كلمة المرور');
      try { await busy($('#ab'), async () => { await authApi.signIn(staffEmail(ccode, f.emp), f.password); LS.set('waad.authtab', 'staff'); rememberSet(f.remember); LS.set('waad.empno', f.remember ? f.emp : null); return boot(); }); }
      catch (er) { showErr('#aerr', /غير صحيحة/.test(er.message) ? 'الرقم الوظيفي أو كلمة المرور غير صحيحة' : er); }
      return;
    }
    if (!(f.email || '').trim()) return showErr('#aerr', 'يرجى إدخال البريد الإلكتروني');
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(f.email)) return showErr('#aerr', 'البريد الإلكتروني غير صحيح');
    if (!f.password) return showErr('#aerr', 'أدخل كلمة المرور');
    if (tab === 'up' && f.password.length < 8) return showErr('#aerr', 'كلمة المرور 8 أحرف على الأقل');
    if (tab === 'up' && f.password !== f.password2) return showErr('#aerr', 'كلمتا المرور غير متطابقتين');
    if (tab === 'up' && !f.agree) return showErr('#aerr', 'وافق على الشروط والأحكام وسياسة الخصوصية لإنشاء الحساب');
    if (tab === 'up') { LS.set('waad.terms', TERMS_VERSION); LS.set('waad.authtab', 'in'); }
    try {
      await busy($('#ab'), async () => {
        if (tab === 'in') { await authApi.signIn(f.email, f.password);
          if (split) {   // signed in under a company code: open that company (the app refuses an account of another company)
            const comps = await db.rpc('my_companies').catch(() => []); const c = (comps || []).find(x => (x.code || '').toUpperCase() === ccode.toUpperCase());
            if (!c && IN_APP) { await authApi.signOut().catch(() => {}); throw new Error('هذا الحساب غير مرتبط بالمنشأة التي أدخلت رمزها'); }
            if (c) { S.cid = c.company_id; LS.set('waad.cid', c.company_id); } }
          LS.set('waad.authtab', 'in'); rememberSet(f.remember); return boot(); }
        const signedIn = await authApi.signUp(f.email, f.password);
        if (signedIn) return boot();
        authView('in', 'أنشأنا حسابك. افتح رسالة التأكيد في بريدك ثم سجّل الدخول.');
      });
    } catch (er) { showErr('#aerr', er); }
  };
}

/* first login with a temporary password → choose a personal one */
function changePasswordView(forced = true) {
  $('#app').innerHTML = `<div class="auth"><div class="abox">${brand()}<div class="card"><h2>${forced ? 'اختر كلمة مرور جديدة' : 'تغيير كلمة المرور'}</h2>
    ${forced === 'recovery' ? '<p class="muted small">فتحت رابط استعادة كلمة المرور. اختر كلمة مرور جديدة لحسابك.</p>' : ADMIN && forced ? '<p class="muted small">دخلت بكلمة مرور مؤقتة. اختر كلمة مرور خاصة بك لا يعرفها غيرك.</p>' : forced ? '<p class="muted small">دخلت بكلمة مرور مؤقتة من الموارد البشرية. اختر كلمة مرور خاصة بك لا يعرفها غيرك.</p>' : ''}
    <form id="pf" novalidate>${forced ? '' : field('كلمة المرور الحالية', pwInput('p0', 'current-password', '')) + '<div style="height:10px"></div>'}${field('كلمة المرور الجديدة (8 أحرف أو أكثر)', pwInput('p1', 'new-password', ''))}<div style="height:10px"></div>
    ${field('تأكيدها', pwInput('p2', 'new-password', ''))}<div id="perr"></div><div style="height:12px"></div>
    <button class="btn pri full" id="pb">حفظ والمتابعة</button></form>
    <p class="muted small" style="text-align:center;margin-top:10px">${forced ? '' : '<a href="#" id="bk">رجوع</a> · '}<a href="#" id="lo">تسجيل الخروج</a></p></div></div></div>`;
  if ($('#bk')) $('#bk').onclick = e => { e.preventDefault(); if (ADMIN) return platformView(); shell(); route(); };
  $('#lo').onclick = async e => { e.preventDefault(); await authApi.signOut(); authView(); };
  $('#pf').onsubmit = async e => { e.preventDefault(); const f = formData(e.target);
    if (f.p1.length < 8) return showErr('#perr', 'كلمة المرور 8 أحرف على الأقل');
    if (f.p1 !== f.p2) return showErr('#perr', 'كلمتا المرور غير متطابقتين');
    if (!forced) { if (!f.p0) return showErr('#perr', 'أدخل كلمة المرور الحالية');
      let ok = false; try { await busy($('#pb'), async () => { ok = await authApi.checkPassword(S.session.user.email, f.p0); }); } catch (er) { return showErr('#perr', er); }
      if (!ok) return showErr('#perr', 'كلمة المرور الحالية غير صحيحة'); }
    // 0303: the company's password policy (length, complexity, no reuse) is checked before the change and the new one remembered after
    try { await busy($('#pb'), async () => { if (!ADMIN && !DEMO) await db.rpc('pw_accept', { p_pw: f.p1 }).catch(er => { if (/42883|not find|does not exist/i.test(er.message + ' ' + (er.code || ''))) return; throw er; });
      await authApi.setPassword(f.p1); await db.rpc('password_changed'); if (!ADMIN && !DEMO) db.rpc('pw_record', { p_pw: f.p1 }).catch(() => {}); toast('حُفظت كلمة المرور'); await boot(); }); } catch (er) { showErr('#perr', er); } };
}

/* ===== onboarding: create a company or join with an invite code ===== */
// 0363: «حذف حسابي» for a person with no menu: his service ended or his company waits for approval (co = that company), or he is in no company
// (co = null: nobody's member, an external auditor, a law firm's lawyer). What it says follows account_delete_mine
async function accountDeleteBox(co) {
  const me = await db.rpc('account_delete_mine', { p_company: co }).catch(e => { toast(e.message); }), rq = me && me.req, live = rq && ['open', 'approved'].includes(rq.status); if (!me) return;
  const waad = me.owner && !me.goes, sent = waad && me.ticket && me.ticket.status === 'open', p = (t, c = 'small muted') => `<p class="${c}">${esc(tr(t))}</p>`;
  const more = waad ? [] : co ? [me.goes ? 'تُحذف معه منشأتك التي تنتظر التفعيل وما أدخلته فيها.' : me.pending ? 'يبقى اسمك أو بريدك في سجلات المنشأة أمام ما فعلته فيها.' : 'توافق منشأتك أولا، وتبقى سجلات عملك واسمك فيها ما دام النظام يلزمها بحفظها.']
    : [me.audit && 'ينتهي اطلاعك على دفاتر المنشآت، ويبقى بريدك وما اطلعت عليه في سجلها.', me.firm && 'ينتهي دخولك إلى بوابة مكتبك، ويبقى اسمك في رسائلك مع المنشآت.', me.firm_last && 'أنت المدير الوحيد لمكتبك. عيّن مديرا آخر قبل ذلك، أو يعيّنه فريق وعد بطلب من المكتب.', 'إذا عملت في منشأة من قبل، يبقى اسمك أو بريدك في سجلاتها أمام ما اعتمدته أو عدّلته.'].filter(Boolean);
  modal(tr('حذف حسابي'), live || sent ? `<p>${esc(tr('وصل طلبك وهو قيد المعالجة'))}${live && rq.run ? ` · ${esc(tr('يُحذف في'))}: ${fdate(rq.run)}` : ''}</p>`
    : p(waad ? 'أنت المالك الوحيد: حسابك وبيانات منشأتك تُحذف معا، وينفذ الطلب فريق وعد.' : 'يُمسح بريدك واسمك وكلمة مرورك وجلساتك من حساب الدخول بعد 7 أيام، وتستطيع التراجع قبلها.', '') + more.map(t => p(t)).join(''),
    { ok: sent ? 'إغلاق' : live ? 'التراجع عن الطلب' : 'طلب حذف حسابي', onOk: async () => { if (sent) return; await db.rpc(live ? 'account_delete_cancel' : 'account_delete_request', { p_company: co }); toast(tr(live ? 'أُلغي الطلب' : 'أُرسل طلبك')); } });
}
function endedView(co) {
  $('#app').innerHTML = `<div class="auth"><div class="abox">${brand()}<div class="card"><h2>${esc(tr('انتهت خدمتك في المنشأة'))}</h2>
    <p>${esc(tr('أُغلق دخولك إلى النظام بعد آخر يوم عمل لك. للاستفسار تواصل مع الموارد البشرية في منشأتك.'))}</p>
    <button class="btn" id="lo">${esc(tr('تسجيل الخروج'))}</button>${co ? ` <a href="#" id="adb" class="small">${esc(tr('حذف حسابي'))}</a>` : ''}</div></div></div>`;
  $('#lo').onclick = async () => { await authApi.signOut(); authView(); };
  if ($('#adb')) $('#adb').onclick = e => { e.preventDefault(); accountDeleteBox(co); };
}
function onboardView() {
  $('#app').innerHTML = `<div class="auth"><div class="abox" style="max-width:520px">${brand()}
    ${S.audEnded ? `<div class="note" id="audend">${esc(tr('انتهى اطلاعك مدققا خارجيا على سجلات'))} «<span data-nt>${esc(S.audEnded)}</span>». ${esc(tr('لإعادته تواصل مع المنشأة.'))}</div>` : ''}
    <div class="card" id="jcard"><h2>انضم إلى منشأتك</h2><p class="muted small">إذا أرسلت لك الموارد البشرية رمز دعوة، أدخله هنا.</p>
      <form id="jf" class="row" novalidate><input name="code" placeholder="رمز الدعوة" dir="ltr" style="flex:1;letter-spacing:2px;text-transform:uppercase"><button class="btn pri" id="jb">انضمام</button></form><div id="jerr"></div></div>
    <div class="card" id="ncard"><h2>أو أنشئ منشأة جديدة</h2>
      <form id="cf" class="fg" novalidate>
        ${field('اسم المنشأة', inp('name', '', 'required'))}${field('الاسم بالإنجليزية (اختياري)', inp('name_en', '', 'dir="ltr"'))}
        ${field('الرقم الضريبي (اختياري)', inp('vat', '', 'dir="ltr" inputmode="numeric" placeholder="3XXXXXXXXXXXXX3"'))}
        ${field('السجل التجاري (اختياري)', inp('cr', '', 'dir="ltr" inputmode="numeric"'))}
        ${profileFields()}
        <label class="row small wide" style="gap:6px;align-items:flex-start"><input type="checkbox" name="xfer" style="width:auto;margin-top:4px"> <span>${esc(tr(/*KSA_ON*/'أوافق على حفظ بيانات منشأتي وموظفيها وعملائها لدى مزوّد سحابي داخل المملكة العربية السعودية، وأتحمّل إبلاغهم بذلك، كما في'||/*KSA_OFF*/'أوافق على حفظ بيانات منشأتي وموظفيها وعملائها لدى مزوّد سحابي خارج المملكة (اليابان)، وأتحمّل إبلاغهم بذلك، كما في'/*KSA_END*/))} <a href="#/privacy">${esc(tr('سياسة الخصوصية'))}</a>.</span></label>
        <div class="wide"><div id="cerr"></div><button class="btn pri" id="cb">إنشاء المنشأة</button></div>
      </form><p class="muted small">ستكون مالك المنشأة، ويُنشأ دليل الحسابات تلقائيا.</p></div>
    <p class="muted small" style="text-align:center">${esc(S.session.user.email)} · <a href="#" id="lo">تسجيل الخروج</a> · <a href="#" id="adb">${esc(tr('حذف حسابي'))}</a></p></div></div>`;
  $('#adb').onclick = e => { e.preventDefault(); accountDeleteBox(null); };
  let newco = null; try { newco = sessionStorage.getItem('waad.newco'); } catch (e) { /* private mode */ }
  if (newco) { $('#ncard h2').textContent = tr('أنشئ منشأتك'); $('#jcard h2').textContent = tr('أو انضم إلى منشأة موجودة'); $('#jcard').before($('#ncard')); }
  $('#lo').onclick = async e => { e.preventDefault(); await authApi.signOut(); authView(); };
  $('#jf').onsubmit = async e => { e.preventDefault(); const code = e.target.code.value.trim(); if (!code) return showErr('#jerr', 'أدخل الرمز');
    try { await busy($('#jb'), async () => { const cid = await db.rpc('accept_invite', { p_code: code }); S.cid = cid; LS.set('waad.cid', cid); await boot(); toast('تم الانضمام'); }); } catch (er) { showErr('#jerr', er); } };
  $('#cf').onsubmit = async e => { e.preventDefault(); const f = formData(e.target);
    if (f.name.length < 3) return showErr('#cerr', 'اسم المنشأة 3 أحرف على الأقل');
    if (f.vat && !/^3\d{13}3$/.test(f.vat)) return showErr('#cerr', 'الرقم الضريبي 15 رقما يبدأ وينتهي بـ 3');
    if (f.cr && !/^\d{10}$/.test(f.cr)) return showErr('#cerr', 'السجل التجاري 10 أرقام');
    try { await busy($('#cb'), async () => { const pe = profileErr(f); if (pe) throw new Error(pe);
      if (!f.xfer) throw new Error(/*KSA_ON*/'وافق على حفظ البيانات لدى مزوّد سحابي داخل المملكة لإكمال إنشاء المنشأة'||/*KSA_OFF*/'وافق على حفظ البيانات خارج المملكة لإكمال إنشاء المنشأة'/*KSA_END*/);
      const cid = await db.rpc('create_company', { p_name: f.name, p_vat: blank(f.vat), p_cr: blank(f.cr) }); S.cid = cid; LS.set('waad.cid', cid);
      if (LS.get('waad.ref')) { await db.rpc('referral_claim', { p_company: cid, p_code: LS.get('waad.ref') }).catch(() => null); LS.set('waad.ref', null); }
      await db.upd('companies', { id: 'eq.' + cid }, Object.assign(profileRow(f), { xfer_consent_at: new Date().toISOString() }, (f.name_en || '').trim() ? { name_en: f.name_en.trim() } : {})); await boot(); if (S.sub && S.sub.status === 'pending') return; location.hash = '#/welcome'; setTimeout(() => companyCodeBox(true), 400); }); } catch (er) { showErr('#cerr', er); } };
}

// approval is the normal way to start: the code is shown then, as it is to a company that starts at once (0366)
function codeAfterApproval() {
  const cid = S.cid, k = 'waad.codewait.' + cid; if (!cid || !has('owner') || LS.get(k) !== '1') return;
  const show = () => { if (S.cid !== cid || !S.session || LS.get(k) !== '1') return; if (document.querySelector('dialog[open]')) return void setTimeout(show, 1500); LS.set(k, null); companyCodeBox(true); };
  waadReady().then(() => setTimeout(show, 1200)).catch(() => {});
}

/* the company code employees sign in with: shown once on creation, and any time from settings / the welcome page */
function companyCodeBox(first) {
  const c = S.company || {}, link = location.origin + location.pathname + '?c=' + c.code, me = (S.session && S.session.user.email) || '';
  const msg = tr('رمز منشأتك في نظام وعد') + ' (' + c.name + '): ' + c.code + '\n' + tr('رابط دخول الموظفين') + ': ' + link + '\n' + tr('احتفظ بهذا الرمز؛ يدخل به موظفوك مع أرقامهم الوظيفية.');
  const mail = 'mailto:' + encodeURIComponent(me) + '?subject=' + encodeURIComponent(tr('رمز منشأتك في نظام وعد') + ' · ' + c.name) + '&body=' + encodeURIComponent(msg);
  const d = modal(first ? 'احفظ رمز منشأتك' : 'رمز المنشأة', `<p class="muted">${esc('هذا رمز منشأتك. يدخل به موظفوك مع أرقامهم الوظيفية، ولا يتكرر لأي منشأة أخرى.')}</p>
    <div style="text-align:center;margin:14px 0"><span class="code" id="ccv" style="font-size:30px;padding:8px 18px">${esc(c.code)}</span></div>
    <p class="small" style="text-align:center"><span class="muted">${esc('رابط دخول الموظفين')}:</span><br><span class="num" style="word-break:break-all">${esc(link)}</span></p>
    <div class="row" style="justify-content:center"><a class="btn pri" id="ccm" href="${esc(mail)}">${esc('أرسله إلى بريدي')}</a><button type="button" class="btn" id="ccc">${esc('نسخ الرمز والرابط')}</button>${waBtn('', msg, 'واتساب', 'btn wa')}</div>
    <p class="muted small" style="text-align:center">${esc('يفتح «أرسله إلى بريدي» برنامج البريد برسالة جاهزة إلى')} <span class="num">${esc(me)}</span> · ${esc('اضغط إرسال فيها. تجده دائما في «إعدادات المنشأة».')}</p>
    ${first ? `<label class="row small" style="justify-content:center;gap:6px;margin-top:6px"><input type="checkbox" id="ccok"> ${esc('حفظت رمز المنشأة')}</label>` : ''}`, first ? { ok: 'متابعة', onOk: async () => { if (!$('#ccok').checked) throw new Error('احفظ الرمز أولا (أرسله لبريدك أو انسخه)، ثم ضع العلامة'); } } : {});
  $('#ccc', d).onclick = async ev => { try { await navigator.clipboard.writeText(msg); ev.target.textContent = tr('نُسخ ✓'); } catch (er) { toast('تعذر النسخ، انسخ الرمز من الشاشة'); } };
  $('#ccm', d).addEventListener('click', () => { if ($('#ccok', d)) $('#ccok', d).checked = true; });
  if (first) { $('#mx', d).hidden = true; if ($('#mc', d)) $('#mc', d).hidden = true; const keep = ev => ev.preventDefault(); d.addEventListener('cancel', keep); d.addEventListener('close', () => d.removeEventListener('cancel', keep), { once: true }); }
  return d;
}

/* ===== boot & context ===== */
// everything the start needs, asked for in ONE round (each round trip to the server costs ~0.2 s from Riyadh, ~0.6 s on a slow line;
// speed review 2026-12-19: the start used five rounds one after the other). On a start the database answers the same reads in one
// request (app_start, 0295, see bootCalls); this is the same thing as separate requests: switching company, a failed app_start, the demo.
function ctxFetch(c) {
  const cid = c.company_id, emp = c.employee_id, me1 = S.session && S.session.user && S.session.user.id;
  const roles = new Set(c.roles && c.roles.length ? c.roles : [c.role]);
  const fr = ['accountant', 'storekeeper', 'manager', 'employee'].filter(r => roles.has(r));   // jobs whose permissions HR sets (0111, 0112)
  const q = (t, extra) => me1 ? db.get(t, Object.assign({ company_id: 'eq.' + cid, user_id: 'eq.' + me1, select: 'user_id' }, extra || {})).catch(() => []) : Promise.resolve([]);
  const all = Promise.all([db.get('companies', { id: 'eq.' + cid }),
    db.get('company_subscriptions', { company_id: 'eq.' + cid }).catch(() => []), db.rpc('my_renewal', { p_company: cid }).catch(() => null),   // 0292: grace / read-only phase
    fr.length ? db.get('finance_permissions', { company_id: 'eq.' + cid, role: 'in.(' + fr.join(',') + ')', select: 'perm' }) : [],
    emp ? db.get('employees', { id: 'eq.' + emp }) : [], emp ? Promise.all([db.get('petty_funds', { employee_id: 'eq.' + emp, select: 'id', limit: 1 }).catch(() => []), db.get('corp_card_txns', { employee_id: 'eq.' + emp, select: 'status', limit: 300 }).catch(() => [])]).then(([a, b]) => { a.cards = b; return a; }) : [],
    emp ? db.rpc('my_team', { p_company: cid }).then(r => (r || []).filter(e => onJob(e)).slice(0, 1)).catch(() => []) : [],
    // the group this account owns (0140/0141): adds «المجموعة» under the dashboard once known
    c.group_id ? db.rpc('my_group').then(g => g || db.rpc('my_group_read', { p_company: cid })).catch(() => null) : null,   // 0320: or the group this account reads as its accountant
    // the plan (0172): reports by e-mail, the interactive report, forecasts, branches, groups and the API are in «ريادة»
    db.rpc('my_plan', { p_company: cid }).catch(() => null),
    db.get('custom_fields', { company_id: 'eq.' + cid, order: 'sort,created_at' }).catch(() => []),   // custom.js cfDefs
    emp ? db.rpc('my_time_projects', { p_company: cid }).catch(() => []) : [], emp ? db.rpc('my_deliveries', { p_company: cid }).catch(() => []) : [],
    // the user's extra rights (0214 delegations, 0225 IT, 0226 legal, 0227 governance teams, 0287 GRC teams, resolutions assigned to him, 0290 support teams)
    q('dept_delegations', { select: 'perm,granted_at,granted_by_name', or: '(until.is.null,until.gte.' + today() + ')' }), q('it_team'), q('legal_team'), q('gov_team'),
    emp ? db.get('gov_resolutions', { owner_emp: 'eq.' + emp, status: 'in.(open,in_progress)', select: 'id' }).catch(() => []) : [], q('gov_members', { select: 'id' }),
    emp ? db.get('cs_team_members', { employee_id: 'eq.' + emp, active: 'is.true', select: 'team_id' }).catch(() => []) : [], q('grc_team', { select: 'area' }),
    // ZATCA on (read by everyone who may post invoices; empty for the others under RLS) and the menu preferences (fit.js fitLoad, 0293)
    db.get('zatca_settings', { company_id: 'eq.' + cid, select: 'enabled' }).catch(() => []), db.get('zatca_units', { company_id: 'eq.' + cid, enabled: 'is.true', select: 'branch_id' }).catch(() => []),
    ADMIN || DEMO ? null : db.get('nav_prefs', { company_id: 'eq.' + cid }).catch(() => []), ADMIN || DEMO ? null : db.rpc('solo_info', { p_company: cid }).catch(() => null),
    ADMIN || DEMO ? null : db.rpc('team_access', { p_company: cid }).catch(() => null),
    ADMIN || DEMO ? null : db.rpc('fp_mine', { p_company: cid }).catch(() => null),
    ADMIN || DEMO || [...roles].every(r => r === 'employee') && !(c.perms || []).length ? null : db.rpc('my_branch_scope', { p_company: cid }).catch(() => null)]);   // 0367: limited to branches?   // 0307: which board and legal records I write or read
  all.catch(() => {}); return all;   // awaited (and its error handled) in loadContext()
}
let ctxSpec = null;   // {c, p}: the context app_start sent with my_companies (bootCalls); loadContext uses it for that same entry
const ctxSame = (a, b) => !!a && !!b && JSON.stringify(a) === JSON.stringify(b);
// 0307: who reads the board's and the legal team's records (the teams, and the owner to read); before the answer arrives, as it was
const govR = () => S.ta ? !!S.ta.gov_r : has('owner', 'admin') || !!S.govTeam;
const legalR = () => S.ta ? !!S.ta.legal_r : has('owner', 'admin') || !!S.legalTeam;
async function loadContext(pre) {
  S.companies = pre || await db.rpc('my_companies');
  if (!S.companies.length) { ctxSpec = null; return false; }
  let c = S.companies.find(x => x.company_id === S.cid) || S.companies[0];
  const spec = ctxSpec; ctxSpec = null;
  // 0384: a subsidiary he looks into is opened first (the visit is noted, then its records answer); refused, it says why and his own company opens
  const isV = x => (x.roles || []).includes('viewer'); S.view = null;
  if (isV(c)) { try { S.view = Object.assign(await db.rpc('group_view_open', { p_company: c.company_id }), { day: today() }); } catch (e) { if (e.status === 401) throw e; const own = S.companies.find(x => !isV(x)); if (!own) throw e; toast(e.message); c = own; } }
  const raw = await (spec && ctxSame(spec.c, c) ? spec.p : ctxFetch(c));
  S.cid = c.company_id; LS.set('waad.cid', S.cid); companyReset(); S.role = c.role; S.roles = new Set(c.roles && c.roles.length ? c.roles : [c.role]); S.emp = c.employee_id; S.mustChange = !!c.must_change_password; if (c.code) { LS.set('waad.ccode', c.code); LS.set('waad.cname', c.name); }
  // next time the sign-in page opens on the right tab: employee for an account signed in with company code + employee number, management for e-mail or Google sign-in
  if (S.session && S.session.user && S.session.user.email) LS.set('waad.authtab', /@staff\.waad\.app$/i.test(S.session.user.email) ? 'staff' : 'in');
  const [[co], [sub], rn, fp, me, pf, team, grp, plan, cf, prj0, dlv0, dg, itq, lgq, gvq, rs, bm, csq, grc, zs, zu, navp, solo, ta] = raw;
  S.ta = ta || null;
  S.fp = raw.length > 25 ? raw[25] : ADMIN || DEMO ? null : await db.rpc('fp_mine', { p_company: S.cid }).catch(() => null);   // 0358: what the owner hid from me
  S.lim = !!(raw[26] && raw[26].limited); if (raw[26]) cache.brScope = raw[26];   // 0367: limited to branches: the screens of the whole company leave the menu
  S.renew = rn; S.cf = cf || [];
  S.company = co; S.sub = sub || null; S.group = grp; idleRule(co);
  S.plan = plan; S.premium = !S.plan || S.plan.premium !== false; S.open = (S.plan && S.plan.open) || null;   // 0242: which departments the plan opens   // null unless this account owns the group
  S.perms = new Set(); S.deleg = []; S.itTeam = false; S.csTeam = false; S.legalTeam = false; S.govTeam = false; S.myRes = 0;
  (c.perms || []).forEach(p => S.perms.add(p));
  if (!(c.perms || []).length) fp.forEach(p => S.perms.add(p.perm));   // personal permissions, when set, replace the role's defaults
  dg.forEach(x => { S.perms.add(x.perm); S.deleg.push(x); });
  S.grc = new Set(grc.map(x => x.area));   // 0287: audit / risk / compliance / case-handling teams
  S.itTeam = !!itq.length; S.legalTeam = !!lgq.length; S.govTeam = !!gvq.length; S.myRes = rs.length; S.boardMember = bm.length > 0;   // 0234: board portal
  S.csTeam = csq.length > 0;
  S.fitPre = navp ? { cid: S.cid, rows: navp, solo } : null;   // fit.js fitLoad takes it instead of asking again
  S.myEmp = me[0] || null;
  S.hasPetty = pf.length > 0; S.hasTeam = team.length > 0;
  S.myCard = pf.cards && pf.cards.length ? pf.cards.filter(x => x.status === 'new').length || -1 : 0;   // 0320: «بطاقة الشركة» once a card line was given to me
  const modIn = m => !S.sub || (S.sub.modules || []).includes(m);
  const myPrj = modIn('proj') ? prj0 || [] : [], myDlv = modIn('sales') ? dlv0 || [] : [];
  S.drv = myDlv.length > 0;   // «توصيلاتي» for an employee who has deliveries (0163)
  waadReady().then(() => typeof offCtxSave === 'function' && setTimeout(offCtxSave, 0));   // what the offline screen needs next time (0166)
  S.myTime = myPrj.length > 0; S.myPM = myPrj.some(p => p.manager);   // «ساعات عملي» and the manager of a project (0123, 0125)
  // linked = the company's unit or any branch's unit (0139)
  S.zatcaOn = isFin() && (!!(zs[0] && zs[0].enabled) || zu.length > 0);
  if (S.zatcaOn) zatcaKick();
  if (!loadContext.zt) loadContext.zt = setInterval(() => { if (S.zatcaOn && S.session && navigator.onLine !== false) zatcaKick(); }, 10 * 60000);   // 0306: what waits goes again every 10 minutes while the system is open
  return true;
}
// Google / Microsoft sign-in for owners and admins (e-mail accounts, not staff numbers; on the staff screen too, labelled «دخول الإدارة»).
// The buttons appear only for the providers
// switched on in Supabase (Authentication → Providers, docs/SSO.md); Supabase returns to the app with #access_token=…, which
// authFromLink below already takes. Not inside the iPhone shell: Google refuses sign-in in embedded web views.
// Google / Microsoft buttons: drawn at once from the providers remembered on this device, then checked against the server
// (the settings request alone took a moment, so the button used to appear late)
async function ssoButtons(el, tab) {
  if (ADMIN || window.Capacitor) return;
  const known = LS.get('waad.sso');
  if (Array.isArray(known)) ssoDraw(el, tab, known);
  const st = await ssoSettings();
  if (!st) return;   // offline or the server did not answer: keep what was drawn
  const ex = st.external || {}, on = ['google', 'azure'].filter(k => ex[k]);
  LS.set('waad.sso', on);
  if (!known || on.join() !== known.join()) ssoDraw(el, tab, on);
}
let ssoReq = null;   // one settings request per page load, shared by every sign-in screen
function ssoSettings() {
  return ssoReq || (ssoReq = fetch(CFG.url + '/auth/v1/settings', { headers: { apikey: CFG.key } }).then(r => r.ok ? r.json() : null).catch(() => null)
    .then(st => { if (!st) ssoReq = null; return st; }));
}
function ssoDraw(el, tab, on) {
  if (!el.isConnected) return;
  const ps = [['google', 'Google', '<path d="M21.6 12.2c0-.7-.1-1.4-.2-2H12v3.8h5.4a4.6 4.6 0 0 1-2 3v2.5h3.2c1.9-1.7 3-4.3 3-7.3z" fill="#4285F4"/><path d="M12 22c2.7 0 5-.9 6.6-2.4l-3.2-2.5c-.9.6-2 1-3.4 1-2.6 0-4.8-1.8-5.6-4.1H3.1v2.6A10 10 0 0 0 12 22z" fill="#34A853"/><path d="M6.4 14c-.2-.6-.3-1.3-.3-2s.1-1.4.3-2V7.4H3.1a10 10 0 0 0 0 9.2z" fill="#FBBC05"/><path d="M12 5.9c1.5 0 2.8.5 3.8 1.5l2.8-2.8A10 10 0 0 0 3.1 7.4L6.4 10c.8-2.3 3-4.1 5.6-4.1z" fill="#EA4335"/>'],
    ['azure', 'Microsoft', '<path d="M3 3h8.5v8.5H3z" fill="#F25022"/><path d="M12.5 3H21v8.5h-8.5z" fill="#7FBA00"/><path d="M3 12.5h8.5V21H3z" fill="#00A4EF"/><path d="M12.5 12.5H21V21h-8.5z" fill="#FFB900"/>']].filter(p => on.includes(p[0]));
  if (!ps.length) { el.innerHTML = ''; return; }
  const back = location.origin + location.pathname;
  el.innerHTML = `<div class="row" style="align-items:center;gap:8px;margin:14px 0 10px"><span style="flex:1;border-top:1px solid var(--line)"></span><span class="muted small">${esc(tr('أو'))}</span><span style="flex:1;border-top:1px solid var(--line)"></span></div>
    ${ps.map(([k, n, svg]) => `<a class="btn full" data-sso="${k}" href="${esc(CFG.url + '/auth/v1/authorize?provider=' + k + (k === 'azure' ? '&scopes=email' : '') + '&redirect_to=' + encodeURIComponent(back))}" style="margin-top:6px;gap:8px;justify-content:center">
      <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true">${svg}</svg>${esc(tr('المتابعة بحساب'))} ${n}</a>`).join('')}
    ${tab === 'up' ? `<p class="muted small" style="margin:8px 0 0">${esc(tr('بالمتابعة توافق على الشروط والأحكام وسياسة الخصوصية.'))}</p>` : ''}`;
  el.querySelectorAll('[data-sso]').forEach(a => a.addEventListener('click', authPending));
}
// WAD-30: a sign-in this browser started (recovery / confirmation e-mail, Google / Microsoft) leaves a mark for 24 hours (the e-mail
// link opens in a new tab, so not sessionStorage). A link carrying a token without that mark never silently replaces a session
// already open here: a different account is only taken after the person agrees, with its e-mail shown.
const authPending = () => LS.set('waad.auth_pending', Date.now());
const authPendingTake = () => { const t = +LS.get('waad.auth_pending') || 0; LS.set('waad.auth_pending', null); return t > 0 && Date.now() - t < 864e5; };
// links from auth emails (password recovery, sign-up confirmation) come back as #access_token=…&type=… or #error=…
async function authFromLink() {
  const h = location.hash || '';
  if (!/(^#|&)(access_token|error_code|error)=/.test(h)) return null;
  const p = new URLSearchParams(h.slice(1));
  history.replaceState(null, '', location.pathname + location.search);
  if (!p.get('access_token')) return { error: p.get('error_code') === 'otp_expired' ? 'انتهت صلاحية الرابط أو استُخدم من قبل، اطلب رابطا جديدا' : 'الرابط غير صالح، اطلب رابطا جديدا' };
  const tok = p.get('access_token'), started = authPendingTake();
  let u = null;
  try { const r = await fetch(CFG.url + '/auth/v1/user', { headers: { apikey: CFG.key, Authorization: 'Bearer ' + tok } }); if (r.ok) u = await r.json(); } catch (e) {}
  if (!u || !u.id) return { error: 'الرابط غير صالح، اطلب رابطا جديدا' };
  const cur = S.session && S.session.user;
  if (S.session && !started && !(cur && cur.id === u.id)
    && !confirm(tr('هذا الرابط يفتح وعد بحساب') + ' ' + (u.email || u.phone || '?') + '\n' + tr('بدل الحساب المفتوح الآن على هذا الجهاز. متابعة؟'))) return null;
  setSession({ access_token: tok, refresh_token: p.get('refresh_token'), expires_in: +p.get('expires_in') || 3600, user: u });
  return { type: p.get('type') };
}
// the landing page links to app/?start=signup (new company) or ?start=signin (owner/admin e-mail login)
function startTab() {
  const q = new URLSearchParams(location.search), t = { signup: 'up', signin: 'in', staff: 'staff' }[q.get('start')];
  if (/^[0-9A-Fa-f]{7}$/.test(q.get('ref') || '')) { LS.set('waad.ref', q.get('ref').toUpperCase()); q.delete('ref'); history.replaceState(null, '', location.pathname + (q.toString() ? '?' + q : '') + location.hash); }   // «ادعُ منشأة» (0115)
  if (t === 'up') try { sessionStorage.setItem('waad.newco', '1'); } catch (e) { /* private mode */ }   // 0351: came to open a company, not to join one
  if (q.has('start')) { q.delete('start'); history.replaceState(null, '', location.pathname + (q.toString() ? '?' + q : '') + location.hash); }
  return t;
}
/* the owner's idle limit (0210, NCA CCC 2-2-P-1-2): no use for that many minutes signs this device out. Every tab shares the
   last-activity time, so working in one tab keeps the others signed in; a device reopened after the limit starts signed out. */
const IDLE = { last: 0 };
function idleTouch() { const n = Date.now(); if (n - IDLE.last > 15000) { IDLE.last = n; LS.set('waad.act', n); } }
['pointerdown', 'keydown', 'wheel', 'touchstart', 'scroll'].forEach(ev => addEventListener(ev, idleTouch, { passive: true, capture: true }));
// 0426: on by itself for the management accounts (anyone who is more than a plain employee): 30 minutes. That rule spares the screens made to
// stay open (till, kitchen, customer display), a device without a connection (nobody could sign in again) and one that asks for the
// fingerprint or the face by itself (bio.js, after 15 minutes). A company's own rule for every user (scope «all») spares nothing
const IDLE_STAY = /^#\/(pos|posdisplay|kitchen)\b/;
function idleRule(co) {
  const m = co && co.idle_minutes || null, mg = !!co && co.idle_scope === 'mgmt'; LS.set('waad.idlem', mg ? 1 : null);
  LS.set('waad.idle', DEMO || (mg && [...S.roles].every(r => r === 'employee')) ? null : m);
}
function idleLeft() {   // milliseconds left, null = no limit here
  const m = +LS.get('waad.idle') || 0, a = +LS.get('waad.act') || 0; if (!(m > 0 && S.session && a)) return null;
  if (LS.get('waad.idlem') && (IDLE_STAY.test(location.hash) || navigator.onLine === false || (typeof bioMine === 'function' && bioMine()))) return null;
  return m * 60000 - (Date.now() - a);
}
function idleOver() { const l = idleLeft(); return l != null && l < 0; }
async function idleOut() { const m = LS.get('waad.idle'); await authApi.signOut(); authView(undefined, tr('خرجت تلقائيا بعد') + ' ' + m + ' ' + tr('دقيقة دون استخدام، كما حددت منشأتك')); }
addEventListener('hashchange', idleTouch);
setInterval(() => { const l = idleLeft(); if (l == null) return; if (l < 0) idleOut(); else if (l < 60000) toast(tr('سيخرج النظام خلال دقيقة لعدم الاستخدام. اضغط في أي مكان لتكمل.')); }, 30000);
/* «تذكر دخولي»: on by default; off = the sign-in ends when the browser closes */
const rememberBox = () => `<label class="row small" style="gap:6px;margin-top:10px"><input type="checkbox" name="remember" checked style="width:auto"> <span>${esc(tr('تذكر دخولي على هذا الجهاز'))}</span></label>`;
function rememberSet(on) { LS.set('waad.noremember', on ? null : 1); try { sessionStorage.setItem('waad.live', '1'); sessionStorage.setItem('waad.unlocked', '1'); } catch (e) {} }
// the person's language on the server (0247), so phone notifications reach them in it: sent once per change, never blocks the screen
function myLangSave() { const l = XL || LANG, k = l + ':' + ((S.session && S.session.user && S.session.user.id) || ''); if (!S.session || ADMIN || LS.get('waad.mylang') === k) return;
  db.rpc('set_my_lang', { p_lang: l }).then(() => LS.set('waad.mylang', k)).catch(() => {}); }
// another company (switching, joining, a new one): nothing kept from the one before (the 2026-12-14 trial: the parent's employees,
// warehouses, cost centres and currencies showed in a sister company and a bill was sent with the parent's warehouse)
let CACHE_CID;
function companyReset() {
  if (CACHE_CID === S.cid) return; CACHE_CID = S.cid;
  Object.keys(cache).forEach(k => delete cache[k]);
  if (typeof MEMBER_NAMES !== 'undefined') MEMBER_NAMES = null;
  S.finStaff = null; S.grcMine = 0; S.myInit = 0;   // 0327: initiatives I own (gov27.js gov27Notifs)   // «زائدة» 2026-12-22: the company's own menu flags (financemore.js finNotifs, grc.js grcNotifs)
  if (typeof AS_HRD !== 'undefined') AS_HRD = null;
}
// the start in one request (0295 app_start): two-step state, platform admin, the companies and the chosen company's context. If it
// fails (an older database, the demo's recorded answers, a network error) the three separate requests of before answer instead.
function bootCalls() {
  ctxSpec = null;
  const sep = () => Promise.all([db.rpc('mfa_state').catch(() => null), db.rpc('is_platform_admin').catch(() => false), db.rpc('my_companies').catch(e => { if (e.status === 401) throw e; return null; })]);
  const p = (ADMIN || DEMO ? Promise.reject(new Error('sep')) : db.rpc('app_start', { p_company: S.cid || null })).then(r => {
    if (!r || !Array.isArray(r.comps)) throw new Error('app_start');
    if (r.c && Array.isArray(r.ctx) && r.ctx.length === 24) ctxSpec = { c: r.c, p: Promise.resolve(r.ctx) };
    return [r.mfa || null, !!r.plat, r.comps];
  }).catch(e => { if (e && e.status === 401) throw e; ctxSpec = null; return sep(); });
  p.catch(() => {}); return p;   // awaited (and its error handled) in boot(); never an unhandled rejection meanwhile
}
async function boot() {
  // the English dictionary is a part loaded on demand (build.py): English screens wait for it, Arabic ones load it right behind
  // (speed 2026-12-14: an Arabic screen no longer loads it at start, 259 KB; it comes 15 s later, and a bilingual print asks for it itself)
  if (typeof EN_OK !== 'undefined' && !EN_OK) { if (LANG === 'en' || XL) { await needChunk('en').catch(() => {}); applyLang(); } else setTimeout(() => needChunk('en').catch(() => {}), 15000); }
  // workers' languages: one part per language loaded on demand (build.py): the screens (xl_ur…) before the first screen; Rasheed, help, guide,
  // forms and legal texts (akx_ur…, ~1 MB) behind it, awaited only by the screens that read them (AKX_ROUTES, route())
  if (XL) { await needChunk('xl_' + XL).catch(() => {}); applyLang(); needChunk('akx_' + XL).catch(() => {}); }
  if (!S.session && !ADMIN && !window.Capacitor) ssoSettings();   // start asking for the sign-in providers while the page loads
  try { if (LS.get('waad.noremember') && S.session && !sessionStorage.getItem('waad.live')) setSession(null); } catch (e) {}
  if (idleOver()) return idleOut();
  const link = await authFromLink();
  if (link && link.error) return authView('in', link.error);
  if (link && link.type === 'recovery') return changePasswordView('recovery');
  // before the rest of the page has arrived (build.py: two parts) only this file's work goes on: a signed-out visitor on a plain address
  // gets the sign-in screen, a signed-in person's first calls go out (below). Token links, the privacy/terms pages, the law-firm sign-in,
  // a device offline or locked by fingerprint, and every screen wait for the rest
  const pre = S.session && !waadReadyOk ? bootCalls() : null;
  if (!waadReadyOk && (/^#\/[a-z]+\/[0-9a-f]{32}/i.test(location.hash) || /^#\/(s|jobs|careers)\//.test(location.hash) || /^#\/(privacy|terms)\b/.test(location.hash) || LS.get('waad.authtab') === 'firm' || (S.session && (!navigator.onLine || LS.get('waad.bio'))))) await waadReady();
  if (typeof portalToken === 'function' && portalToken()) return portalView(portalToken());   // a customer's private link: no sign-in
  if (typeof careersToken === 'function' && careersToken()) return careersView(careersToken());
  if (typeof quoteToken === 'function' && quoteToken()) return quotePublicView(quoteToken());   // a customer answers a quotation: no sign-in
  if (typeof csatToken === 'function' && csatToken()) return csatPublicView(csatToken());   // a customer rates the service: no sign-in
  if (typeof slToken === 'function' && slToken()) return slView(slToken());   // 0370: the settlement of whoever has left: no sign-in
  if (typeof hrlToken === 'function' && hrlToken()) return hrlView(hrlToken());   // 0297: a candidate's offer, test, interview booking or consent: no sign-in
  if (typeof hcToken === 'function' && hcToken()) return csHelpView(hcToken());   // 0290: the company's public help page: no sign-in
  if (typeof gpToken === 'function' && gpToken()) return gpPublicView(gpToken());
  if (typeof rlToken === 'function' && rlToken()) return rlPublicView(rlToken());   // 0333: an outside recipient opens the report sent to him
  if (typeof speakupToken === 'function' && speakupToken()) return speakupView(speakupToken());   // 0287: the anonymous reporting channel   // 0237: an external board member's private link
  if (typeof discToken === 'function' && discToken()) return discPublicView(discToken());   // 0307: the register of disclosures, for shareholders
  if (typeof vqToken === 'function' && vqToken()) return vqPublicView(vqToken());   // 0307: a supplier answers his questionnaire
  if (typeof csignToken === 'function' && csignToken()) return csignPublicView(csignToken());   // 0237: the other party signs a contract
  if (typeof lfToken === 'function' && lfToken()) return lfPublicView(lfToken());   // 0239: a partner law firm answers a company's request
  if (typeof lfSetupToken === 'function' && lfSetupToken()) return lfSetupView(lfSetupToken());   // 0240: a firm's manager makes the first account
  if (typeof bookToken === 'function' && bookToken()) return bookPublicView(bookToken());   // a customer books an appointment: no sign-in
  if (typeof kioskToken === 'function' && kioskToken()) return kioskView(kioskToken());   // the attendance kiosk on a tablet: no sign-in
  if (typeof ppToken === 'function' && ppToken()) return projectPortalView(ppToken());   // a customer follows his project: no sign-in
  if (typeof rfqToken === 'function' && rfqToken()) return rfqPublicView(rfqToken());   // a supplier answers a request for quotation: no sign-in
  if (typeof supRegToken === 'function' && supRegToken()) return supRegView(supRegToken());   // 0288: a supplier registers: no sign-in
  if (typeof supPortalToken === 'function' && supPortalToken()) return supPortalView(supPortalToken());   // 0288: a supplier's private portal
  if (typeof docShareToken === 'function' && docShareToken()) return docShareView(docShareToken());
  if (typeof verifyToken === 'function' && verifyToken()) return verifyView(verifyToken());   // 0330: the QR on a printed letter: no sign-in   // 0303: a document sent as a private link: no sign-in
  if (typeof mkxToken === 'function' && mkxToken()) return mkxPublicView(mkxToken());   // 0329: unsubscribe link, event registration: no sign-in
  if (typeof coToken === 'function' && coToken()) return coPublicView(coToken());   // a customer approves a change order: no sign-in   // the company's public careers page: no sign-in
  if (!S.session) return typeof legalHash === 'function' && legalHash() ? legalOpen(legalHash()) : authView(startTab());   // legal.js: the rest of the page (a privacy/terms address waited for it above)
  if (!navigator.onLine && typeof offlineView === 'function' && offCtx()) return offlineView();   // no connection: the offline start screen (0166)
  if (!ADMIN && typeof bioGate === 'function' && bioGate()) return;
  try {
    // startup calls that do not depend on each other go out together (each round trip to the server costs ~0.2 s)
    const [mfa, plat, comps] = await (pre || bootCalls());
    S.mfa = mfa; S.platform = plat;
    // the usual case (a company, no sign-in step left) reads the company's context while the rest of the page arrives; everything
    // else, and every screen, waits for it
    let ctxP = null;
    if (!waadReadyOk) {
      if (!ADMIN && !(mfa && (mfa.enrolled ? mfa.aal !== 'aal2' : mfa.required)) && (comps || []).length && !(S.platform && /^#\/platform/.test(location.hash))) { ctxP = loadContext(comps); ctxP.catch(() => {}); }
      // the home page is in the first part (home.js): in the usual case it opens without waiting for the rest (speed review 2026-12-19)
      if (!ctxP || !homeHash()) await waadReady();
    }
    myLangSave();
    if (mfa && mfa.enrolled && mfa.aal !== 'aal2') return mfaChallengeView();
    // 0359: the lock is one company's: only the company about to open counts, and my other companies stay a tap away
    if (!ADMIN && mfa && mfa.lock && mfa.lock.locked) { const by = mfa.lock.companies || {}, all = comps || [], cur = all.find(x => x.company_id === S.cid) || all[0];
      if (cur && by[cur.company_id]) return lockedView({ minutes: by[cur.company_id], name: cur.name, others: all.filter(x => !by[x.company_id]) }); }
    if (!ADMIN && mfa && mfa.required && !mfa.enrolled) return mfaRequiredView();
    if (LS.get('waad.terms')) { S.termsJust = LS.get('waad.terms'); db.rpc('accept_terms', { p_version: LS.get('waad.terms') }).catch(() => {}); LS.set('waad.terms', null); }
    if (ADMIN) {
      if (!S.platform) return (await db.rpc('platform_needs_mfa').catch(() => false)) ? adminMfaView() : notAdminView();
      const me = await db.rpc('platform_admin_me').catch(() => null); S.pme = me || {};
      return me && me.must_change ? changePasswordView(true) : platformView();
    }
    if (S.platform && (/^#\/platform/.test(location.hash) || !(comps || []).length)) { location.href = ADMIN_URL; return; }
    // a Waad team account (username sign-in) never gets a company: it belongs on the admin site
    if (!(comps || []).length && /@admin\.waad\.app$/i.test((S.session.user || {}).email || '')) { location.href = ADMIN_URL; return; }
    // 0240: a partner law firm's lawyer has no company: the law firms' portal
    if (!(comps || []).length && typeof firmPortal === 'function' && /@firm\.waad\.app$/i.test((S.session.user || {}).email || '')) {
      const fm = await db.rpc('law_firm_me').catch(() => null);
      if (!fm) { await authApi.signOut().catch(() => {}); return authView('firm', tr('هذا الحساب موقوف، تواصل مع مدير مكتبك')); }
      S.officeKind = fm.kind; return fm.must_change ? changePasswordView(true) : firmPortal(fm); }
    if (!(comps || []).length && await db.rpc('my_ended').catch(() => false)) return endedView(await db.rpc('account_delete_ended').catch(() => null));
    // an external auditor (0208) has no company of his own: his read-only portal instead of creating a company
    if (!(comps || []).length && typeof auditorPortal === 'function') { const au = await db.rpc('my_audit_access').catch(() => []); if (au && au.length) return auditorPortal(au); S.audEnded = await db.rpc('my_audit_ended').catch(() => null); }
    if (!(await (ctxP || loadContext(comps)))) return onboardView();
    setTimeout(() => pushNativeEnable(true), 1500);   // the store apps keep their device token current
    if (S.mustChange) return changePasswordView(true);
    if (S.sub && S.sub.status === 'pending') return pendingView();
    if (/[?&]waadpay=/.test(location.search)) setTimeout(() => waadReady().then(() => cardReturn()).catch(() => {}), 600);   // 0230: back from Moyasar
  } catch (e) {
    if (e.status === 401) { setSession(null); return authView('in', 'انتهت الجلسة، سجّل الدخول مجددا'); }
    $('#app').innerHTML = `<div class="auth"><div class="abox">${brand()}<div class="card"><div class="err">${esc(e.message)}</div><button class="btn" data-ia="boot">إعادة المحاولة</button></div></div></div>`; return;
  }
  shell(); route(); codeAfterApproval();
  waadReady().then(() => typeof termsGate === 'function' && termsGate()).catch(() => {});   // 0313: changed terms are accepted once after sign-in (legal.js)
  // the home page opened before the rest of the page: the menu (activity order, renewal links), the subscription strip and Rasheed's
  // button draw again once it has landed
  if (!waadReadyOk) waadReady().then(() => { if (!$('#nav')) return; drawNav(); drawSubBar(); });
}

/* ===== packages: which modules this company's subscription opens (the database enforces the same rule) ===== */
// about the company, asked at sign-up and editable in settings (seen by the Waad team)
const SIZE_B = { '1-10': 'من 1 إلى 10 موظفين', '11-50': 'من 11 إلى 50 موظفا', '51-200': 'من 51 إلى 200 موظف', '200+': 'أكثر من 200 موظف' };   // words, so the range never reads backwards in Arabic
const INDUSTRY = { trade: 'تجارة', contracting: 'مقاولات', services: 'خدمات', food: 'مطاعم وأغذية', industry: 'صناعة', health: 'صحة', education: 'تعليم وتدريب', tech: 'تقنية', realestate: 'عقار', transport: 'نقل وخدمات لوجستية', hospitality: 'ضيافة وسياحة', nonprofit: 'قطاع غير ربحي', other: 'أخرى' };   // 0293: four more
const HEARD = { whatsapp: 'واتساب', google: 'جوجل', friend: 'صديق أو معارف', x: 'إكس (تويتر)', linkedin: 'لينكدإن', instagram: 'إنستقرام', snapchat: 'سناب شات', tiktok: 'تيك توك', event: 'معرض أو فعالية', other: 'أخرى' };
const SA_CITIES = ['الرياض', 'جدة', 'مكة المكرمة', 'المدينة المنورة', 'الدمام', 'الخبر', 'الظهران', 'الأحساء', 'القطيف', 'الجبيل', 'الطائف', 'تبوك', 'بريدة', 'عنيزة', 'حائل', 'أبها', 'خميس مشيط', 'جازان', 'نجران', 'الباحة', 'سكاكا', 'عرعر', 'ينبع', 'حفر الباطن'];
const selOpts = (map, v, blankTxt) => (blankTxt ? `<option value="">${esc(tr(blankTxt))}</option>` : '') + Object.entries(map).map(([k, t]) => opt(k, tr(t), v)).join('');
function profileFields(co = {}, withCity = true) {
  return `${field('جوال المالك', inp('owner_phone', co.owner_phone, 'dir="ltr" inputmode="numeric" maxlength="10" placeholder="05XXXXXXXX" required'))}
    ${withCity ? field('المدينة', inp('city', co.city, 'list="sacities" required') + `<datalist id="sacities">${SA_CITIES.map(c => `<option value="${esc(c)}">`).join('')}</datalist>`) : ''}
    ${field('عدد الموظفين', `<select name="size_band" required>${selOpts(SIZE_B, co.size_band, 'اختر')}</select>`)}
    ${field('نشاط المنشأة', `<select name="industry" required>${selOpts(INDUSTRY, co.industry, 'اختر')}</select>`)}
    ${field('كيف تعرفت على وعد؟', `<select name="heard_from">${selOpts(HEARD, co.heard_from, 'اختر (اختياري)')}</select>`)}`;
}
const profileErr = (f, needCity = true) => !/^05\d{8}$/.test((f.owner_phone || '').replace(/\s/g, '')) ? 'اكتب جوال المالك بالشكل 05XXXXXXXX'
  : (needCity && !(f.city || '').trim()) ? 'اكتب المدينة' : !f.size_band ? 'اختر عدد الموظفين' : !f.industry ? 'اختر نشاط المنشأة' : '';
const profileRow = f => Object.assign({ owner_phone: (f.owner_phone || '').replace(/\s/g, ''), size_band: f.size_band || null, industry: f.industry || null, heard_from: f.heard_from || null },
  'city' in f ? { city: (f.city || '').trim() || null } : {});
const MODULES = { hr: 'الموارد البشرية', finance: 'المالية والمحاسبة', sales: 'المبيعات', purch: 'المشتريات', stock: 'المخزون', proj: 'المشاريع' };
const MOD_ROUTES = {
  hr: ['mywork', 'jobsin', 'mypath', 'deptwork', 'jobshare', 'hirehelp', 'paymarket', 'safetyinsp', 'teamtoday', 'myteam', 'teamroster', 'teamdev', 'hrstart', 'safety', 'hrdash', 'compliance', 'onboarding', 'announcements', 'surveys', 'workforce', 'employees', 'grades', 'insurance', 'trainplan', 'traindisc', 'docs', 'att', 'attendance', 'roster', 'policies', 'leavecal', 'penalties', 'payroll', 'payslips', 'eos', 'nitaqat', 'travel', 'workflows', 'clearance', 'probation', 'grievances', 'exitresults', 'jobdesc', 'competencies', 'succession', 'payequity', 'salaryreview', 'ninebox', 'careerpaths', 'courses', 'mycourses', 'otbudget', 'expats', 'reviews', 'recruit', 'training', 'hrreports', 'org', 'letter', 'path', 'profile', 'requests'],
  sales: ['promos', 'restsetup', 'consumer', 'webchat', 'shoporders', 'rentals', 'fieldjobs', 'reps', 'tables', 'order', 'kitchen', 'fieldreps', 'techboard', 'trips', 'myvisits', 'mytrips', 'rebates', 'territories', 'recipes', 'channels', 'storelinks', 'audience', 'mailings', 'pr', 'content', 'consents', 'events', 'posdisplay', 'drivers', 'salesgoals', 'blankets', 'leadforms', 'custassets', 'creditlog', 'priceappr', 'custgroups', 'crmrules', 'salesmail', 'itemopts', 'backorders', 'salesset', 'branchsales', 'margins', 'fieldmap', 'commissions', 'giftcards', 'customer', 'quotes', 'orders', 'deliveries', 'sales', 'crm', 'crmlost', 'marketing', 'pos', 'recurring', 'agreements', 'dunning', 'pricelists', 'tickets', 'subscriptions', 'bookings', 'csat', 'forecast', 'mydeliveries', 'kb', 'rma', 'cscontracts', 'complaints', 'csdash', 'cssetup'],
  purch: ['purchappr', 'servcerts', 'pagreements', 'sopurch', 'shipments', 'intransit', 'icinbox', 'supscore', 'purchreq', 'porders', 'receipts', 'purchases', 'rfq', 'supinbox', 'landed', 'payrun', 'supqual', 'expedite', 'rts', 'itemsup', 'pplan', 'spendx', 'purchmatrix', 'catalog', 'committee'],
  stock: ['invwd', 'bins', 'picking', 'scalecodes', 'stockset', 'quality7', 'workcenters', 'oee', 'subcon', 'mfgsched', 'mfgcost', 'batchcerts', 'scmkpi', 'seasons', 'fcacc', 'safetystock', 'mps', 'sop', 'distplan', 'trreq', 'scmset', 'labels', 'items', 'warehouses', 'transfers', 'counts', 'expiry', 'reorder', 'serials', 'mfg', 'demand', 'consignment', 'quality', 'maintenance', 'holds', 'trace', 'stockfig', 'mfgplan', 'mycount', 'sitereqs', 'mfgexec', 'wip', 'bomver', 'mfgset', 'cyclecount', 'putaway', 'waves', 'myfloor'],
  finance: ['mybooks', 'dims', 'leases', 'ticketprov', 'storebooks', 'cards', 'mycards', 'lessor', 'segments', 'eps', 'contractrev', 'ecl', 'expensepolicy', 'payments', 'journal', 'reports', 'coa', 'bankrec', 'cheques', 'petty', 'mypetty', 'currencies', 'opening', 'assets', 'costcenters', 'budgets', 'periods', 'bankmatch', 'prepaid', 'monthclose', 'facilities', 'zakat', 'spend', 'deferred', 'wht', 'fxreval', 'allocation', 'ratios', 'leaveprov', 'scenarios', 'fs', 'eosprov', 'assetops', 'closetasks', 'subledger', 'books', 'auditpack', 'acctfirm', 'budgetctl', 'treasury', 'fxacct', 'mybudget', 'bankrules', 'netting', 'vendorrec'],
  proj: ['rd', 'projects', 'mytime', 'resources', 'resbook', 'pmo', 'projreq', 'mypmo'] };
// screens that belong to a section for the plan only: who may open them is decided by the screen itself (the employee who verifies a service, a field technician, a visitor-chat agent)
const PLAN_ONLY = new Set(['consumer', 'fieldjobs', 'kitchen', 'order', 'promos', 'rentals', 'reps', 'restsetup', 'shoporders', 'tables', 'webchat', 'pagreements', 'purchappr', 'servcerts', 'bins', 'oee', 'picking', 'quality7', 'scalecodes', 'stockset', 'workcenters', 'dims', 'leases', 'mybooks', 'ticketprov', 'rd']);
const VIEW_ONLY = { employees: 'hr_emp', docs: 'hr_emp', att: 'hr_att', leavecal: 'hr_att', payroll: 'hr_pay', penalties: 'hr_disc', reviews: 'hr_disc' };
function viewOnlyPage(path) { const r = String(path || '').split('/')[1]; if ((r === 'payroll' && hrCan('hr_pay_prep')) || (r === 'att' && hrCan('hr_att_edit'))) return false; return !!VIEW_ONLY[r] && !isHR() && !has('owner', 'admin', 'finance') && hrCan(VIEW_ONLY[r]); }
// a manager = the role, or simply having people who report to him (0305)
const isMgr = () => has('manager') || !!S.hasTeam;
function routeModule(h) {
  const p = String(h || '').split('?')[0].split('/'), r = p[1] || '';
  if (r === 'parties') return p[2] === 'supplier' ? 'purch' : 'sales';
  for (const [m, rs] of Object.entries(MOD_ROUTES)) if (rs.includes(r)) return m;
  return null;
}
// 0212 «ادفع بعد أول مسير صحيح»: until the first payroll run is approved the trial carries on, at most 21 days past its end (same rule as trial_live_until)
const trialEnd = s => !s || !s.trial_ends ? null : s.payroll_proven_on ? s.trial_ends : new Date(new Date(s.trial_ends + 'T12:00:00Z').getTime() + 21 * 864e5).toISOString().slice(0, 10);
const subLive = () => { const s = S.sub; if (!s || DEMO) return true;   // the public demo's recorded trial never ends
  if (S.renew && S.renew.phase) return ['live', 'grace'].includes(S.renew.phase);   // 0292: the grace period keeps everything open
  if (s.status === 'active') return !s.sub_ends || s.sub_ends >= today();
  if (s.status === 'trial') return !s.trial_ends || trialEnd(s) >= today();
  return false; };   // pending (waiting for Waad's approval) and suspended: closed
// a new company waits until the Waad team accepts it (admin site → المنشآت)
function pendingView() {
  const own = has('owner'); if (own && S.cid) LS.set('waad.codewait.' + S.cid, '1');   // 0366: on the first opening after the approval the owner is shown the company code
  $('#app').innerHTML = `<div class="auth"><div class="abox">${brand()}<div class="card"><h2>${esc(tr('وصلنا طلبك'))}</h2>
    <p>${esc(tr('سجّلنا منشأتك'))} «<b>${esc(S.company ? uN(S.company.name) : '')}</b>»${esc(tr('، وفريق وعد يتواصل معك خلال يوم عمل لتوقيع العقد وتفعيل حسابك. لا يُطلب منك أي دفع الآن.'))}</p>
    ${own && S.company && S.company.code ? `<p class="small">${esc(tr('رمز منشأتك'))}: <b class="code num" id="pcode">${esc(S.company.code)}</b> · ${esc(tr('احفظه، يدخل به موظفوك بعد التفعيل.'))}</p>` : ''}
    <div class="row" style="gap:8px;flex-wrap:wrap"><button class="btn pri" id="pchk">${esc(tr('تحقق مرة ثانية'))}</button>
      <a class="btn" href="${SITE_URL}contact.html#contact" target="_blank" rel="noopener">${esc(tr('تواصل معنا'))}</a><button class="btn" id="lo">${esc(tr('تسجيل الخروج'))}</button></div>
    ${S.companies.length > 1 ? `<p class="small" style="margin:12px 0 0">${esc(tr('منشآتك الأخرى'))}: ${S.companies.filter(c => c.company_id !== S.cid).map(c => `<button type="button" class="btn sm" data-pco="${c.company_id}">${esc(uN(c.name))}</button>`).join(' ')}</p>` : ''}</div>
    <p class="muted small" style="text-align:center">${langBtn('linkbtn')} · <a href="#" id="adb">${esc(tr('حذف حسابي'))}</a></p></div></div>`;
  $('#pchk').onclick = () => boot(); $('#adb').onclick = e => { e.preventDefault(); accountDeleteBox(S.cid); };   // 0363
  document.querySelectorAll('[data-pco]').forEach(b => b.onclick = () => afterRest(() => switchCompany(b.dataset.pco, '#/home')));
  $('#lo').onclick = async () => { await authApi.signOut(); authView(); };
  $('#lg').onclick = () => langPick();
}
const subRO = () => !!(S.renew && S.renew.phase === 'readonly');   // 0292: after the grace period: view, export and print, no saving
const modOn = m => !m || !S.sub || ((subLive() || subRO()) && (S.sub.modules || []).includes(m));

/* ===== shell & navigation ===== */
const VIEWS = {};       // '#/path' -> async (root, arg) => void
let NAVC = { approvals: 0 };
// who raises purchase requests, as purchase_allowed in the database (companies.purchase_requesters)
const mayBuy = () => { const w = (S.company || {}).purchase_requesters; return w === 'all' || !!S.hasTeam || has('owner', 'admin', 'finance', 'manager') || (w === 'selected' && !!(S.myEmp && S.myEmp.can_request_purchase)); };
const plainEmp = () => !has('owner', 'admin', 'hr', 'finance', 'manager', 'accountant', 'storekeeper');
// «زائدة» 2026-12-22: links that appear only with a task in them stay at the top of «خدماتي»
const NAV_TASK = new Set(['#/mytasks', '#/mygrc', '#/myres', '#/board', '#/mycount', '#/myfloor', '#/servcerts', '#/committee', '#/preboard', '#/mypetty', '#/attendance']);
// screens one activity needs (housing, day workers, pay abroad) and «الانتقال إلى وعد» after the first month: shown when the activity uses them,
// when the owner pins them («تظهر دائما» in #/fit) or while open; the address always opens them. NAV_ALL: #/fit lists every page.
let NAV_ALL = false;
const NAV_NICHE = { '#/housing': ['contracting', 'industry', 'transport', 'food', 'hospitality'], '#/dailypay': ['contracting', 'industry', 'food', 'hospitality'], '#/abroad': [], '#/migrate': [] };
const navNiche = h => NAV_ALL || (NAV_NICHE[h] || []).includes((S.company || {}).industry) || (typeof fitPinned === 'function' && fitPinned(h)) || location.hash.split('?')[0] === h
  || (h === '#/migrate' && !(S.company && S.company.created_at && Date.now() - new Date(S.company.created_at) > 31 * 864e5));
// «زائدة» 2026-12-22: parts of the system a company switches on or off (companies.uses_pos / uses_cs / uses_mfg, 0311); not chosen yet =
// by the business activity chosen at sign-up (no activity, or «other», shows everything as before). Hidden is not removed: the pages still open.
const USES_AUTO = { pos: ['trade', 'food', 'hospitality', 'health'], cs: ['services', 'tech', 'health', 'realestate', 'transport', 'industry', 'education'], mfg: ['industry'] };
function usesOn(k) { const c = S.company || {}, v = c['uses_' + k]; if (v === true || v === false) return v; return !c.industry || c.industry === 'other' || (USES_AUTO[k] || []).includes(c.industry); }
function navItems() {
  const it = []; const g = t => it.push({ g: t }); let moreAt = -1, more = [];
  it.push({ h: '#/home', t: 'الرئيسية' }, { h: '#/calendar', t: 'التقويم' }, { h: '#/chat', t: 'المحادثة الداخلية' + (NAVC.chat ? ' (' + NAVC.chat + ')' : '') }); if (!plainEmp() || S.hasTeam) it.push({ h: '#/mydash', t: 'لوحاتي' }); if (S.emp && NAVC.fj) it.push({ h: '#/myjobs', t: 'مهامي الميدانية' + ' (' + NAVC.fj + ')' }); if (S.emp && NAVC.fld) { if (NAVC.fld.rep) it.push({ h: '#/myvisits', t: 'زيارات اليوم' }); if (NAVC.fld.trips) it.push({ h: '#/mytrips', t: 'رحلاتي' }); }
  if (typeof GUIDE !== 'undefined') it.push({ h: '#/guide', t: 'دليل الاستخدام' });
  it.push({ h: '#/tools', t: 'الحاسبات' });
  if (typeof archTabs === 'function' && archTabs().length) it.push({ h: '#/archive', t: 'الأرشيف' });   // 0161: each department's finished records and documents
  if (S.emp) { g('خدماتي'); if (S.company && S.company.att_enabled && !(S.myEmp && S.myEmp.att_exempt)) it.push({ h: '#/attendance', t: 'حضوري' });
    // «زائدة» 2026-12-22: the everyday services stay in «خدماتي»; the rest folds under «المزيد من خدماتي» (anything with a task or a count stays on top)
    it.push({ h: '#/emp', t: 'ملفي' }, { h: '#/requests', t: 'طلباتي' }, { h: '#/payslips', t: 'قسائم الراتب' }, { h: '#/sign', t: 'توقيعاتي', pill: NAVC.sign }, ...(S.myTime ? [{ h: '#/mytime', t: 'ساعات عملي', pill: NAVC.time }] : []), ...(S.drv ? [{ h: '#/mydeliveries', t: 'توصيلاتي' }] : []), { h: '#/reviews', t: 'تقييم الأداء' }, ...(S.myEmp && S.myEmp.end_date ? [{ h: '#/exit', t: 'مقابلة نهاية الخدمة' }] : []));
    moreAt = it.length;
    it.push({ h: '#/directory', t: 'دليل الموظفين' }, ...(has('owner', 'admin', 'hr', 'finance') || (typeof admDesk === 'function' && admDesk()) ? [] : [{ h: '#/rooms', t: 'حجز القاعات' }, { h: '#/visitors', t: 'زواري' }]), { h: '#/kudos', t: 'الشكر والتقدير' }, { h: '#/grievance', t: 'بلاغ سري' }, ...(isHR() ? [] : [{ h: '#/okrs', t: 'أهدافي (OKRs)' }]), { h: '#/mycourses', t: 'دوراتي' }, { h: '#/mypath', t: 'مساري الوظيفي' }, { h: '#/surveys', t: 'الاستبيانات' }, { h: '#/profile', t: 'بياناتي ومستنداتي' });
    if (S.hasPetty) it.push({ h: '#/mypetty', t: 'عهدتي النقدية' });
    if (typeof cardNavEmp === 'function') cardNavEmp(it);   // 0320
    if (NAVC.wmnt && !can('stock') && !can('je') && !can('reports')) it.push({ h: '#/maintenance', t: 'الصيانة الوقائية', pill: NAVC.wmnt }); if (NAVC.wreg && !can('sales')) it.push({ h: '#/complaints', t: 'الشكاوى عبر الجهات', pill: NAVC.wreg });   // 0376: given to me by name
    if (typeof pmoNavEmp === 'function') pmoNavEmp(it);   // 0326: project requests, my project issues and charters
    if (typeof hrxNav === 'function') { hrxNav(it, 'emp'); payxNav(it, 'emp'); }
    if (typeof hrnaNav === 'function') hrnaNav(it, 'emp');   // 0319: referrals
    if (typeof hrncNav === 'function') hrncNav(it, 'emp');   // 0328: messages with my manager
    if (typeof workNav === 'function') workNav(it, 'emp');   // 0385: what I did, my tasks
    if (typeof hrnbNav === 'function') hrnbNav(it, 'emp');   // 0322: course calendar, government requests, my housing, my incentives
    if (modOn('purch') && !can('purch')) { if (S.emp && mayBuy()) it.push({ h: '#/catalog', t: 'كتالوج الشراء' }); if (S.tenderN) it.push({ h: '#/committee', t: 'لجان المناقصات', pill: S.tenderN }); }   // 0288
    if (modOn('stock') && !can('stock')) it.push({ h: '#/breakdowns', t: 'بلاغ عطل آلة' }); if (S.count8) it.push({ h: '#/mycount', t: 'جرد مطلوب مني', pill: S.count8 }); if (S.floor8 && !can('stock')) it.push({ h: '#/myfloor', t: 'أرضية المصنع' });   /* 0325 */ if (S.cert8 && !can('purch')) it.push({ h: '#/servcerts', t: 'شهادات إنجاز الخدمات', pill: S.cert8 });   // 0308
    if (tierOn('numow')) it.push({ h: '#/myit', t: 'طلب دعم تقني' }); if (tierOn('riyada')) it.push({ h: '#/mylegal', t: 'طلباتي القانونية' }); if (modOn('proj')) it.push({ h: '#/myideas', t: 'أفكاري ومقترحاتي' });   /* 0334 */ if (tierOn('enterprise')) it.push({ h: '#/doa', t: 'جدول الصلاحيات' });
    if (S.myRes || S.myInit) it.push({ h: '#/myres', t: 'القرارات المكلّف بها', pill: (S.myRes || 0) + (S.myInit || 0) });   // 0327: and my strategic initiatives
    if (S.boardMember && tierOn('riyada')) it.push({ h: '#/board', t: 'بوابة المجلس' });
    if (typeof admNavEmp === 'function') admNavEmp(it);   // 0309: service requests, stationery, security report, circulars
    if (S.grcMine || S.grc8) it.push({ h: '#/mygrc', t: 'مهامي في الحوكمة والالتزام', pill: (S.grcMine || 0) + (S.grc8 || 0) });   // 0335: controls to confirm (grc8.js)   // 0287: findings I own, gifts, disclosures, draft approvals; only with a task (grc.js grcNotifs)
    if (!isHR()) it.push({ h: '#/policies', t: 'السياسات واللوائح' });
    const ov = (S.company && S.company.org_visibility) || 'all';
    // an employee sees only self and own team on the chart: with nobody under them it would show just them
    if (!(isHR() || has('finance')) && (!plainEmp() || S.hasTeam) && (ov === 'all' || (ov === 'managers' && has('manager')))) it.push({ h: '#/org', t: 'الهيكل التنظيمي' });
    if (moreAt >= 0) { more = it.splice(moreAt); const top = more.filter(i => i.pill || NAV_TASK.has(i.h)); more = more.filter(i => !top.includes(i)); it.push(...top); } }
  if (!S.emp && S.boardMember && tierOn('riyada')) it.push({ h: '#/board', t: 'بوابة المجلس' });   // 0371: an outside member has no employee file, and no «خدماتي» to find it in
  if (!plainEmp() || S.hasTeam || S.boardMember) it.push({ h: '#/myappr', t: 'بانتظار اعتمادي' });   // 0340: every kind of approval in one list
  if ((!['accountant', 'storekeeper'].includes(S.role) || S.emp) && (!plainEmp() || S.hasTeam || NAVC.approvals)) it.push({ h: '#/approvals', t: 'الاعتمادات', pill: NAVC.approvals });
  // 0228 «مسارات الاعتماد» beside the requests' approvals: one entry «الاعتمادات» with both as tabs (NAV_CYCLES), no group of its own («زائدة» 2026-12-22)
  if (has('owner', 'admin', 'finance', 'accountant', 'hr', 'sales', 'purch', 'storekeeper', 'manager') || can('sales')) it.push({ h: '#/docappr', t: 'اعتماد المستندات المالية', pill: NAVC.appr });
  if (!plainEmp() || S.hasTeam) it.push({ h: '#/myreports', t: 'تقاريري المخصصة' });
  const fm = d => { if (typeof FORM_DEPTS !== 'undefined' && typeof formCanDept === 'function' && modOn(d) && formCanDept(d)) it.push({ h: '#/forms?d=' + d, t: 'النماذج' }); };   // each section's own forms
  if (has('manager') && !(isHR() || has('finance'))) it.push({ h: '#/clearance', t: 'إخلاء الطرف' });
  if (more.length) { g('المزيد من خدماتي'); it.push(...more); }
  { const ds = typeof dashKeys === 'function' ? dashKeys().map(k => [k, DASH_T[k]]) : [];   // (analytics.js: the menu draws again when the rest of the page lands)   // each manager sees the dashboard of their own section; the owner sees them all
    // one «لوحة التحكم» entry (NAV_CYCLES): the departments' dashboards, the interactive report (with the analytics inside it) and the forecasts as tabs
    if (ds.length) { g('لوحة التحكم'); ds.forEach(([k, t]) => it.push({ h: '#/dash/' + k, t })); it.push({ h: '#/report', t: 'التقرير التفاعلي' });
      // 0333: the targets on these figures, the employee's full cost, the reports sent with their kept copies
      it.push({ h: '#/kpiboard', t: 'أهداف المؤشرات' }); if (has('owner', 'admin')) it.push({ h: '#/swot', t: 'تحليل سوات' }, { h: '#/limits', t: 'حدود التنبيه' }); if (has('owner', 'admin', 'hr', 'finance') || hrCan('hr_pay')) it.push({ h: '#/empcost', t: 'تكلفة الموظف الشاملة' }); if (has('owner', 'admin')) it.push({ h: '#/reportto', t: 'من تصله التقارير' }); it.push({ h: '#/rptsent', t: 'التقارير المرسلة' }); if (typeof PR_TABS !== 'undefined' && PR_TABS.some(t => t[2]())) it.push({ h: '#/predict', t: 'التحليلات التنبؤية' });
      if (has('owner', 'admin') && typeof renewNav === 'function' && (typeof yrNear !== 'function' || yrNear())) it.push({ h: '#/yearreview', t: 'حصاد السنة' }); }   // 0292, moved from the settings («زائدة»)
    else if (isHR() || isFin() || has('manager')) it.push({ h: '#/analytics', t: 'التحليلات' }); }
  if (isHR() || has('finance')) {
    g(isHR() ? 'الموارد البشرية' : 'الرواتب والمشترك مع الموارد البشرية');   // finance sees only what it shares with HR (0193)
    if (isHR()) it.push({ h: '#/hrdash', t: 'لوحة الموارد البشرية' }, { h: '#/compliance', t: 'الامتثال' }, { h: '#/duties', t: 'الالتزامات النظامية' }, { h: '#/onboarding', t: 'التهيئة والترحيب' }, { h: '#/probation', t: 'تقييم فترة التجربة' }, { h: '#/announcements', t: 'الإعلانات الداخلية' }, { h: '#/permissions', t: 'الصلاحيات' }, { h: '#/delegate', t: 'تفويض الصلاحيات' }, { h: '#/okrs', t: 'الأهداف (OKRs)' }, { h: '#/reqforms', t: 'منشئ الطلبات' });
    if (isHR() && typeof workNav === 'function') workNav(it, 'hr');
    if (isHR() && !S.emp) it.push({ h: '#/surveys', t: 'الاستبيانات' });
    if (isHR() || has('finance')) it.push({ h: '#/workforce', t: 'خطة القوى العاملة' });
    if (isHR()) it.push({ h: '#/employees', t: 'الموظفون' }, { h: '#/docs', t: 'المستندات والعقود', pill: NAVC.docs });
    if (isHR()) it.push({ h: '#/org', t: 'الهيكل التنظيمي' });
    if (isHR()) it.push({ h: '#/att', t: 'الحضور والانصراف' }, { h: '#/kiosks', t: 'كشك الحضور' });   // offline: inside the attendance settings («زائدة», #/offline → #/att/settings)
    if (isHR()) it.push({ h: '#/roster', t: 'جدول الورديات' }, { h: '#/policies', t: 'السياسات واللوائح' });
    if (isHR()) it.push({ h: '#/leavecal', t: 'تقويم الإجازات' });
    if (isHR()) it.push({ h: '#/penalties', t: 'المخالفات والجزاءات', pill: NAVC.pen });
    it.push({ h: '#/payroll', t: 'مسير الرواتب' });
    if (has('owner', 'admin', 'hr', 'finance')) it.push({ h: '#/leaveadv', t: 'أجر الإجازة المدفوع مقدما' }, ...(navNiche('#/dailypay') ? [{ h: '#/dailypay', t: 'أجور عمال اليومية' }] : []));
    if (isHR()) it.push({ h: '#/eos', t: 'مكافأة نهاية الخدمة' }, { h: '#/nitaqat', t: 'نطاقات والتوطين' }, { h: '#/expats', t: 'الموظفون غير السعوديين' }, ...(navNiche('#/housing') ? [{ h: '#/housing', t: 'سكن العمال' }] : []), { h: '#/safety', t: 'السلامة المهنية' });
    if (isHR() && !(can('sales') || has('owner', 'admin', 'finance'))) it.push({ h: '#/commissions', t: 'عمولات المبيعات' });
    it.push({ h: '#/travel', t: 'السفر: التذاكر والتأشيرات' });
    if (isHR()) it.push({ h: '#/workflows', t: 'مسارات اعتماد الطلبات' });   // 0340: two screens had one name
    it.push({ h: '#/clearance', t: 'إخلاء الطرف' });
    if (isHR() && !S.emp) it.push({ h: '#/reviews', t: 'تقييم الأداء' });
    if (isHR()) it.push({ h: '#/competencies', t: 'مصفوفة الجدارات' }, { h: '#/succession', t: 'تخطيط الإحلال' }, { h: '#/payequity', t: 'عدالة الأجور' });
    if (isHR()) it.push({ h: '#/salaryreview', t: 'مراجعة الرواتب السنوية' }, { h: '#/ninebox', t: 'مصفوفة المواهب (تسعة مربعات)' }, { h: '#/careerpaths', t: 'المسارات الوظيفية' }, { h: '#/courses', t: 'التعلّم الإلكتروني' }, { h: '#/otbudget', t: 'ميزانية العمل الإضافي' });
    if (isHR()) it.push({ h: '#/grievances', t: 'البلاغات السرية' }, { h: '#/exitresults', t: 'مقابلات نهاية الخدمة' }, { h: '#/jobdesc', t: 'مكتبة الوصف الوظيفي' });
    if (isHR()) it.push({ h: '#/recruit', t: 'التوظيف' }, { h: '#/training', t: 'التدريب' }, { h: '#/trainplan', t: 'خطة التدريب السنوية' }, { h: '#/grades', t: 'الدرجات الوظيفية' }, { h: '#/insurance', t: 'التأمين الطبي' });
    if (isHR()) { it.push({ h: '#/hrreports', t: 'تقارير الموارد البشرية' }); fm('hr'); }
    if (typeof hrxNav === 'function') { hrxNav(it, 'hr'); payxNav(it, 'hr'); }   // 0297/0298: the HR and payroll gaps
    if (typeof hrnaNav === 'function') hrnaNav(it, 'hr');   // 0319: «غير موجودة» HR part A
    if (typeof hrncNav === 'function') hrncNav(it, 'hr');   // 0328: «ابدأ هنا», safety inspections
    if (typeof hrnbNav === 'function') hrnbNav(it, 'hr');   // 0322: «غير موجودة» HR part B
    if (typeof hrf1Nav === 'function') hrf1Nav(it, 'hr');   // 0337: payroll groups, punch photos
  }
  if (isFin()) {
    g('المالية');
    // «زائدة» 2026-12-22: «محاسبك في وعد» is for a company with nobody in finance; once a finance or accounting user exists the close screens are theirs
    if (has('owner', 'admin') && !S.finStaff && can('reports') && modOn('finance')) it.push({ h: '#/mybooks', t: 'محاسبك في وعد' });   // 0211: deadlines, month tasks, checks (the server asks for «reports»)
    if (can('sales') || can('purch')) it.push({ h: '#/payments', t: 'سندات القبض والصرف' });
    if (can('je')) it.push({ h: '#/journal', t: 'القيود اليومية' });
    if (can('je') && NAVC.stb != null) it.push({ h: '#/storebooks', t: 'مبيعات المتاجر في الدفاتر' });   // 0365: only a company with a store its platform invoices
    if (can('reports')) it.push({ h: '#/spend', t: 'لوحة الإنفاق' });
    if (can('reports') || can('vat') || can('ledger') || can('sales') || can('purch')) it.push({ h: '#/reports', t: 'التقارير' });
    if (can('coa') || can('ledger')) it.push({ h: '#/coa', t: 'دليل الحسابات' });
    if (can('je')) it.push({ h: '#/bankrec', t: 'التسوية البنكية' });
    if (can('je') || can('reports')) it.push({ h: '#/assets', t: 'الأصول الثابتة' }, { h: '#/maintenance', t: 'الصيانة الوقائية' }, { h: '#/breakdowns', t: 'الأعطال والإصلاح' });   // «زائدة» 2026-12-22: maintenance sits with the assets (manufacturing links to it)
    if (can('coa') || can('reports')) it.push({ h: '#/costcenters', t: 'مراكز التكلفة' }); if (can('reports')) it.push({ h: '#/budgets', t: 'الموازنات' }, { h: '#/scenarios', t: 'سيناريوهات الموازنة' });
    if (can('sales') || can('purch')) it.push({ h: '#/cheques', t: 'الشيكات' });
    if (can('je')) it.push({ h: '#/petty', t: 'العُهد النقدية' });
    if (can('coa') || can('sales') || can('purch')) it.push({ h: '#/currencies', t: 'العملات' });
    if (can('je')) it.push({ h: '#/bankmatch', t: 'مطابقة كشف البنك' }, { h: '#/prepaid', t: 'المصروفات المقدمة' }, { h: '#/deferred', t: 'الإيرادات المؤجلة' }, { h: '#/leaveprov', t: 'مخصص الإجازات' }, { h: '#/contractrev', t: 'إيرادات العقود حسب الإنجاز' }, { h: '#/ecl', t: 'مخصص خسائر الائتمان' }, { h: '#/invwd', t: 'هبوط قيمة المخزون' });
    if (can('vat') || can('reports') || can('purch') || can('je')) it.push({ h: '#/tax', t: 'مركز الضرائب' });   // 0283; withholding (#/wht) and zakat (#/zakat) are its tabs since 2026-12-22
    if (can('je')) it.push({ h: '#/fxreval', t: 'إعادة تقييم العملات' }, { h: '#/allocation', t: 'توزيع المصروفات' }, { h: '#/leases', t: 'عقود الإيجار (IFRS 16)' }, { h: '#/dims', t: 'الأبعاد التحليلية' });
    if (can('reports')) it.push({ h: '#/ratios', t: 'النسب المالية' });
    // 0286: the finance gaps (statements, provisions, assets, budgets, close, treasury, netting, controls, auditor pack)
    if (can('reports')) it.push({ h: '#/fs', t: 'القوائم المالية' }, { h: '#/segments', t: 'التقارير القطاعية' }, { h: '#/eps', t: 'ربحية السهم' });   // 0320: IFRS 8, IAS 33
    if (can('je')) it.push({ h: '#/cards', t: 'بطاقات الشركة الائتمانية' });   // 0320
    if (can('sales') || can('je')) it.push({ h: '#/lessor', t: 'عقود التأجير (المؤجر)' });   // 0320
    if (can('je') || has('owner', 'admin', 'finance')) it.push({ h: '#/eosprov', t: 'مخصص مكافأة نهاية الخدمة' });
    if (can('je') || can('reports')) it.push({ h: '#/assetops', t: 'عمليات الأصول' }, { h: '#/closetasks', t: 'مهام الإقفال والتسويات' });
    if (can('reports')) it.push(...(can('sales') && can('purch') ? [{ h: '#/subledger', t: 'تسوية الأستاذ المساعد' }] : []), { h: '#/books', t: 'الدفاتر الزكوية والضريبية' }, { h: '#/auditpack', t: 'حزمة المدقق الخارجي' });
    if (has('finance') && !isHR()) it.push({ h: '#/duties', t: 'الالتزامات النظامية' });   // 0428: his own part
    if (has('owner', 'admin', 'finance')) it.push({ h: '#/acctfirm', t: 'مكتب المحاسبة والمراجعة', pill: NAVC.acct });   // 0380
    if (can('reports') || can('coa')) it.push({ h: '#/budgetctl', t: 'رقابة الموازنة' });
    if (can('reports') || can('je')) it.push({ h: '#/treasury', t: 'الخزينة والسيولة' });
    if (can('jepost')) it.push({ h: '#/bankrules', t: 'قواعد المطابقة البنكية' });
    if (can('sales') || can('purch')) it.push({ h: '#/netting', t: 'المقاصة وخصم السداد المبكر' });
    if (can('purch')) it.push({ h: '#/vendorrec', t: 'مطابقة كشف المورد' });
    if (has('owner', 'admin') && !(tierOn('numow') && typeof itTeam === 'function' && itTeam())) it.push({ h: '#/sod', t: 'تعارض الصلاحيات' });   // with IT on, inside «الأنظمة وفصل المهام»
    if (can('reports')) it.push({ h: '#/monthclose', t: 'إقفال الشهر' });
    if (can('je') || can('reports')) it.push({ h: '#/facilities', t: 'القروض وخطابات الضمان' });
    if (has('owner', 'admin', 'finance')) it.push({ h: '#/periods', t: 'إقفال الفترات والسنة' }, { h: '#/opening', t: 'الأرصدة الافتتاحية' });
    if (has('finance') && !has('owner', 'admin')) it.push({ h: '#/purchappr', t: 'اعتماد المشتريات', pill: NAVC.pappr });   // finance approves purchases (shared), its purchasing menu is hidden (0193)
    fm('finance');
  }
  const permDeputy = !isHR() && !!(S.company && S.company.perm_deputy && S.session && S.company.perm_deputy === S.session.user.id);
  if (!isHR() && !has('finance') && (hrAny() || permDeputy)) {
    g('الموارد البشرية'); if (permDeputy) it.push({ h: '#/permissions', t: 'الصلاحيات' }); if (isHR()) it.push({ h: '#/roles', t: 'الأدوار المخصصة' }); const add = (p, ...xs) => { if (S.perms.has(p)) xs.forEach(x => { if (!it.some(y => y.h === x.h)) it.push(x); }); };
    add('hr_emp', { h: '#/employees', t: 'الموظفون' }, { h: '#/docs', t: 'المستندات والعقود' }); add('hr_att', { h: '#/att', t: 'الحضور والانصراف' }, { h: '#/leavecal', t: 'تقويم الإجازات' });
    add('hr_pay', { h: '#/payroll', t: 'مسير الرواتب' }, { h: '#/leaveadv', t: 'أجر الإجازة المدفوع مقدما' }, ...(navNiche('#/dailypay') ? [{ h: '#/dailypay', t: 'أجور عمال اليومية' }] : [])); add('hr_disc', { h: '#/penalties', t: 'المخالفات والجزاءات' }, { h: '#/reviews', t: 'تقييم الأداء' });
    add('hr_recruit', { h: '#/recruit', t: 'التوظيف' }, { h: '#/workforce', t: 'خطة القوى العاملة' }); add('hr_train', { h: '#/training', t: 'التدريب' }, { h: '#/trainplan', t: 'خطة التدريب السنوية' });
    add('hr_ann', { h: '#/announcements', t: 'الإعلانات الداخلية' }, { h: '#/surveys', t: 'الاستبيانات' }); add('hr_cdocs', { h: '#/companydocs', t: 'مستندات المنشأة والسيارات' });
    if (typeof hrxNav === 'function') { hrxNav(it, 'del'); payxNav(it, 'del'); }
    if (typeof hrnaNav === 'function') hrnaNav(it, 'del');
    if (typeof hrf1Nav === 'function') hrf1Nav(it, 'del');   // 0337
    if (typeof hrncNav === 'function') hrncNav(it, 'del');   // 0328: the safety officer (hr_safety)
    if (typeof hrnbNav === 'function') hrnbNav(it, 'del');
  }
  if (isMgr() && !isHR()) { g('فريقي'); [{ h: '#/att', t: 'حضور الفريق' }, { h: '#/leavecal', t: 'تقويم الإجازات' }, { h: '#/reviews?v=team', t: 'تقييم أداء فريقي' }, { h: '#/okrs?v=team', t: 'أهداف فريقي' }, { h: '#/idp', t: 'خطط تطوير فريقي' }, { h: '#/probation', t: 'تقييم فترة التجربة' }, { h: '#/competencies', t: 'جدارات فريقي' }, { h: '#/salaryreview', t: 'مراجعة رواتب فريقي' }, { h: '#/ninebox', t: 'مصفوفة مواهب فريقي' }].concat(has('finance') ? [] : [{ h: '#/workforce', t: 'خطة القوى العاملة' }, ...(S.perms && S.perms.size ? [{ h: '#/delegate', t: 'تفويض صلاحيات فريقي' }] : [])]).forEach(x => { if (!it.some(y => y.h === x.h)) it.push(x); });  if (typeof hrxNav === 'function') hrxNav(it, 'mgr'); if (typeof hrncNav === 'function') hrncNav(it, 'mgr'); if (typeof workNav === 'function') workNav(it, 'mgr'); }
  if (isFin() && (navCan('sales') || navCan('stock') || navCan('mkt'))) {
    g('المبيعات');
    if (can('sales') || can('mkt')) it.push({ h: '#/crm', t: 'الفرص والعملاء المحتملون' }, { h: '#/marketing', t: 'التسويق والحملات' }, { h: '#/audience', t: 'شرائح الجمهور' }, { h: '#/events', t: 'الفعاليات والمعارض' }, { h: '#/consents', t: 'الموافقة على التسويق' }, { h: '#/mailings', t: 'الرسائل التسويقية بالبريد' }, { h: '#/content', t: 'تقويم المحتوى' }, { h: '#/pr', t: 'العلاقات العامة' }, { h: '#/leadforms', t: 'نماذج التقاط العملاء' });   // 0355;   // 0329
    if (can('sales')) it.push({ h: '#/reps', t: 'أداء المندوبين' }, { h: '#/fieldreps', t: 'الزيارات الميدانية للمندوبين' }, { h: '#/territories', t: 'المناطق البيعية' }, { h: '#/rebates', t: 'خصومات الكمية والحوافز' }, { h: '#/channels', t: 'قنوات البيع الإلكترونية' }, { h: '#/storelinks', t: 'ربط المتاجر' });   // 0329, 0361
    if (can('sales')) it.push({ h: '#/salesgoals', t: 'أهداف المبيعات بالصنف والفترة' }, { h: '#/blankets', t: 'اتفاقيات البيع الإطارية' }, { h: '#/custassets', t: 'أجهزة العملاء المركبة' });   // 0310
    if (can('sales') || has('owner', 'admin', 'finance')) it.push({ h: '#/creditlog', t: 'سجل اعتمادات الائتمان' }, { h: '#/salesset', t: 'إعدادات المبيعات' });
    if (can('sales') || has('owner', 'admin', 'finance')) it.push({ h: '#/priceappr', t: 'اعتماد الخصومات والأسعار' }, { h: '#/custgroups', t: 'مجموعات العملاء' });   // 0323
    if (can('sales')) it.push({ h: '#/crmrules', t: 'تقييم العملاء المحتملين وتوزيعهم' }, { h: '#/salesmail', t: 'بريد المبيعات' }, { h: '#/itemopts', t: 'خيارات المنتجات وتسعيرها' });   // 0323
    if (has('owner', 'admin', 'finance') || can('dash')) it.push({ h: '#/branchsales', t: 'مقارنة الفروع' });
    if (has('owner', 'admin', 'finance', 'accountant') || can('reports')) it.push({ h: '#/margins', t: 'هامش الربح' });
    if (can('sales') || has('owner', 'admin', 'finance')) it.push({ h: '#/commissions', t: 'عمولات المبيعات' });
    if (can('sales')) it.push({ h: '#/quotes', t: 'عروض الأسعار' });
    if (can('sales') || can('stock')) it.push({ h: '#/orders', t: 'أوامر البيع' }, { h: '#/deliveries', t: 'إشعارات التسليم' }, { h: '#/backorders', t: 'الطلبات المؤجلة' }, { h: '#/trips', t: 'رحلات التوصيل' });
    if (can('sales') || can('stock') || has('owner', 'admin', 'finance')) it.push({ h: '#/drivers', t: 'المندوبون والتحصيل عند التسليم' });   // 0331
    if (can('sales') && usesOn('pos') && (S.company || {}).pos_mode === 'restaurant') it.push({ h: '#/tables', t: 'الطاولات والطلبات' }, { h: '#/kitchen', t: 'شاشة المطبخ' });
    if ((can('sales') || can('stock')) && usesOn('pos')) it.push({ h: '#/recipes', t: 'وصفات الأطباق' });   // 0329
    // «زائدة» 2026-12-22: the till, its offers and gift cards only for a company that uses the POS; the restaurant set-up only for a restaurant
    if (has('owner', 'admin', 'finance') && usesOn('pos')) it.push({ h: '#/promos', t: 'العروض والكوبونات' }, ...((S.company || {}).pos_mode === 'restaurant' ? [{ h: '#/restsetup', t: 'إعداد المطعم' }] : []));
    if (can('sales') && usesOn('pos')) it.push({ h: '#/giftcards', t: 'بطاقات الهدايا' });
    // «زائدة» 2026-12-22: customer service only when the company uses it (or the person is on its team); service contracts are a tab of «العقود والاتفاقيات»; the shop's orders once the shop is on
    if (can('sales')) it.push(...(usesOn('pos') ? [{ h: '#/pos', t: 'نقطة البيع' }] : []), { h: '#/sales', t: 'فواتير المبيعات' }, { h: '#/recurring', t: 'الفواتير المتكررة' }, { h: '#/agreements', t: 'العقود والاتفاقيات' }, { h: '#/dunning', t: 'تحصيل المتأخرات' }, { h: '#/pricelists', t: 'قوائم الأسعار' }, { h: '#/webchat', t: 'محادثات الزوار' },
      ...(usesOn('cs') || S.csTeam ? [{ h: '#/tickets', t: 'تذاكر الدعم والصيانة' }, { h: '#/fieldjobs', t: 'الخدمة الميدانية' }, { h: '#/techboard', t: 'جدول الفنيين' }, { h: '#/kb', t: 'قاعدة المعرفة' }, { h: '#/rma', t: 'الإرجاع والإصلاح' }, { h: '#/complaints', t: 'الشكاوى عبر الجهات' }, { h: '#/csat', t: 'رضا العملاء' }, { h: '#/csdash', t: 'لوحة خدمة العملاء' }, { h: '#/cssetup', t: 'إعدادات خدمة العملاء' }] : []),
      ...((S.company || {}).shop_key ? [{ h: '#/shoporders', t: 'طلبات المتجر الإلكتروني' }] : []), { h: '#/rentals', t: 'تأجير المعدات' }, { h: '#/subscriptions', t: 'الاشتراكات' }, { h: '#/bookings', t: 'حجز المواعيد' }, { h: '#/consumer', t: 'حماية المستهلك والتجار' }, { h: '#/parties/customer', t: 'العملاء' });
    fm('sales');
  }
  if (S.csTeam && !can('sales') && modOn('sales')) { g('خدمة العملاء'); it.push({ h: '#/tickets', t: 'تذاكر الدعم والصيانة' }, { h: '#/kb', t: 'قاعدة المعرفة' }, { h: '#/rma', t: 'الإرجاع والإصلاح' }); }   // 0290: a support team member without «sales»
  if (isFin() && (navCan('purch') || navCan('stock'))) {
    g('المشتريات');
    if (can('purch') && !(can('sales') && navCan('sales'))) it.push({ h: '#/consumer', t: 'حماية المستهلك والتجار' });   // 0360: the buyer's own tab of it
    if (can('purch')) it.push({ h: '#/purchreq', t: 'طلبات الشراء' }, { h: '#/rfq', t: 'طلبات عروض الأسعار والمناقصات' }, { h: '#/pagreements', t: 'اتفاقيات الشراء الإطارية' }, { h: '#/pplan', t: 'خطة المشتريات السنوية' });
    it.push({ h: '#/porders', t: 'أوامر الشراء' }, { h: '#/receipts', t: 'استلام البضاعة' }, { h: '#/expedite', t: 'متابعة التوريد' }, { h: '#/rts', t: 'المرتجعات للموردين' }, { h: '#/itemsup', t: 'موردو الأصناف ومهل التوريد' });
    if (has('owner', 'admin', 'finance')) it.push({ h: '#/purchappr', t: 'اعتماد المشتريات', pill: NAVC.pappr });
    if (can('purch') && (S.company || {}).group_id) it.push({ h: '#/icinbox', t: 'الوارد من شركات المجموعة' });   // 0310
    if (can('purch')) it.push({ h: '#/committee', t: 'لجان المناقصات' });
    if (can('purch') || has('owner', 'admin', 'finance')) it.push({ h: '#/spendx', t: 'تحليل الإنفاق والوفر' }, { h: '#/purchmatrix', t: 'مصفوفة اعتماد المشتريات' });
    if (can('purch')) it.push({ h: '#/supinbox', t: 'فواتير الموردين الواردة' }, { h: '#/purchases', t: 'فواتير المشتريات' }, { h: '#/servcerts', t: 'شهادات إنجاز الخدمات' }, { h: '#/payrun', t: 'دفعة سداد جماعية' }, { h: '#/landed', t: 'التكاليف المحمّلة' }, { h: '#/shipments', t: 'ملفات الشحن والتخليص' }, { h: '#/intransit', t: 'البضاعة في الطريق' }, { h: '#/sopurch', t: 'الشراء لأوامر البيع' }, { h: '#/parties/supplier', t: 'الموردون' });
    if (can('purch')) it.push({ h: '#/supscore', t: 'تقييم الموردين' }, { h: '#/supqual', t: 'تأهيل الموردين' });   // «زائدة» 2026-12-22: tabs of «الموردون» (NAV_CYCLES)
    fm('purch');
  }
  if (isFin() && (navCan('stock') || navCan('items') || navCan('stockadj'))) {
    g('المخزون');
    it.push({ h: '#/items', t: 'الأصناف والمخزون' }, { h: '#/warehouses', t: 'المستودعات' });   // «زائدة» 2026-12-22: variants open from a button on the items page
    if (can('stock')) it.push({ h: '#/transfers', t: 'تحويلات المخزون' }, ...(usesOn('mfg') ? [{ h: '#/mfg', t: 'التصنيع وخطة المواد' }, { h: '#/mfgplan', t: 'جدول الإنتاج وحمل المراكز' }] : []), { h: '#/bins', t: 'مواقع التخزين' }, { h: '#/picking', t: 'قوائم التجهيز والتغليف' }, { h: '#/putaway', t: 'الإيداع الموجّه' }, { h: '#/waves', t: 'التجهيز بالدفعات (الموجات)' }, ...(usesOn('mfg') ? [{ h: '#/workcenters', t: 'مراكز العمل ومسارات التصنيع' }, { h: '#/mfgexec', t: 'تنفيذ الإنتاج' }, { h: '#/bomver', t: 'إصدارات القوائم والتغييرات الهندسية' }, { h: '#/wip', t: 'الإنتاج تحت التشغيل والانحرافات' }, { h: '#/myfloor', t: 'أرضية المصنع' }, { h: '#/mfgset', t: 'إعدادات التصنيع والجرد الدوري' }] : []));   // 0325
    it.push({ h: '#/counts', t: 'الجرد' }, ...(can('stock') ? [{ h: '#/cyclecount', t: 'الجرد الدوري حسب أهمية الصنف' }] : []), { h: '#/labels', t: 'ملصقات الباركود والأسعار' }, { h: '#/scalecodes', t: 'باركود الميزان' });   // 0357
    // 0331: subcontracting, finite scheduling, standard costs, batch certificates, the supply-chain board
    if (can('stock') && usesOn('mfg')) it.push({ h: '#/subcon', t: 'التصنيع لدى الغير' }, { h: '#/mfgsched', t: 'جدولة الطاقة المحدودة' }, { h: '#/oee', t: 'كفاءة المعدات' });   // 0357
    if ((can('stock') || can('sales')) && usesOn('mfg')) it.push({ h: '#/batchcerts', t: 'شهادات جودة الدفعات' });
    if (usesOn('mfg') && (has('owner', 'admin', 'finance') || can('je') || can('reports'))) it.push({ h: '#/mfgcost', t: 'تكاليف التصنيع المعيارية' });
    if (can('stock') || can('sales') || can('purch') || has('owner', 'admin', 'finance')) it.push({ h: '#/scmkpi', t: 'مؤشرات سلسلة الإمداد' });
    if (can('stock')) it.push({ h: '#/expiry', t: 'صلاحية الأصناف' }, { h: '#/reorder', t: 'إعادة الطلب' }, ...(modOn('proj') ? [{ h: '#/sitereqs', t: 'طلبات مواد المشاريع', pill: NAVC.wmr }] : []), { h: '#/serials', t: 'الأرقام التسلسلية' }, { h: '#/demand', t: 'توقع الطلب على المخزون' }, { h: '#/consignment', t: 'بضاعة الأمانة لدى العملاء' }, { h: '#/quality', t: 'فحص الجودة' }, { h: '#/holds', t: 'المحجوز للجودة' }, { h: '#/trace', t: 'تتبع الدفعات والاستدعاء' }, { h: '#/stockfig', t: 'مؤشرات المخزون' }, ...(can('je') || can('reports') ? [] : [{ h: '#/maintenance', t: 'الصيانة الوقائية' }, { h: '#/breakdowns', t: 'الأعطال والإصلاح' }]), { h: '#/stockset', t: 'إعدادات المخزون والمشتريات' }, { h: '#/scmset', t: 'إعدادات التخطيط والاعتمادات' }, { h: '#/trreq', t: 'طلبات التحويل' }, { h: '#/seasons', t: 'مواسم الطلب' }, { h: '#/fcacc', t: 'دقة توقع الطلب' }, { h: '#/safetystock', t: 'مخزون الأمان' }, { h: '#/distplan', t: 'تخطيط التوزيع' }, { h: '#/sop', t: 'تخطيط المبيعات والعمليات' }, ...(usesOn('mfg') ? [{ h: '#/mps', t: 'خطة الإنتاج الرئيسية' }] : []));   // without the finance assets group they stay here
    fm('stock');
  }
  if (navCan('proj') || S.myPM) { g('المشاريع'); it.push({ h: '#/projects', t: 'المشاريع وجداول الوقت' }); if (navCan('proj')) it.push({ h: '#/pmo', t: 'مكتب إدارة المشاريع' }); fm('proj'); if (!S.myPM || navCan('proj')) it.push({ h: '#/resources', t: 'إشغال الفريق' }, { h: '#/resbook', t: 'حجز الموارد والسعة' }, { h: '#/rd', t: 'البحث والتطوير' }); }
  // 0338 (f2): one group «الحوكمة والمخاطر والتدقيق» with names that do not overlap: the board, risks and compliance, internal audit, quality
  const gvOn = govR() && tierOn('riyada'), grcOn = typeof grcAny === 'function' && grcAny(), wbOnly = (!!(S.ta && S.ta.direct) || (typeof grcCasesOnly === 'function' && grcCasesOnly())) && !grcOn,
    qTeam = !!(S.ta && S.ta.quality), qOn = has('owner', 'admin') || can('stock') || qTeam || !!(S.grc && S.grc.has('audit'));
  if (gvOn || grcOn || wbOnly || qOn || (typeof sancCan === 'function' && sancCan())) g(tierOn('riyada') ? 'الحوكمة والمخاطر والتدقيق' : 'الجودة والبلاغات');
  if (gvOn) { it.push({ h: '#/gov', t: 'مجلس الإدارة' }, ...(tierOn('enterprise') ? [{ h: '#/strategy', t: 'الخطة الاستراتيجية' }] : [])); if (!has('owner', 'admin')) it.push({ h: '#/bsc', t: 'المراجعة الربعية للأداء' }); }   // 0327, 0335
  if (grcOn) it.push({ h: '#/grc', t: 'المخاطر والالتزام' }, { h: '#/iaudit', t: 'التدقيق الداخلي' });
  if (typeof sancCan === 'function' && sancCan()) it.push({ h: '#/sanctions', t: 'فحص قوائم العقوبات' });   // 0357
  if (wbOnly) it.push({ h: '#/grc?t=cases', t: 'البلاغات' });   // 0307: the independent member
  if (qOn) { it.push({ h: '#/quality7', t: 'الجودة' }); if (qTeam && !can('stock') && !can('purch')) it.push({ h: '#/quality', t: 'فحص الجودة' }); }   // 0338: the quality team without stock rights
  if (has('owner', 'admin')) { g('الإدارة العليا'); it.push({ h: '#/exec', t: 'ما ينتظر قراري' }, { h: '#/kpis', t: 'مكتبة المؤشرات' }, { h: '#/boardpack', t: 'حزمة مجلس الإدارة' }, { h: '#/bsc', t: 'بطاقة الأداء المتوازن' }, { h: '#/dx', t: 'التحول الرقمي' }, { h: '#/autorules', t: 'قواعد الأتمتة' }); }   // 0335
  if (!has('owner', 'admin') && (has('finance') || !!S.govTeam)) { g('الإدارة العليا'); it.push({ h: '#/boardpack', t: 'حزمة مجلس الإدارة' }); }   // 0336: finance and the board secretariat prepare the board pack
  // 0338: «الجودة» moved to «الحوكمة والمخاطر والتدقيق» above
  if (legalR() && tierOn('riyada')) { g('الشؤون القانونية'); it.push({ h: '#/legal', t: 'الشؤون القانونية' }); }   // the partner firms (every plan) sit in «الإعدادات» once Waad approved one (legal2.js S.lawFirmsN)
  if ((has('owner', 'admin', 'itadmin') || S.itTeam) && tierOn('numow')) { g('تقنية المعلومات'); it.push({ h: '#/it', t: 'تقنية المعلومات' }, { h: '#/webmon', t: 'مراقبة المواقع' }); if (!S.emp) it.push({ h: '#/myit', t: 'طلب دعم تقني' }); if (S.itTeam && !has('owner', 'admin')) it.push({ h: '#/dx', t: 'التحول الرقمي' }); }   // 0335
  if (has('itadmin') && !isHR()) { g('تقنية المعلومات'); it.push({ h: '#/users', t: 'المستخدمون والدعوات' }); }   // 0340: «مدير التقنية» runs the users, sees no pay
  if (has('owner', 'admin', 'hr', 'finance')) { g('الإعدادات'); if (has('finance') && !isHR()) it.push({ h: '#/delegate', t: 'تفويض صلاحيات المالية' });   // «زائدة»: HR, the owner and admins find it beside «الصلاحيات», managers in «فريقي»
    if (typeof FORM_DEPTS !== 'undefined' && FORM_DEPTS.gov && has('owner', 'admin', 'hr')) it.push({ h: '#/forms?d=gov', t: 'نماذج الحوكمة والامتثال' }); if (navNiche('#/migrate')) it.push({ h: '#/migrate', t: 'الانتقال إلى وعد' }); it.push({ h: '#/branches', t: 'الفروع' }); if (legalR() && !tierOn('riyada') && S.lawFirmsN) it.push({ h: '#/legal?t=firms', t: 'مكاتب المحاماة الشريكة' }); if (has('owner', 'admin')) it.push({ h: '#/accesslog', t: 'سجل الوصول' }, { h: '#/secaudit', t: 'الأمان والتدقيق' }, { h: '#/changes', t: 'سجل تغييرات الحقول' }, { h: '#/retention', t: 'مدة حفظ البيانات' }, { h: '#/customfields', t: 'الحقول المخصصة' }); if (has('owner', 'admin', 'hr')) it.push({ h: '#/users', t: 'المستخدمون والدعوات' }); if (has('owner', 'admin', 'finance')) it.push({ h: '#/settings', t: 'إعدادات المنشأة' }); }
  if (typeof admNav === 'function') admNav(it);   // 0309: «الخدمات الإدارية»
  if (typeof renewNav === 'function') renewNav(it);   // 0292: «حصاد السنة» and «اقترح ميزة»
  return it;
}
// the company switcher: a group's companies under the group's name (0140), the others after them
const csOpt = c => opt(c.company_id, uN(c.name) + ((c.roles || []).includes('viewer') ? ' · ' + tr('اطلاع فقط') : ''), S.cid);   // 0384
function csOpts() {
  const gs = [...new Set(S.companies.filter(c => c.group_name).map(c => c.group_name))];
  return gs.map(g => `<optgroup label="${esc(g)}">${S.companies.filter(c => c.group_name === g).map(csOpt).join('')}</optgroup>`).join('')
    + S.companies.filter(c => !c.group_name).map(csOpt).join('');
}
function shell() {
  const multi = S.companies.length > 1; // one account = one company (subscription); the switcher only appears for someone invited into more than one
  $('#app').innerHTML = `<a class="skip" href="#" data-skip="page">${esc(tr('تخطَّ إلى المحتوى'))}</a><div class="shell"><aside class="side" id="side">${brand()}<nav class="nav" id="nav"></nav></aside>
    <div class="main"><header class="top"><button class="btn sm menu" id="mb" aria-label="القائمة"><svg class="bi" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 7h16M4 12h16M4 17h16"/></svg></button>
      <a href="#/home" class="tlogo" aria-label="وعد Waad"><img class="wlogo wl-d" src="${LOGO_D}" alt="وعد Waad"><img class="wlogo wl-l" src="${LOGO_L}" alt="وعد Waad"></a>
      <div class="cname"><b>${esc(S.company ? uN(S.company.name) : '')}</b> <span class="badge info">${esc(roleLabel())}</span></div><div class="sp"></div>
      ${multi ? `<select id="cs" style="width:auto;min-height:32px" aria-label="${esc(tr('المنشأة'))}">${csOpts()}</select>` : ''}
      ${ADMIN ? '' : '<button class="btn sm" id="gsb" aria-label="بحث" title="بحث (Ctrl+K)"><svg class="bi" viewBox="0 0 24 24" aria-hidden="true"><circle cx="11" cy="11" r="7"/><path d="M20 20l-3.5-3.5"/></svg><span class="bt">بحث</span></button><button class="btn sm" id="hb" aria-label="اسأل رشيد" title="اسأل رشيد"><svg class="bi" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 5h16v11H9l-5 4zM9 10h.01M12 10h.01M15 10h.01"/></svg><span class="bt">اسأل رشيد</span></button>'}
      <div class="umw"><button class="btn sm um" id="um" aria-haspopup="true" aria-expanded="false" aria-label="حسابي" title="حسابي"><svg class="bi" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4 21a8 8 0 0 1 16 0"/></svg><span class="bt">${esc(S.myEmp ? S.myEmp.full_name.split(' ')[0] : tr('حسابي'))}</span><span class="brole small muted">${esc(tr(roleLabel()))}</span><span class="bdot" id="bcnt" hidden></span></button>
        <div class="umenu" id="umenu" role="menu" hidden>
          <button type="button" class="mi" id="bell" role="menuitem"><svg class="bi" viewBox="0 0 24 24" aria-hidden="true"><path d="M6 16V11a6 6 0 0 1 12 0v5l2 2H4zM10 20a2 2 0 0 0 4 0"/></svg><span>التنبيهات</span><span class="mcnt" id="bcnt2" hidden></span></button>
          <button type="button" class="mi" id="lg" role="menuitem" data-nt lang="${LANG === 'en' ? 'ar' : 'en'}"><svg class="bi" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM3 12h18M12 3c2.5 2.5 3.5 5.5 3.5 9s-1 6.5-3.5 9c-2.5-2.5-3.5-5.5-3.5-9s1-6.5 3.5-9z"/></svg><span>${LANG === 'en' ? 'العربية' : 'English'}</span></button><button type="button" class="mi" id="th" role="menuitem" data-theme-btn="menu"></button>
          <button type="button" class="mi" id="pw" role="menuitem"><svg class="bi" viewBox="0 0 24 24" aria-hidden="true"><path d="M8 11V8a4 4 0 1 1 8 0v3M5 11h14v10H5zM12 15v2"/></svg><span>تغيير كلمة المرور</span></button>
          <button type="button" class="mi" id="mfa" role="menuitem"><svg class="bi" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 3l7 3v5c0 5-3 8-7 10-4-2-7-5-7-10V6zM9 12l2 2 4-4"/></svg><span>التحقق بخطوتين</span></button>
          <a class="mi" href="#/sessions" role="menuitem"><svg class="bi" viewBox="0 0 24 24" aria-hidden="true"><path d="M3 5h18v11H3zM8 20h8M12 16v4"/></svg><span>${esc(tr('أجهزتي وجلساتي'))}</span></a>
          <a class="mi" href="#/notifprefs" role="menuitem"><svg class="bi" viewBox="0 0 24 24" aria-hidden="true"><path d="M6 16V11a6 6 0 0 1 12 0v5l2 2H4zM10 20a2 2 0 0 0 4 0M19 4l2 2"/></svg><span>${esc(tr('إعدادات التنبيهات'))}</span></a>
          ${S.platform ? '<a class="mi" href="' + ADMIN_URL + '" id="plat" role="menuitem"><svg class="bi" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 4h16v6H4zM4 14h7v6H4zM15 14h5v6h-5z"/></svg><span>لوحة إدارة المنصة</span></a>' : ''}
          ${!S.view && has('owner', 'admin', 'hr', 'finance', 'accountant') ? '<a class="mi" href="#/support" role="menuitem"><svg class="bi" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 13a8 8 0 0 1 16 0v4a2 2 0 0 1-2 2h-2v-6h4M4 13v4a2 2 0 0 0 2 2h2v-6H4"/></svg><span>دعم وعد</span></a>' : ''}
          ${ADMIN || IN_APP || isStandalone() ? '' : '<button type="button" class="mi" id="inst" role="menuitem"><svg class="bi" viewBox="0 0 24 24" aria-hidden="true"><path d="M7 2h10v20H7zM11 18h2M12 6v7M9 10l3 3 3-3"/></svg><span>ثبّت وعد على جوالك</span></button>'}
          ${ADMIN ? '' : '<button type="button" class="mi" id="pushon" role="menuitem"><svg class="bi" viewBox="0 0 24 24" aria-hidden="true"><path d="M6 16V11a6 6 0 0 1 12 0v5l2 2H4zM10 20a2 2 0 0 0 4 0"/></svg><span>تفعيل التنبيهات على هذا الجهاز</span></button><button type="button" class="mi" id="bioon" role="menuitem" hidden><svg class="bi" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 11v3M7 11a5 5 0 0 1 10 0v2a9 9 0 0 1-1 4M4 10a8 8 0 0 1 16 0M8 16a12 12 0 0 0 1 4"/></svg><span>الدخول بالبصمة أو الوجه</span></button>'}
          <a class="mi" href="#/help" role="menuitem"><svg class="bi" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM9.5 9a2.5 2.5 0 1 1 3.5 2.3c-.6.3-1 .9-1 1.6V14M12 17h.01"/></svg><span>مركز المساعدة</span></a>
          <a class="mi" href="#/privacy" role="menuitem"><svg class="bi" viewBox="0 0 24 24" aria-hidden="true"><path d="M6 3h9l4 4v14H6zM9 12h7M9 16h7"/></svg><span>الخصوصية والشروط</span></a>
          ${ADMIN || DEMO || !S.cid || S.view ? '' : `<a class="mi" href="#/deleteaccount" role="menuitem"><svg class="bi" viewBox="0 0 24 24" aria-hidden="true"><path d="M10 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM3 21a7 7 0 0 1 11-5.7M16 16l5 5M21 16l-5 5"/></svg><span>${esc(tr('حذف حسابي'))}</span></a>`}
          <button type="button" class="mi out" id="lo" role="menuitem"><svg class="bi" viewBox="0 0 24 24" aria-hidden="true"><path d="M15 4h4v16h-4M10 8l-4 4 4 4M6 12h10"/></svg><span>تسجيل الخروج</span></button>
        </div><div class="bpanel" id="bpanel" hidden></div></div></header>
      <div class="scrim" id="scrim"></div>
      <div id="subbar"></div><div id="ann"></div><main class="page" id="page"></main></div></div>`;
  drawNav();
  $('#mb').onclick = () => $('#side').classList.toggle('open');
  $('#scrim').onclick = () => $('#side').classList.remove('open');
  $('#th').onclick = toggleTheme; applyTheme(curTheme());
  $('#lg').onclick = () => langPick();
  $('#pw').onclick = () => changePasswordView(false);
  // safe when the menu is gone (another screen, e.g. sign-in, replaced the shell before a late click or key)
  const umSet = open => { const m = $('#umenu'), b = $('#um'); if (m) { m.hidden = !open; if (open) { m.style.maxHeight = Math.max(160, innerHeight - m.getBoundingClientRect().top - 8) + 'px'; m.scrollTop = 0; } } /* never longer than the screen: signing out was below its edge */ if (b) b.setAttribute('aria-expanded', open ? 'true' : 'false'); };
  if ($('#hb')) $('#hb').onclick = () => { if (typeof assistantOpen === 'function') assistantOpen(); else if (typeof helpModal === 'function') helpModal(); };   // «مساعد وعد» (assistant.js) opens with this page's help
  if ($('#inst')) $('#inst').onclick = () => { $('#umenu').hidden = true; installApp(); };
  if ($('#pushon')) $('#pushon').onclick = () => { $('#umenu').hidden = true; pushEnable(); };
  if (typeof bioMenu === 'function') bioMenu();
  $('#um').onclick = ev => { ev.stopPropagation(); const p = $('#bpanel'); if (!p.hidden) { p.hidden = true; return umSet(false); } umSet($('#umenu').hidden); };
  $('#bell').onclick = ev => { ev.stopPropagation(); umSet(false); const p = $('#bpanel'); p.hidden = false; drawBell(true); LS.set(seenKey(), new Date().toISOString()); };
  $('#pw').addEventListener('click', () => umSet(false));
  $('#mfa').onclick = () => { umSet(false); mfaSetup(); };
  $$('#umenu a.mi').forEach(a => a.addEventListener('click', () => umSet(false)));
  if (!window.__umDoc) {   // once per page, not once per redraw of the shell
    window.__umDoc = true;
    const close = () => { const m = $('#umenu'), bp = $('#bpanel'); if (m) { m.hidden = true; const b = $('#um'); if (b) b.setAttribute('aria-expanded', 'false'); } if (bp) bp.hidden = true; };
    document.addEventListener('click', ev => { if (!$('#umenu') || ev.target.closest('.umw')) return; close(); });
    document.addEventListener('keydown', ev => { if (ev.key === 'Escape') close(); });
  }
  if ($('#gsb')) $('#gsb').onclick = () => afterRest(() => searchOpen());   // search.js: the rest of the page (a tap before it lands waits for it)
  $('#lo').onclick = async () => { await authApi.signOut(); authView(); };
  if (multi) $('#cs').onchange = e => afterRest(() => switchCompany(e.target.value, '#/home'));
  refreshCounts(); drawAnn(); drawSubBar();
}
// Arabic day counts: يوم واحد / يومان / 3–10 أيام / 11+ يوما
const daysAr = n => n === 0 ? 'اليوم آخر يوم' : n === 1 ? 'متبقي يوم واحد' : n === 2 ? 'متبقي يومان' : n <= 10 ? `متبقي ${n} أيام` : `متبقي ${n} يوما`;
// 0384: the strip on every screen of a company somebody only looks into
function viewBar(box) {
  if (typeof viewKeep === 'function') viewKeep();   // gview.js, once the rest of the page is here
  const own = S.companies.find(c => !(c.roles || []).includes('viewer'));
  box.innerHTML = `<div class="subbar vwbar" role="status"><span><b>${esc(tr('اطلاع فقط'))}</b><span class="vwl"> · ${esc(tr('ترى بيانات هذه المنشأة بتفويض من مالك المجموعة، ولا تغيّر فيها شيئا'))}</span>${S.view.until ? ` · ${esc(tr('حتى'))} <span class="num">${esc(S.view.until)}</span>` : ''}</span>
    ${own ? `<button type="button" class="btn sm" id="vwback">${esc(tr('العودة إلى منشأتي'))}</button>` : ''}</div>`;
  if ($('#vwback', box)) $('#vwback', box).onclick = () => afterRest(() => switchCompany(own.company_id, '#/home'));
}
// the owner sees how long the trial or the subscription has left, counting down every day
function drawSubBar() {
  const box = $('#subbar'), s = S.sub; if (!box) return;
  if (S.view) return viewBar(box);   // 0384
  if (S.company && S.company.sandbox_of && typeof sandboxBar === 'function') return sandboxBar(box);   // 0293: a training copy is never billed: its own strip instead
  if (IN_APP || DEMO) { box.innerHTML = ''; return; }   // the public demo has its own «start your free trial» strip
  if (typeof renewBar === 'function' && renewBar(box)) return;   // 0292: grace period and read-only, for everyone
  if (!s || !has('owner', 'admin') || !['trial', 'active'].includes(s.status)) { box.innerHTML = ''; return; }
  const end = s.status === 'trial' ? trialEnd(s) : s.sub_ends; if (!end) { box.innerHTML = ''; return; }
  const n = Math.round((new Date(end + 'T12:00:00Z') - new Date(today() + 'T12:00:00Z')) / 864e5), trial = s.status === 'trial';
  const what = trial ? tr('تجربتك المجانية') : tr('اشتراكك');
  const unproven = trial && !s.payroll_proven_on && n >= 0;   // 0212: the trial waits for the first approved payroll
  const msg = n < 0 ? (trial ? tr('انتهت تجربتك المجانية') : tr('انتهى اشتراكك')) + ` (<span class="num">${esc(end)}</span>)`
    : unproven ? `${esc(tr('تجربتك المجانية مستمرة حتى تعتمد أول مسير رواتب حقيقي، ثم 7 أيام لتقرر'))} · ${esc(tr('بحد أقصى'))} <span class="num">${esc(end)}</span> <a href="#/payroll">${esc(tr('مسير الرواتب'))}</a>`
    : `${esc(what)}: <b>${esc(tr(daysAr(n)))}</b> · ${esc(tr('تنتهي'))} <span class="num">${esc(end)}</span>`;
  const act = trial ? tr('اشترك الآن') : tr('جدّد الاشتراك');
  box.innerHTML = `<div class="subbar ${n < 0 ? 'bad' : n <= 3 ? 'warn' : ''}" role="status"><span>${msg}</span>
    ${trial || n <= 60 ? `<button type="button" class="btn sm${n <= 3 ? ' pri' : ''}" id="subpay">${esc(act)}</button>` : ''}</div>${seatStrip()}`;
  const sp = $('#subpay', box); if (sp) sp.onclick = () => afterRest(() => cardPayOpen());   // 0230: card payment when Waad switched it on, else the contact page
}
// 80% and 90% of the plan's limit of employees: said before the day it stops the next hire
const seatPct = p => p && +p.max > 0 ? Math.floor(100 * (+p.employees || 0) / +p.max) : 0;
function seatStrip() {
  const p = S.plan, k = seatPct(p); if (k < 80 || !has('owner', 'admin')) return '';
  return `<div class="subbar ${k >= 100 ? 'bad' : k >= 90 ? 'warn' : ''}" role="status"><span>${esc(tr('عدد الموظفين'))}: <b class="num">${+p.employees} / ${+p.max}</b> (<span class="num">${k}%</span>) · ${esc(tr(k >= 100 ? 'وصلت إلى حد باقتك' : 'اقتربت من حد باقتك'))}</span> <a class="btn sm${k >= 90 ? ' pri' : ''}" href="#/settings?seats=1">${esc(tr('زيادة عدد الموظفين'))}</a></div>`;
}
// what more employees cost: the price of each one above those the plan includes, for the days left of the subscription
function seatCost(p, add, daysLeft, once) {
  const inc = +p.included || 0, now = +p.employees || 0, more = Math.max(0, now + add - inc) - Math.max(0, now - inc), month = Math.round(more * (+p.extra || 0) * 100) / 100, d = Math.max(0, Math.min(366, +daysLeft || 0));
  return { more, month, left: Math.round(month * (once ? 10 : 12) * Math.min(d, 365) / 365 * 100) / 100, over: +p.max > 0 && now + add > +p.max };
}
// announcements from Waad (admin site → «الإعلانات»): shown above every screen until the user closes them
async function drawAnn() {
  const box = $('#ann'); if (!box) return;
  const seen = LS.get('waad.annseen') || [], rows = (await db.rpc('my_announcements').catch(() => [])).filter(a => !seen.includes(a.id));
  box.innerHTML = rows.map(a => `<div class="ann${a.level === 'warn' ? ' warn' : ''}" role="status"><span data-nt>${esc(LANG === 'en' && a.body_en ? a.body_en : a.body_ar)}</span>
    <button type="button" class="x" data-ann="${esc(a.id)}" aria-label="إغلاق">×</button></div>`).join('');
  $$('[data-ann]', box).forEach(b => b.onclick = () => { LS.set('waad.annseen', [...seen, b.dataset.ann].slice(-50)); b.parentElement.remove(); });
}
const NI = { chat: 'M4 5h16v11H9l-5 4z', calc: 'M6 3h12v18H6zM9 7h6M9 11h.01M12 11h.01M15 11h.01M9 15h.01M12 15h.01M15 15h.01M9 18h6', archive: 'M3 5h18v4H3zM5 9v10h14V9M10 13h4', help: 'M12 21a9 9 0 1 0 0-18a9 9 0 0 0 0 18zM9.5 9a2.5 2.5 0 1 1 3.5 2.3c-.6.3-1 .9-1 1.6V14M12 17h.01', tool: 'M14.5 5.5a4 4 0 0 0 4 5.6l-8.6 8.6a2 2 0 0 1-2.8-2.8l8.6-8.6a4 4 0 0 0-1.2-2.8z', key: 'M8 15a4 4 0 1 1 3.4-6.1L21 9v3h-2v2h-2v1h-5.6A4 4 0 0 1 8 15z', building: 'M4 21V5l8-2v18M12 9h8v12M7 8h2M7 12h2M7 16h2M15 13h2M15 17h2M2 21h20', food: 'M7 3v8M5 3v5a2 2 0 0 0 4 0V3M7 11v10M17 3c-2 0-3 3-3 6s1 3 3 3v9', heart: 'M12 20s-7-4.5-7-10a4 4 0 0 1 7-2.6A4 4 0 0 1 19 10c0 5.5-7 10-7 10z', lock: 'M6 11h12v10H6zM8 11V7a4 4 0 0 1 8 0v4', pen: 'M4 20l4-1 11-11-3-3L5 16zM14 6l3 3', home: 'M3 11l9-8 9 8v9a1 1 0 0 1-1 1h-5v-6h-6v6H4a1 1 0 0 1-1-1z', chart: 'M4 20V11M10 20V5M16 20v-7M21 20H3', clock: 'M12 3a9 9 0 1 0 0 18a9 9 0 0 0 0-18zM12 7v5l3 2',
  doc: 'M7 3h7l5 5v13H7zM14 3v5h5M10 13h6M10 17h6', user: 'M12 12a4 4 0 1 0 0-8a4 4 0 0 0 0 8zM4 21c0-4 4-6 8-6s8 2 8 6', users: 'M9 11a4 4 0 1 0 0-8a4 4 0 0 0 0 8zM2 21c0-3.5 3-5.5 7-5.5s7 2 7 5.5M16 3.5a4 4 0 0 1 0 7.5M18 15.5c2.4.6 4 2.3 4 5.5',
  check: 'M20 6L9 17l-5-5', money: 'M3 6h18v12H3zM3 10h18M7 15h3', cal: 'M4 5h16v16H4zM4 9h16M8 3v4M16 3v4', org: 'M10 3h4v4h-4zM4 17h4v4H4zM16 17h4v4h-4zM12 7v5M6 17v-3h12v3',
  shield: 'M12 3l8 3v6c0 5-3.5 8-8 9c-4.5-1-8-4-8-9V6z', plane: 'M21 4L3 11l7 3 3 7z', flow: 'M5 4h4v4H5zM15 16h4v4h-4zM7 8v3a3 3 0 0 0 3 3h4a3 3 0 0 1 3 3v-1',
  cart: 'M3 4h2l2 12h11l2-8H6M9 20h.01M18 20h.01', box: 'M3 7l9-4 9 4v10l-9 4-9-4zM3 7l9 4 9-4M12 11v10', book: 'M5 4h11a3 3 0 0 1 3 3v13H8a3 3 0 0 1-3-3zM5 17a3 3 0 0 1 3-3h11',
  gear: 'M4 6h9M17 6h3M15 4v4M4 12h3M11 12h9M9 10v4M4 18h11M19 18h1M17 16v4', star: 'M12 3l2.7 5.6 6.1.9-4.4 4.3 1 6.1L12 17l-5.4 2.9 1-6.1L3.2 9.5l6.1-.9z', grad: 'M2 9l10-5 10 5-10 5zM6 11v5c3 2 9 2 12 0v-5',
  search: 'M11 4a7 7 0 1 0 0 14a7 7 0 0 0 0-14zM21 21l-5-5', truck: 'M2 6h11v10H2zM13 9h4l4 4v3h-8M6 19a2 2 0 1 0 0-.01M17 19a2 2 0 1 0 0-.01', swap: 'M4 8h14l-3-3M20 16H6l3 3' };
const NAV_IC = { mywork: 'check', deptwork: 'users', reportto: 'users', consumer: 'shield', fieldreps: 'users', techboard: 'cal', trips: 'truck', myvisits: 'check', mytrips: 'truck', traincal: 'cal', lti: 'star', profwage: 'money', wagehold: 'money', govaffairs: 'building', govviol: 'shield', mygov: 'check', govreq: 'doc', housingtix: 'tool', housinginsp: 'check', camptrans: 'truck', myhousing: 'home', mylti: 'star', hse: 'shield', fleet: 'truck', vehicles: 'truck', iaudit: 'check', premises: 'building', myservices: 'building', corrrep: 'chart', safetyinsp: 'shield', teamtoday: 'users', myteam: 'users', teamroster: 'cal', teamdev: 'doc', teammsg: 'doc', hrstart: 'check', subcon: 'truck', mfgsched: 'cal', mfgcost: 'money', batchcerts: 'check', drivers: 'truck', scmkpi: 'chart', seasons: 'cal', fcacc: 'chart', safetystock: 'shield', mps: 'cal', sop: 'users', distplan: 'truck', trreq: 'swap', scmset: 'gear', shipments: 'truck', intransit: 'truck', sopurch: 'cart', servcerts: 'check', holds: 'lock', trace: 'search', stockfig: 'chart', mfgplan: 'cal', breakdowns: 'tool', stockset: 'gear', mycount: 'check', home: 'home', supqual: 'shield', expedite: 'truck', rts: 'swap', itemsup: 'clock', pplan: 'cal', spendx: 'chart', purchmatrix: 'check', catalog: 'cart', committee: 'users', fs: 'chart', eosprov: 'money', assetops: 'box', closetasks: 'check', subledger: 'check', books: 'book', auditpack: 'shield', acctfirm: 'users', budgetctl: 'chart', treasury: 'money', fxacct: 'swap', bankrules: 'gear', netting: 'swap', vendorrec: 'check', sod: 'shield', it: 'gear', myit: 'help', legal: 'shield', mylegal: 'chat', gov: 'org', strategy: 'flow', boardpay: 'money', doa: 'book', myres: 'check', docappr: 'check', board: 'org', accesslog: 'lock', agreements: 'pen', allocation: 'swap', archive: 'archive', bankmatch: 'check', bins: 'box', bookings: 'cal', branches: 'building', calendar: 'cal', careerpaths: 'flow', mypath: 'flow', jobsin: 'users', changes: 'clock', chat: 'chat', companydocs: 'archive', competencies: 'star', consignment: 'truck', courses: 'grad', crmlost: 'chart', csat: 'heart', customer: 'user', customfields: 'gear', dailypay: 'money', dash: 'chart', deferred: 'clock', delegate: 'key', demand: 'chart', dims: 'org', directory: 'users', dunning: 'money', emp: 'user', exit: 'user', exitresults: 'chart', expats: 'plane', facilities: 'building', fieldjobs: 'tool', forecast: 'chart', fxreval: 'swap', grievance: 'chat', grievances: 'chat', guide: 'help', help: 'help', housing: 'home', kiosks: 'clock', kitchen: 'food', kudos: 'heart', landed: 'truck', leases: 'building', leaveadv: 'money', leaveprov: 'money', letter: 'pen', maintenance: 'tool', marketing: 'chat', mfg: 'tool', migrate: 'swap', monthclose: 'lock', mybooks: 'book', mycourses: 'grad', mydash: 'chart', mydeliveries: 'truck', myjobs: 'tool', myreports: 'chart', mytime: 'clock', ninebox: 'chart', offline: 'gear', okrs: 'star', order: 'cart', otbudget: 'money', pagreements: 'pen', payequity: 'chart', payrun: 'money', picking: 'box', pos: 'cart', predict: 'chart', prepaid: 'money', pricelists: 'money', privacy: 'lock', probation: 'check', projects: 'flow', promos: 'star', purchappr: 'check', quality: 'check', ratios: 'chart', recurring: 'swap', rentals: 'key', rep: 'user', report: 'chart', reps: 'users', resources: 'users', restsetup: 'food', retention: 'archive', rooms: 'building', salaryreview: 'money', scenarios: 'chart', shoporders: 'cart', sign: 'pen', spend: 'money', statement: 'book', subscriptions: 'swap', succession: 'org', supinbox: 'archive', support: 'help', tables: 'food', tickets: 'chat', kb: 'book', rma: 'tool', cscontracts: 'pen', complaints: 'shield', csdash: 'chart', cssetup: 'gear', tools: 'calc', variants: 'box', visitors: 'user', webchat: 'chat', welcome: 'home', wht: 'money', workcenters: 'tool', zakat: 'money', contractrev: 'chart', ecl: 'shield', invwd: 'box', commissions: 'money', supscore: 'star', labels: 'box', giftcards: 'money', safety: 'shield', audit: 'shield', analytics: 'chart', attendance: 'clock', att: 'clock', requests: 'doc', payslips: 'money', reviews: 'star', profile: 'user', policies: 'book', org: 'org', approvals: 'check', clearance: 'shield',
  hrdash: 'chart', compliance: 'shield', roles: 'users', secaudit: 'shield', permissions: 'shield', onboarding: 'users', announcements: 'doc', surveys: 'chart', workforce: 'users', expensepolicy: 'money', employees: 'users', docs: 'doc', roster: 'cal', leavecal: 'cal', dues: 'clock', loans: 'money', estabs: 'building', govfees: 'money', workreg: 'book', safetykpi: 'chart', grouphr: 'org', attreview: 'search', insfile: 'doc', penalties: 'shield', payroll: 'money', eos: 'money', nitaqat: 'chart', travel: 'plane', workflows: 'flow', recruit: 'search', training: 'grad',
  hrreports: 'chart', forms: 'doc', crm: 'users', rfq: 'doc', serials: 'check', grades: 'chart', insurance: 'shield', trainplan: 'cal', platform: 'gear', sales: 'cart', quotes: 'doc', orders: 'cart', deliveries: 'truck', purchreq: 'doc', porders: 'box', receipts: 'truck', warehouses: 'box', transfers: 'swap', counts: 'check', expiry: 'cal', reorder: 'cart', parties: 'users', purchases: 'box', payments: 'swap', items: 'box', journal: 'book', reports: 'chart', coa: 'book', bankrec: 'check', cheques: 'doc', petty: 'money', mypetty: 'money', currencies: 'swap', opening: 'book', assets: 'box', costcenters: 'org', budgets: 'chart', periods: 'shield', users: 'users', settings: 'gear' };
const navIcon = h => `<svg class="ni" viewBox="0 0 24 24" aria-hidden="true"><path d="${NI[NAV_IC[h.split('/')[1]]] || NI.doc}"/></svg>`;
// related screens share one menu entry and show tabs to each other inside the page (a cycle)
const NAV_CYCLES = [['دورة البيع', ['#/quotes', '#/orders', '#/deliveries', '#/backorders', '#/sales']], ['دورة الشراء', ['#/purchreq', '#/rfq', '#/porders', '#/receipts', '#/purchases']],
  // «زائدة» 2026-12-22: attendance with its devices and the offline switches, the shifts with their tools, the leaves with their policies
  ['الحضور والانصراف', ['#/att', '#/attreport', '#/attreview', '#/attfaces', '#/facecfg', '#/kiosks', '#/attdevices']], ['الورديات', ['#/roster', '#/autoroster', '#/flexshifts']], ['الإجازات', ['#/leavecal', '#/leavebal', '#/leavepol', '#/leaveplan']],
  ['الرواتب', ['#/payroll', '#/offcycle', '#/retro', '#/payhelp', '#/payvar', '#/gosirecon', '#/housingadv', '#/costsplit', '#/leaveadv', '#/dailypay', '#/abroad', '#/loans', '#/wagehold', '#/estabs', '#/inkind', '#/paygroups']], ['نهاية الخدمة', ['#/eos', '#/dues', '#/clearance', '#/eosliab']],
  // 0305: one subject, one entry: onboarding with its tasks, the review form with its set-up, the raise matrix inside the salary review
  ['التهيئة والتجربة', ['#/onboarding', '#/onboardplus', '#/onbprogress', '#/probation']], ['تقييم الأداء', ['#/perfcycle', '#/reviews', '#/myperf', '#/perfsetup', '#/pip', '#/okrs']], ['الزيادات والمكافآت', ['#/salaryreview', '#/merit', '#/lti']],
  ['المخالفات ولائحة العمل', ['#/penalties', '#/workreg', '#/absence']], ['السلامة المهنية', ['#/safety', '#/safetykpi', '#/hse', '#/safetyinsp']], ['فريقي اليوم', ['#/teamtoday', '#/myteam', '#/teamroster', '#/teamdev']], ['التأمين الطبي', ['#/insurance', '#/insfile']], ['لوحة الموارد البشرية والامتثال', ['#/hrdash', '#/compliance', '#/duties', '#/wpsindex', '#/grouphr']], ['مطابقة البنك', ['#/bankrec', '#/bankmatch', '#/bankrules']],
  ['الإقفال', ['#/monthclose', '#/closetasks', '#/subledger', '#/periods']], ['التدريب والتطوير', ['#/training', '#/traincal', '#/trainplan', '#/idp', '#/courses', '#/hadaf']],
  // 2026-12-04 (owner's go-ahead): fewer menu links, nothing removed — each group opens its screens as tabs
  // «زائدة» 2026-12-22: my dashboards and my reports one entry; the departments' dashboards, the interactive report and the forecasts another
  ['لوحاتي وتقاريري', ['#/mydash', '#/myreports']],
  ['لوحة التحكم', ['#/dash/exec', '#/dash/group', '#/dash/branches', '#/dash/finance', '#/dash/sales', '#/dash/supply', '#/dash/hr', '#/dash/departments', '#/report', '#/kpiboard', '#/swot', '#/limits', '#/empcost', '#/reportto', '#/rptsent', '#/predict']],
  ['مراكز التكلفة والأبعاد', ['#/costcenters', '#/dims']], ['الموارد والسعة', ['#/resources', '#/resbook']],   // 0334
  [m => m.every(i => /فريقي/.test(i.t)) ? 'مواهب فريقي' : 'إدارة المواهب', ['#/competencies', '#/succession', '#/ninebox', '#/careerpaths', '#/payequity']],
  ['التواصل مع الموظفين', ['#/announcements', '#/surveys', '#/pulse', '#/grievances', '#/exitresults']],
  ['الموظفون والمستندات', ['#/employees', '#/docs', '#/org', '#/orgplan']],
  ['الوافدون والتوطين', ['#/nitaqat', '#/profwage', '#/expats', '#/govfees', '#/housing', '#/travel']],
  // 0322: government relations in one entry; the workers' housing services in another
  ['الأسطول', ['#/fleet', '#/vehicles', '#/fleetrpt']],   // 0338: trips and requests, the vehicles, the monthly report
  ['الشؤون الحكومية', ['#/govaffairs', '#/govviol']], ['السكن العمالي: الخدمات', ['#/housingtix', '#/housinginsp', '#/camptrans']],
  // «زائدة» 2026-12-22 (group A): one entry per subject, its screens as tabs; nothing removed
  ['ملفي', ['#/emp', '#/profile']], ['طلباتي', ['#/requests', '#/myleave']], ['الاعتمادات', ['#/myappr', '#/approvals', '#/docappr']], ['الصلاحيات والتفويض', ['#/permissions', '#/roles', '#/delegate']],
  ['التوظيف', ['#/recruit', '#/candhub', '#/offers', '#/interviews', '#/talentpool', '#/referrals', '#/recruitabroad', '#/formeremps']], ['هيكل الوظائف', ['#/positions', '#/grades', '#/jobdesc', '#/jobhistory']],
  ['تخطيط تكلفة العمالة', ['#/workforce', '#/paybudget', '#/paymarket', '#/otbudget']], ['تقارير الموارد البشرية', ['#/hrreports', '#/hranalytics']],
  [m => m.some(i => i.h === '#/assets' || i.h === '#/assetops' || i.h === '#/leases' || i.h === '#/lessor') ? 'الأصول والإيجارات' : 'الصيانة', ['#/assets', '#/assetops', '#/leases', '#/lessor', '#/maintenance', '#/breakdowns']], ['الموازنات', ['#/budgets', '#/budgetctl', '#/scenarios']], ['العملات', ['#/currencies', '#/fxreval']],
  ['التسويات الدورية', ['#/prepaid', '#/deferred', '#/leaveprov', '#/eosprov', '#/contractrev', '#/ecl', '#/invwd']], ['الشيكات والعهد', ['#/cheques', '#/petty', '#/cards']], ['القوائم المالية', ['#/fs', '#/segments', '#/eps']], ['الذمم والمقاصة', ['#/netting', '#/vendorrec']], ['الخزينة', ['#/treasury', '#/facilities']], ['الرقابة والتدقيق', ['#/sod', '#/auditpack', '#/acctfirm']], ['الضرائب والزكاة', ['#/tax', '#/books']],
  ['خدمة العملاء', ['#/tickets', '#/webchat', '#/fieldjobs', '#/techboard', '#/kb', '#/rma', '#/complaints', '#/csat', '#/csdash', '#/cssetup']], ['الأسعار والعروض', ['#/pricelists', '#/itemopts', '#/promos', '#/giftcards', '#/rebates']],
  ['التخزين والتجهيز', ['#/bins', '#/picking', '#/putaway', '#/waves']], ['التصنيع', ['#/mfg', '#/mfgexec', '#/bomver', '#/wip', '#/mfgplan', '#/mfgsched', '#/workcenters', '#/oee', '#/myfloor', '#/mps', '#/subcon', '#/mfgcost', '#/mfgset']], ['الجرد', ['#/counts', '#/cyclecount']], ['الجودة والتتبع', ['#/quality', '#/holds', '#/trace', '#/batchcerts']],
  // «زائدة» 2026-12-22 (owner's list): one subject, one page with tabs; the old addresses still open
  ['الاشتراكات والفواتير المتكررة', ['#/subscriptions', '#/recurring']], ['الفرص والتسويق', ['#/crm', '#/marketing', '#/crmrules', '#/salesmail', '#/audience', '#/events', '#/consents']], ['المحتوى والرسائل', ['#/content', '#/mailings', '#/pr']], ['المطعم', ['#/tables', '#/kitchen', '#/restsetup', '#/recipes']],
  ['المندوبون والمناطق', ['#/reps', '#/fieldreps', '#/territories']], ['المتجر والقنوات', ['#/shoporders', '#/channels', '#/storelinks']],   // 0329, 0361
  ['الائتمان والخصومات', ['#/creditlog', '#/priceappr', '#/custgroups']],   // 0323
  ['إعادة الطلب', ['#/reorder', '#/itemsup', '#/demand', '#/safetystock']], ['تخطيط الطلب والعمليات', ['#/seasons', '#/fcacc', '#/sop', '#/distplan']], ['التحويلات', ['#/transfers', '#/trreq', '#/sitereqs']], ['الاستيراد والشحنات', ['#/shipments', '#/intransit']],
  ['إعدادات المخزون والمشتريات', ['#/stockset', '#/scmset']], ['اعتماد المشتريات', ['#/purchappr', '#/purchmatrix']], ['الموردون', ['#/parties/supplier', '#/supscore', '#/supqual']], ['الإنفاق', ['#/spend', '#/spendx']]];
let NAV_MINE = new Set();   // every screen the menu gives this person, whatever entry it is folded into (0371)
let NAV_TABS = {};   // route → [[route, title], …] of its cycle, as the menu built it for this person
function navMerge(items) {
  NAV_TABS = {};
  NAV_CYCLES.forEach(([title, hs]) => {
    let mem = items.filter(i => !i.g && hs.includes(i.h));
    if (mem.length < 2) return;
    // «زائدة» 2026-12-22: the entry sits in the menu group holding most of the cycle's links (a tie keeps the first); a link from another group
    // joins as a tab unless that group's copy of the same screen is already in (an employee's own #/breakdowns stays in «خدماتي»)
    let gi = '', gOf = new Map(); items.forEach(i => { if (i.g) gi = i.g; else gOf.set(i, gi); });
    const cnt = {}; mem.forEach(i => cnt[gOf.get(i)] = (cnt[gOf.get(i)] || 0) + 1);
    const home = mem.reduce((b, i) => cnt[gOf.get(i)] > cnt[gOf.get(b)] ? i : b, mem[0]), hg = gOf.get(home), inG = mem.filter(i => gOf.get(i) === hg);
    mem = [...inG, ...mem.filter(i => gOf.get(i) !== hg && !inG.some(j => j.h === i.h))].filter((i, n, a) => a.findIndex(j => j.h === i.h) === n);
    if (mem.length < 2) return;
    const tabs = mem.map(i => [i.h, i.t]); tabs.forEach(([h]) => NAV_TABS[h] = tabs);
    const k = items.indexOf(mem[0]);
    items.splice(k, 1, { h: mem[0].h, t: typeof title === 'function' ? title(mem) : title, cyc: tabs.map(x => x[0]), pill: mem.reduce((a, i) => a + (+i.pill || 0), 0) || '' });
    mem.slice(1).forEach(m => items.splice(items.indexOf(m), 1));
  });
  return items;
}
// the tabs of a cycle at the top of each of its pages
function cycleTabs(page, key) {
  const all = NAV_TABS[key]; if (!all || $('.ctabs', page)) return;
  const tabs = all.filter(t => t[0] === key || !routeDenied(t[0])); if (tabs.length < 2) return;
  const a = ([h, t]) => `<a href="${h}" class="${h === key ? 'on' : ''}"${h === key ? ' aria-current="page"' : ''}>${esc(tr(t))}</a>`, many = tabs.length > 8;
  const top = many ? tabs.filter((t, i) => i < 6 || t[0] === key) : tabs, more = many ? tabs.filter(t => !top.includes(t)) : [];   // a long cycle (payroll): the rest under «المزيد»
  page.insertAdjacentHTML('afterbegin', `<nav class="tabs ctabs" aria-label="${esc(tr('أقسام هذه الدورة'))}" style="margin-bottom:12px;flex-wrap:wrap">${top.map(a).join('')}${more.length ? `<details class="ctmore"><summary>${esc(tr('المزيد'))} ▾</summary><div>${more.map(a).join('')}</div></details>` : ''}</nav>`);
}
// «القائمة المبسطة» (owner, 2026-12-05): a small company sees the everyday screens first; «عرض كل الصفحات» shows everything and is remembered
// on the device (localStorage waad.navfull). Only for menus longer than 25 links; search (Ctrl+K) and every link still open any screen.
const NAV_SIMPLE = new Set(['#/home', '#/storebooks', '#/attendance', '#/myit', '#/it', '#/legal', '#/mylegal', '#/gov', '#/doa', '#/myres', '#/docappr', '#/board', '#/emp', '#/requests', '#/payslips', '#/profile', '#/approvals', '#/myappr', '#/guide',
  '#/hrstart', '#/mywork', '#/deptwork', '#/teamtoday', '#/teammsg', '#/employees', '#/docs', '#/att', '#/leavecal', '#/payroll', '#/eos', '#/compliance', '#/recruit',
  '#/payments', '#/journal', '#/reports', '#/coa', '#/sales', '#/quotes', '#/pos', '#/parties/customer', '#/purchases', '#/parties/supplier', '#/items',
  '#/projects', '#/settings', '#/users', '#/migrate', '#/welcome']);
function drawNav() {
  const cur = location.hash.split('?')[0] || '#/home', opened = LS.get('waad.navopen');
  const isOn = i => cur === i.h || (cur.startsWith(i.h + '/') && i.h !== '#/home') || (i.cyc || []).some(h => cur === h || cur.startsWith(h + '/'));
  const mine = navItems().filter(i => i.g || (modOn(routeModule(i.h)) && (S.premium || !PREMIUM_ROUTES.includes(i.h)) && !(S.lim && WHOLE_ROUTES.includes(i.h)) && !viewShut(i.h)));
  NAV_MINE = new Set(mine.filter(i => i.h).map(i => i.h.split('?')[0]));   // 0371: before the merging: a screen folded into a cycle's tabs is still his
  const all = navMerge(mine);
  // 0293: the focused menu follows the activity, the size and the owner's pins (fit.js navFocus); the choice is kept in the account (navFull)
  const links = all.filter(i => !i.g).length, full = typeof navFull === 'function' ? navFull() : LS.get('waad.navfull') === true, simple = links > 25 && !full;
  const keep = i => i.g || !simple || (typeof navFocus === 'function' ? navFocus(i) : NAV_SIMPLE.has(i.h) || i.h.startsWith('#/forms') || (i.cyc || []).some(h => NAV_SIMPLE.has(h))) || isOn(i);
  const shown = all.filter(keep), groups = [{ g: null, items: [] }]; (simple && typeof fitOrder === 'function' ? fitOrder(shown) : shown).forEach(i => i.g ? groups.push({ g: i.g, items: [] }) : groups[groups.length - 1].items.push(i));
  // only the section of the open screen is unfolded (and the one the person opened last); the others stay folded
  const multi = groups.filter(x => x.g && x.items.length).length > 1;
  $('#nav').innerHTML = groups.filter(x => x.items.length).map(x => { const open = !x.g || !multi || x.items.some(isOn) || (opened || [])[0] === x.g;
    const lk = i => `<a href="${i.h}" class="${isOn(i) ? 'on' : ''}">${navIcon(i.h)}<span class="nt">${esc(i.t)}</span>${i.pill ? `<span class="pill">${i.pill}</span>` : ''}</a>`;
    // 0337: a long HR group shows its links in folding sub-sections (hrf1pure.js HF1.split); the one with the open screen stays open
    const sp = x.g && typeof HF1 !== 'undefined' && /الموارد البشرية/.test(x.g) ? HF1.split(x.items) : null;
    return `${x.g ? `<button type="button" class="grp" data-grp="${esc(x.g)}" aria-expanded="${open}">${esc(x.g)}<span class="chev">▾</span></button>` : ''}<div class="nitems" ${open ? '' : 'hidden'}>${sp ? sp.map(z => { const so = z.items.some(isOn);
      return `<button type="button" class="grp sgrp" data-sgrp="${esc(z.sub)}" aria-expanded="${so}">${esc(tr(z.sub))}<span class="chev">▾</span></button><div class="nitems" ${so ? '' : 'hidden'}>${z.items.map(lk).join('')}</div>`; }).join('') : x.items.map(lk).join('')}</div>`; }).join('')
    + (links > 25 ? `<button type="button" class="navmode" id="navmode">${esc(tr(simple ? 'عرض كل الصفحات' : 'القائمة المبسطة'))}</button>` : '')
    + (typeof navFocus === 'function' && !IN_APP ? `<a class="small" href="#/fit" style="display:block;padding:2px 10px">${esc(tr('تخصيص القائمة'))}</a>` : '');
  if ($('#navmode')) $('#navmode').onclick = () => { if (typeof navFullSave === 'function') navFullSave(simple); else LS.set('waad.navfull', simple ? true : false); drawNav(); };
  // opening a section folds the others (the section of the open screen stays open)
  $$('[data-grp]', $('#nav')).forEach(b => b.onclick = () => { const g = b.dataset.grp, box = b.nextElementSibling, open = box.hidden;
    if (open) $$('[data-grp]', $('#nav')).forEach(o => { if (o !== b && !o.nextElementSibling.querySelector('a.on')) { o.nextElementSibling.hidden = true; o.setAttribute('aria-expanded', 'false'); } });
    box.hidden = !open; b.setAttribute('aria-expanded', open); LS.set('waad.navopen', open ? [g] : []); });
  $$('[data-sgrp]', $('#nav')).forEach(b => b.onclick = () => { const box = b.nextElementSibling, open = box.hidden; box.hidden = !open; b.setAttribute('aria-expanded', open); });
  $$('a', $('#nav')).forEach(a => a.addEventListener('click', () => $('#side') && $('#side').classList.remove('open')));
}
async function refreshCounts() { if (S.view) { NAVC = { approvals: 0 }; drawNav(); return drawBell(); } await waadReady();   // on the first start the home page counts its own; the menu's wait for the rest of the page
  // the home page that opened before the rest of the page counted the approvals and documents a moment ago (home.js NAVC.fresh, once)
  const fresh = NAVC.fresh && Date.now() - NAVC.fresh < 30000; NAVC.fresh = 0;
  try { const [p, d, pen] = await Promise.all([fresh ? null : pendingForMe(), isHR() && !fresh ? docAlertCount() : null,   // one round
      isHR() ? db.get('penalties', { company_id: 'eq.' + S.cid, status: 'eq.open', select: 'id' }).catch(() => []) : null]);
    if (p) NAVC.approvals = p.length; if (d != null) NAVC.docs = d; if (pen) NAVC.pen = pen.length; drawNav(); } catch (e) {} drawBell(); }

/* ===== notifications bell: built from what already needs attention — nothing extra is stored ===== */
const seenKey = () => 'waad.seen.' + ((S.session && S.session.user) || {}).id + '.' + S.cid;
let NOTIFS = [], BELL_AT = 0, BELL_CO = null;
// 0340: a bell line that waits for this person's decision (approval, consent, vote): by its screen, or by its words (Arabic or English)
const APPR_LINK = /^#\/(approvals|docappr|purchappr|priceappr|payroll\/|budgetctl\?t=sub|bomver\?t=eco|gate\?t=mp)/;
const APPR_WORDS = /بانتظار (اعتماد|موافقت|تصويت|قرار)|waiting for (your|a second)|awaiting (your|finance|hr) |for your (approval|vote|decision)/i;
const apprLike = (t, h) => APPR_WORDS.test(String(t || '')) || APPR_LINK.test(String(h || ''));
async function loadNotifs() {
  await waadReady();   // the departments' notices (finNotifs, csNotifs…) live in the rest of the page
  const out = [], td = today(), add = (t, h, o = {}) => out.push(Object.assign({ t: String(t).replace(/^(\d+) (\D.*)$/s, '$2: $1'), h, appr: apprLike(t, h) }, o));   // 0371: «قرارات: 1», not «1 قرارات»
    // 0340: «بانتظار اعتمادي» lists the appr ones
  const safe = p => p.catch(() => null);
  const [mine, myReqs, alerts, prob, myDocs, pens, myPens] = await Promise.all([
    safe(pendingForMe()),
    S.emp ? safe(db.get('requests', { employee_id: 'eq.' + S.emp, status: 'in.(approved,rejected)', order: 'decided_at.desc', limit: 10 })) : null,
    isHR() ? safe(db.rpc('doc_alerts', { p_company: S.cid, p_within: 30 })) : null,
    isHR() ? safe(db.rpc('probation_ends', { p_company: S.cid })) : null,
    S.emp ? safe(db.get('employee_documents', { employee_id: 'eq.' + S.emp, expiry_date: 'lte.' + new Date(Date.now() + 30 * 864e5).toISOString().slice(0, 10) })) : null,
    isHR() ? safe(db.get('penalties', { company_id: 'eq.' + S.cid, status: 'in.(open,applied)', select: 'id,status,inv_on,griev_on,griev_result' })) : null,
    S.emp ? safe(db.get('penalties', { employee_id: 'eq.' + S.emp, status: 'in.(open,applied)', select: 'id,status,inv_on,emp_defense,notified_on,griev_on' })) : null]);
  if (mine && mine.length) add(mine.length + ' طلبات بانتظار اعتمادك', '#/approvals', { hot: 1 });
  if (has('owner', 'admin', 'hr', 'finance')) (await safe(db.get('payroll_runs', { company_id: 'eq.' + S.cid, status: 'eq.draft', select: 'id,year,month,hr_ok_at,fin_ok_at,return_note,prepared_by' })) || []).forEach(r => {
    const t = !r.hr_ok_at ? (r.return_note && has('owner', 'admin', 'hr') ? 'أُعيد مسير الرواتب للتعديل' : r.prepared_by && r.prepared_by !== S.session.user.id && has('owner', 'admin', 'hr') ? 'مسير رواتب بانتظار اعتماد الموارد البشرية' : null) : !r.fin_ok_at ? (has('owner', 'finance') ? 'مسير رواتب بانتظار اعتماد المالية' : null) : (has('owner') ? 'مسير رواتب بانتظار اعتمادك النهائي' : null);
    if (t) add(tr(t) + ' ' + r.month + '/' + r.year, '#/payroll/' + r.id, { hot: 1 }); });
  (S.deleg || []).filter(x => Date.now() - new Date(x.granted_at) < 14 * 864e5).forEach(x => add(tr('أُعطيت صلاحية') + ': ' + tr(FPERMS[x.perm] || x.perm) + (x.granted_by_name ? ' — ' + x.granted_by_name : ''), x.perm.startsWith('hr_pay') ? '#/payroll' : x.perm.startsWith('hr_att') ? '#/att' : '#/home', { at: x.granted_at }));
  if (has('owner', 'admin', 'finance')) { const pa = (await safe(db.rpc('purchase_approvals', { p_company: S.cid })) || []).filter(x => !x.mine || has('owner')); NAVC.pappr = pa.length;
    if (pa.length) add(pa.length + ' ' + tr('مستندات شراء بانتظار اعتمادك'), '#/purchappr', { hot: 1 }); }
  { const ai = (await safe(db.rpc('appr_inbox', { p_company: S.cid }))) || []; NAVC.appr = ai.length; if (ai.length) add(ai.length + ' ' + tr('مستندات مالية بانتظار اعتمادك'), '#/docappr', { hot: 1 }); }   // 0228
  // 0275: the result of what I sent for approval (a representative's return among them), for two weeks
  { const md = await safe(db.get('appr_requests', { company_id: 'eq.' + S.cid, maker: 'eq.' + S.session.user.id, status: 'in.(approved,rejected)', decided_at: 'gte.' + new Date(Date.now() - 14 * 864e5).toISOString(), order: 'decided_at.desc', limit: 20, select: 'id,no,doc_type,status,decided_at' }));
    (md || []).forEach(r => add(tr(r.status === 'approved' ? 'اعتُمد طلبك، أصدر المستند من «طلباتي»' : 'رُفض طلبك، افتحه لترى السبب') + ' — ' + tr(AP_TYPES[r.doc_type] || r.doc_type) + ' ' + r.no, '#/docappr?t=mine', { at: r.decided_at, hot: r.status === 'approved' ? 1 : 0, ok: r.status === 'approved' })); }
  if ((has('owner', 'admin', 'finance') || (has('accountant') && can('reports'))) && modOn('finance')) (await safe(db.rpc('filing_calendar', { p_company: S.cid })) || [])   // 0211: filings due within 10 days
    .filter(d => !d.open && d.days <= 10).forEach(d => add(tr({ vat: 'إقرار ضريبة القيمة المضافة', zakat: 'إقرار الزكاة', wht: 'توريد ضريبة الاستقطاع', deposit: 'إيداع القوائم المالية' }[d.kind]) + ' ' + tr('آخر موعده') + ' ' + d.due, d.kind === 'deposit' ? '#/acctfirm' : '#/mybooks', { hot: 1 }));
  if (legalR()) { const h = await safe(db.get('law_firm_requests', { company_id: 'eq.' + S.cid, held_at: 'not.is.null', select: 'id' })); if (h && h.length) add(tr('توقف اطلاع مكتب المحاماة، راجع طلباتك له ووافق من جديد') + ': ' + h.length, '#/legal?t=firms', { hot: 1 }); }   // 0380
  if (has('owner', 'admin', 'finance') && modOn('finance')) { const w = await safe(db.rpc('acct_waiting', { p_company: S.cid })) || {}; NAVC.acct = n0(w.approve) + n0(w.requests) + n0(w.entries) + n0(w.messages);   // 0380
    if (w.approve) add(tr('طلب اطلاع مكتب محاسبة أو مراجعة بانتظار موافقتك'), '#/acctfirm', { hot: 1 });
    if (w.requests || w.entries || w.messages) add(tr('مكتب المحاسبة والمراجعة') + ': ' + [[w.requests, 'مستندات وأسئلة مطلوبة'], [w.entries, 'قيود مقترحة'], [w.messages, 'رسائل جديدة']].filter(z => z[0]).map(z => z[0] + ' ' + tr(z[1])).join('، '), '#/acctfirm', { hot: 1 }); }
  // 0306: my department's budget to submit, or submitted budgets waiting for finance
  if (modOn('finance') && (S.emp || isFin())) { const bs = (await safe(db.rpc('budget_subs_list', { p_company: S.cid })) || []).filter(b => b.open);
    bs.filter(b => b.mine && ['todo', 'returned'].includes(b.status)).forEach(b => add(tr(b.status === 'returned' ? 'أعادت المالية موازنتك للتعديل' : 'ارفع موازنة قسمك') + ': ' + b.cc_name + (b.due ? ' · ' + b.due : ''), '#/mybudget?id=' + b.id, { hot: 1 }));
    const wb = has('owner', 'admin', 'finance') ? bs.filter(b => b.status === 'submitted').length : 0; if (wb) add(wb + ' ' + tr('موازنات أقسام بانتظار اعتمادك'), '#/budgetctl?t=sub', { hot: 1 }); }
  if (can('vat') || can('reports')) (await safe(db.rpc('tax_alerts', { p_company: S.cid })) || []).forEach(a => a.kind === 'wave25' ? add(tr(a.name === 'ask' ? 'هل تشملك المجموعة 25 من الفوترة الإلكترونية؟ أجب عن سؤال واحد' : 'الربط مع فاتورة، المجموعة 25، يبدأ') + ' ' + (a.name === 'ask' ? '' : a.due), '#/tax?t=vat', { hot: a.name !== 'ask' && a.days <= 14 ? 1 : 0 }) : add(tr({ csid: 'شهادة الربط مع فاتورة تنتهي', assess: 'آخر موعد للاعتراض على ربط', whtcert: 'شهادة إقامة ضريبية لمورد تنتهي', zakatcert: 'الشهادة الزكوية تنتهي', export: 'مستندات تصدير ناقصة على الفاتورة' }[a.kind] || a.kind) + ' ' + (a.kind === 'export' ? a.name + ' ' : '') + a.due, a.kind === 'export' ? '#/sales/' + a.id : '#/tax', { hot: a.days <= 7 ? 1 : 0 }));   // 0283
  if (typeof f74Notifs === 'function') await f74Notifs(add, safe);   // 0374
  if (typeof workNotifs === 'function') await workNotifs(add, safe);   // 0385: logs and tasks of the department
  if (typeof law82Notifs === 'function') await law82Notifs(add, safe);   // 0382: the yearly training disclosure
  if (typeof dutyNotifs === 'function') await dutyNotifs(add, safe);   // 0428: what the company answers for by law
  if (typeof sdNotifs === 'function') await sdNotifs(add, safe);   // 0387: the statutory dates that concern the company
  if (has('owner')) { const xr = await safe(db.get('export_requests', { company_id: 'eq.' + S.cid, status: 'eq.pending', select: 'id' }));   // 0210
    if (xr && xr.length) add(tr('فريق وعد يطلب موافقتك على تصدير بيانات المنشأة'), '#/settings?exp=1', { hot: 1 }); }
  if (typeof notesForMe === 'function') (await safe(notesForMe()) || []).forEach(n => add(tr('أشار إليك زميل في ملاحظة'), (NOTE_LINK[n.entity] || '#/home') + n.ref_id, { at: n.created_at, tail: '— ' + String(n.body).slice(0, 60) }));
  if (typeof coExpiring === 'function') { const ce = await safe(coExpiring()); if (ce) add(ce + ' مستندات أو سيارات للمنشأة تنتهي خلال 30 يوما أو انتهت', '#/companydocs', { hot: 1 }); }
  if (S.emp) { const sg = await safe(db.get('signature_requests', { employee_id: 'eq.' + S.emp, status: 'eq.pending', select: 'id' })); NAVC.sign = (sg || []).length; if (NAVC.sign) add(NAVC.sign + ' مستندات بانتظار توقيعك', '#/sign?open=1', { hot: 1 }); }
  if (pens) { const g = pens.filter(p => p.griev_on && !p.griev_result).length, due = pens.filter(p => p.status === 'open' && p.inv_on && (new Date(td) - new Date(p.inv_on)) / 864e5 >= 25).length;
    if (g) add(g + ' تظلمات من جزاءات بانتظار البت خلال 15 يوما', '#/penalties', { hot: 1 });
    if (due) add(due + ' مخالفات انتهى تحقيقها وتقترب مهلة القرار (30 يوما)', '#/penalties', { hot: 1 }); }
  if (myPens) { myPens.filter(p => p.status === 'open' && !p.inv_on && !p.emp_defense).forEach(() => add('مخالفة منسوبة إليك، اطّلع وأرسل ردك الكتابي', '#/profile', { hot: 1 }));
    myPens.filter(p => p.status === 'applied' && p.notified_on && (new Date(td) - new Date(p.notified_on)) / 864e5 <= 30 && !p.griev_on).forEach(p => add('صدر بحقك جزاء، لك حق التظلم خلال 30 يوما', '#/profile', { at: p.notified_on + 'T12:00:00Z' })); }
  if (typeof t75Bell === 'function') await t75Bell(add);
  if (has('owner', 'admin', 'hr') && typeof GUIDE_QUIZ !== 'undefined') { const gq = await safe(db.get('guide_quiz_results', { company_id: 'eq.' + S.cid, taken_at: 'gte.' + new Date(Date.now() - 7 * 864e5).toISOString(), user_id: 'neq.' + S.session.user.id, select: 'id' }));
    if (gq && gq.length) add(gq.length + ' نتائج جديدة لاختبار دليل الاستخدام', '#/guide?t=results'); }
  if (alerts) { const due = alerts.filter(a => a.level === 'expired' || a.level === 'd30'), u = alerts.filter(paperDue).length, y5 = due.filter(a => a.kind === 'service5').length;   // 0376: documents and contracts only; the end of a probation has its own line
    if (y5) add(y5 + ' ' + tr('موظفون يتمون خمس سنوات خلال 30 يوما'), '#/docs'); if (u) add(u + ' مستندات أو عقود منتهية أو تنتهي خلال 30 يوما', '#/docs', { hot: 1 }); }
  if (prob) { const em = await employeesMap().catch(() => ({})); const soon = prob.filter(p => p.effective_end >= td && (new Date(p.effective_end) - new Date(td)) / 864e5 <= 14 && em[p.employee_id] && !em[p.employee_id].end_date);
    soon.forEach(p => add('تنتهي فترة تجربة', '#/hrreports', { hot: 1, n: em[p.employee_id].full_name, tail: 'بتاريخ ' + p.effective_end })); }
  if (myDocs) myDocs.forEach(d => add((d.expiry_date < td ? 'انتهت ' : 'تنتهي ') + (typeof docName === 'function' ? docName(d) : d.doc_type) + ' بتاريخ ' + d.expiry_date + '، تواصل مع الموارد البشرية', '#/profile', { hot: 1 }));
  if (S.emp) { const since = new Date(Date.now() - 30 * 864e5).toISOString(), [tt, vv] = await Promise.all([safe(db.get('travel_tickets', { employee_id: 'eq.' + S.emp, delivered_at: 'gte.' + since })), safe(db.get('exit_visas', { employee_id: 'eq.' + S.emp, delivered_at: 'gte.' + since }))]);
    (tt || []).forEach(t => add(t.mode === 'cash' ? 'صُرف لك بدل تذكرة السفر' : 'وصلتك تذكرة السفر، افتح طلبك', '#/requests', { at: t.delivered_at, ok: true }));
    (vv || []).forEach(v => add('وصلتك تأشيرة الخروج والعودة، افتح طلبك', '#/requests', { at: v.delivered_at, ok: true })); }
  if (typeof finNotifs === 'function') await finNotifs(add, safe);
  if (typeof projNotifs === 'function') await projNotifs(add, safe);
  if (typeof agNotifs === 'function') await agNotifs(add, safe);
  if (typeof legalNotifs === 'function') await legalNotifs(add, safe);   // 0291: legal obligations, notices, holds, documents in review
  if (typeof mktNotifs === 'function') await mktNotifs(add, safe);   // 0355: texts waiting for approval, media follow-ups due
  if (typeof chatNotifs === 'function') await chatNotifs(add, safe);   // internal chat + website visitors (0188), @mentions (0315)
  if (typeof hrnbNotifs === 'function') await hrnbNotifs(add, safe);
  if (typeof hrf1Notifs === 'function') await hrf1Notifs(add, safe);   // 0337: a manager's team members not punched in after their shift began   // 0322: government tasks and requests, housing reports, risk reviews
  if (typeof faceNotifs === 'function') await faceNotifs(add, safe);   // 0362: faces to confirm, punches to look at, punches without a photo
  if (typeof gridNotifs === 'function') await gridNotifs(add, safe);   // 0315: 9-box proposals waiting for HR / HR's decision
  if (typeof admNotifs === 'function') await admNotifs(add, safe);
  if (typeof adm30Notifs === 'function') await adm30Notifs(add, safe);   // 0330: letters passed to me, fines to answer, trips to drive, ride requests   // 0309: visitor arrived, documents to renew, meetings, service requests, vehicles
  await waitNotifs(add, safe);   // 0376: whoever is waited for, and whoever asked
  if (typeof csNotifs === 'function') await csNotifs(add, safe);
  if (typeof renewNotifs === 'function') await renewNotifs(add, safe);   // 0292: renewal reminders, grace / read-only, the year in review, ideas built   // 0290: escalated / late customer tickets, poor ratings, authority complaints
  // «زائدة» 2026-12-22: «مهامي في التهيئة» shows in the menu only with an open task assigned to me
  if (S.emp) { const ob = await safe(db.rpc('my_onboard_tasks', { p_company: S.cid })), n = Array.isArray(ob) ? ob.length : 0;
    if (n !== (NAVC.onb || 0)) { NAVC.onb = n; NAVC.redraw = 1; } if (n) add(n + ' ' + tr('مهام تهيئة مسندة إليك'), '#/mytasks', { hot: 1 });
    // a completed training not rated yet: #/mytasks is where «قيّم التدريب الذي حضرته» lives (hrx.js), so the link stays while one waits
    const me = S.myEmp && S.myEmp.id, ta = me ? await safe(db.get('training_attendees', { company_id: 'eq.' + S.cid, employee_id: 'eq.' + me, status: 'eq.completed', select: 'training_id' })) : null;
    const te = ta && ta.length ? await safe(db.get('training_evals', { company_id: 'eq.' + S.cid, employee_id: 'eq.' + me, select: 'training_id,fb_at' })) : null, tdone = new Set((te || []).filter(v => v.fb_at).map(v => v.training_id));
    const tn = (ta || []).filter(a => !tdone.has(a.training_id)).length; if (tn !== (NAVC.tev || 0)) { NAVC.tev = tn; NAVC.redraw = 1; } }
  if (S.emp) { const fj = await safe(db.get('field_jobs', { assigned_to: 'eq.' + S.emp, status: 'in.(scheduled,on_way,started)', select: 'id' })); NAVC.fj = (fj || []).length; { const fm = await safe(db.rpc('field_me', { p_company: S.cid })); if (JSON.stringify(fm || null) !== JSON.stringify(NAVC.fld || null)) { NAVC.fld = fm; NAVC.redraw = 1; } } if (NAVC.fj) add(NAVC.fj + ' ' + tr('مهام ميدانية مسندة إليك'), '#/myjobs', { hot: 1 }); }
  if (can('sales')) { const so = await safe(db.get('shop_orders', { company_id: 'eq.' + S.cid, status: 'eq.new', select: 'id' })); if (so && so.length) add(so.length + ' ' + tr('طلبات جديدة من المتجر الإلكتروني'), '#/shoporders', { hot: 1 });
    const sh = await safe(db.get('store_orders', { company_id: 'eq.' + S.cid, or: '(status.eq.held,attention.not.is.null)', select: 'id' })); if (sh && sh.length) add(sh.length + ' ' + tr('طلبات من المتجر المربوط تنتظر المراجعة'), '#/storelinks?t=orders', { hot: 1 }); }   // 0361
  if (can('je')) { const sb = await safe(db.rpc('store_books_count', { p_company: S.cid })), n = typeof sb === 'number' ? sb : null; if (n !== (NAVC.stb == null ? null : NAVC.stb)) { if ((n == null) !== (NAVC.stb == null)) NAVC.redraw = 1; NAVC.stb = n; } if (n) add(n + ' ' + tr('طلبات متاجر سُلّمت ولم يُسجل إيرادها'), '#/storebooks'); }   // 0365
  if (typeof jobsInNotifs === 'function') await jobsInNotifs(add, safe);   // 0394
  if (typeof prNotifs === 'function') await prNotifs(add, safe);   // forecasts (0167)
  if (typeof pwNotifs === 'function') await pwNotifs(add, safe);
  if (has('owner', 'admin')) { const ad = await safe(db.rpc('account_delete_list', { p_company: S.cid })), k = (ad || []).filter(r => r.status === 'open' && r.may).length; if (k) add(k + ' ' + tr('طلبات حذف حسابات بانتظارك'), '#/deleteaccount', { hot: 1 }); }   // 0363
  if (typeof purchNotifs === 'function') await purchNotifs(add, safe);
  if (typeof phishNotifs === 'function') await phishNotifs(add, safe);
  if (typeof secNotifs === 'function') await secNotifs(add, safe);
  if (typeof platNotifs === 'function') await platNotifs(add, safe);   // 0332: returned requests and questions, sign-in outside the company's IP ranges   // 0303: planned maintenance, sign-in outside the company's e-mail domains   // 0303: phishing drills reach everyone's bell
  if (typeof r1Notifs === 'function') await r1Notifs(add, safe);   // 0343: webhook deliveries given up
  if (typeof itNotifs === 'function') await itNotifs(add, safe);   // 0289: on-call pages, escalations, access reviews, major incidents
  if (typeof gov7Notifs === 'function') await gov7Notifs(add, safe);   // 0307
  if (typeof gov27Notifs === 'function') await gov27Notifs(add, safe);   // 0327: initiatives, insiders, board pay, independence, plans
  if (typeof supplyNotifs === 'function') await supplyNotifs(add, safe);   // 0308
  if (typeof mfgNotifs === 'function') await mfgNotifs(add, safe);   // 0325: shop-floor workers, engineering changes to approve
  if (typeof salesNotifs === 'function') await salesNotifs(add, safe);   // 0310
  if (typeof salesNNotifs === 'function') await salesNNotifs(add, safe);   // 0323
  if (typeof grcNotifs === 'function') await grcNotifs(add, safe);
  if (typeof cpNotifs === 'function') await cpNotifs(add, safe);   // 0360: refunds, authority notices, traders' notices and cheques due
  if (typeof ops57Notifs === 'function') await ops57Notifs(add, safe);   // 0357: websites down, possible sanctions matches
  if (typeof c23Notifs === 'function') await c23Notifs(add, safe);   // 0335: maintenance windows, automation rules, controls to confirm   // 0287: governance, risk, compliance, audit   // 0288: purchasing
  if ((has('owner', 'admin', 'itadmin') || S.itTeam) && tierOn('numow')) { const rn = await safe(db.rpc('it_replies', { p_company: S.cid })); if (rn) add(tr('ردود جديدة على طلبات الدعم التقني') + ': ' + rn, '#/it', { hot: 1 });   // 0371
    const it = await safe(db.get('it_tickets', { company_id: 'eq.' + S.cid, status: 'in.(open,in_progress,waiting)', select: 'id' })); if (it && it.length) add(it.length + ' ' + tr('طلبات دعم تقني مفتوحة'), '#/it', { hot: 1 }); }   // 0225
  if (can('sales') || can('purch') || legalR()) { const ob = await safe(db.rpc('obligations_due', { p_company: S.cid })); if (ob && ob.length) add(ob.length + ' ' + tr('التزامات عقود مستحقة خلال أسبوعين'), legalR() ? '#/legal?t=contracts' : '#/agreements', { hot: ob.some(o => o.late) }); }   // 0233
  { const iw = await safe(db.get('it_tickets', { approver_user: 'eq.' + S.session.user.id, status: 'eq.pending_approval', select: 'id' })); if (iw && iw.length) add(iw.length + ' ' + tr('طلبات خدمة تقنية بانتظار موافقتك'), '#/myit', { hot: 1 }); }   // 0232
  if (legalR()) { const lr = await safe(db.get('legal_requests', { company_id: 'eq.' + S.cid, status: 'in.(open,in_progress)', select: 'id' })); if (lr && lr.length) add(lr.length + ' ' + tr('طلبات قانونية مفتوحة'), '#/legal?t=requests', { hot: 1 });
}   // 0226
  if (govR()) { const gr = await safe(db.get('gov_resolutions', { company_id: 'eq.' + S.cid, status: 'in.(open,in_progress)', due: 'lt.' + today(), or: '(outcome.is.null,outcome.eq.approved)', select: 'id' })); if (gr && gr.length) add(gr.length + ' ' + tr('قرارات مجلس متأخرة عن موعدها'), '#/gov', { hot: 1 }); }
  if (S.boardMember) { const [ov, mv] = await Promise.all([safe(db.get('gov_resolutions', { vote_status: 'eq.open', vote_ends: 'gt.' + new Date().toISOString(), select: 'id' })), safe(db.get('gov_votes', { select: 'resolution_id' }))]);
    const n = (ov || []).filter(r => !(mv || []).some(v => v.resolution_id === r.id)).length; if (n) add(n + ' ' + tr('قرارات بانتظار تصويتك'), '#/board', { hot: 1 }); }   // 0234
  if (has('admin', 'hr', 'finance') && !has('owner')) { const op = await safe(db.get('owner_password_requests', { company_id: 'eq.' + S.cid, status: 'eq.open', select: 'id' })); if (op && op.length) add(tr('المالك يطلب إعادة كلمة المرور'), '#/home', { hot: 1 }); }   // 0217
  // the employee's payslip of an approved payroll (also sent to the phone by push_due, key pay:<run>)
  if (S.emp) { const ls = await safe(db.get('payroll_lines', { employee_id: 'eq.' + S.emp, select: 'run_id', limit: 24 }));
    if (ls && ls.length) (await safe(db.get('payroll_runs', { id: 'in.(' + [...new Set(ls.map(l => l.run_id))].join(',') + ')', status: 'neq.draft', approved_at: 'gte.' + new Date(Date.now() - 30 * 864e5).toISOString(), select: 'id,year,month,approved_at' })) || [])
      .forEach(r => add(tr('صدرت قسيمة راتبك') + ' ' + r.month + '/' + r.year, '#/payslips', { at: r.approved_at, ok: true })); }
  if (myReqs) { const since = Date.now() - 30 * 864e5; myReqs.filter(r => r.decided_at && new Date(r.decided_at) > since).forEach(r => add((r.status === 'approved' ? 'اعتُمد ' : 'رُفض ') + 'طلبك: ' + (KIND[r.kind] || r.kind), '#/requests', { at: r.decided_at, ok: r.status === 'approved' })); }
  if (typeof notifFilter === 'function') return notifFilter(out);   // 0332: categories muted in «إعدادات التنبيهات»
  return out;
}
// 0376: one call answers for all of it (waited_bell); each line goes when the matter is done
async function waitNotifs(add, safe) {
  const b = await safe(db.rpc('waited_bell', { p_company: S.cid })); if (!b || typeof b !== 'object') { if (S.myRes) add(S.myRes + ' ' + tr('قرارات مطلوب منك تنفيذها'), '#/myres'); return; }
  const num = (x, t, h) => { if (x && x.n) add(tr(t) + ': ' + x.n + (x.late ? ' · ' + tr('متأخرة') + ': ' + x.late : ''), h, x.late ? { hot: 1 } : undefined); }, each = (l, f) => (l || []).forEach(f);
  each(b.it_wait, t => add(tr('طلبك للدعم التقني ينتظر ردك') + ': ' + t.no, '#/myit?id=' + t.id, { hot: 1 }));
  each(b.legal_ans, q => add(tr('وصل الرد على طلبك القانوني') + ': ' + q.no, '#/mylegal', { at: q.at }));
  each(b.support, q => add(tr('ردّ فريق وعد على رسالتك'), '#/support', { at: q.at, tail: '· ' + q.t }));
  num(b.corr, 'معاملات واردة محالة إليك', '#/corr'); num(b.reg, 'شكاوى عبر جهات رسمية مسندة إليك', '#/complaints'); num(b.tasks, 'مهام مشاريع مسندة إليك', '#/mypmo'); num(b.mr, 'طلبات مواد من المواقع تنتظر الصرف', '#/sitereqs');
  if (b.risks) add(tr('مخاطر أنت مالكها فات موعد معالجتها') + ': ' + b.risks, '#/mygrc', { hot: 1 });
  for (const [k, x] of [['wmnt', b.maint], ['wreg', b.reg], ['wmr', b.mr], ['wtask', b.tasks]]) { const v = (x && x.n) || 0; if (v !== (NAVC[k] || 0)) { NAVC[k] = v; NAVC.redraw = 1; } }
  if (b.decisions && b.decisions.n !== S.myRes) { S.myRes = b.decisions.n; NAVC.redraw = 1; }
  num(b.decisions, 'قرارات مطلوب منك تنفيذها', '#/myres');
  each(b.mr_done, m => add(tr(m.st === 'issued' ? 'صُرفت مواد طلبك' : m.st === 'short' ? 'صُرف جزء من مواد طلبك وأُغلق الباقي، افتحه لترى السبب' : m.st === 'partial' ? 'صُرف جزء من مواد طلبك' : 'رُفض طلب المواد') + ': ' + m.no, S.myPM || prjSees() ? '#/projects/' + m.project + '?t=site' : '#/home', m.st === 'issued' ? { at: m.at, ok: true } : m.st === 'rejected' ? { at: m.at, ok: false } : { at: m.at }));
  each(b.co, o => add(tr(o.ok ? 'وافق العميل على أمر التغيير' : 'رفض العميل أمر التغيير') + ': ' + o.no, '#/projects/' + o.project + '?t=changes', { at: o.at, ok: o.ok }));
  each(b.quotes, q => add(tr(q.ok ? 'وافق العميل على عرض السعر' : 'اعتذر العميل عن عرض السعر') + ': ' + q.no, q.order ? '#/orders/' + q.order : '#/quotes', { at: q.at, ok: q.ok, tail: q.order_no ? '· ' + q.order_no : '' }));
  each(b.signed, a => add(tr(a.ours ? 'وقّع الطرف الآخر العقد وينتظر توقيعكم' : 'اكتمل توقيع العقد') + ': ' + a.no, '#/agreements?q=' + encodeURIComponent(a.no), a.ours ? { hot: 1 } : { at: a.at, ok: true }));
  each(b.renew, a => add(tr('عقد يتجدد تلقائيا، آخر موعد للإشعار بعدم التجديد') + ' ' + a.last + ': ' + a.no, '#/agreements?s=renew', { hot: 1 }));
  each(b.renewed, a => add(tr('تجدد العقد تلقائيا حتى') + ' ' + a.to + ': ' + a.no, '#/agreements?q=' + encodeURIComponent(a.no), { at: a.at }));
  if (b.firm) add(tr('ردود مكاتب محاماة لم تُقرأ') + ': ' + b.firm, '#/legal?t=firms', { hot: 1 });
  if (b.safety) { if (b.safety.gosi) add(tr('إصابات لم يُسجّل تاريخ إبلاغ التأمينات الاجتماعية عنها') + ': ' + b.safety.gosi, '#/safety', { hot: 1 }); if (b.safety.late) add(tr('إجراءات تصحيحية فات موعدها') + ': ' + b.safety.late, '#/safety', { hot: 1 }); }
  num(b.maint, 'صيانة حان موعدها', '#/maintenance');
  if (b.rounds) { num(b.rounds, 'مخالفات مفتوحة في جولات السلامة', '#/safetyinsp'); if (b.rounds.due) add(tr('جولات سلامة فات موعدها') + ': ' + b.rounds.due, '#/safetyinsp'); }
  num(b.sr, 'طلبات قرطاسية وضيافة تنتظر الصرف', '#/supplyreq'); each(b.sr_done, q => add(tr(q.ok ? 'صُرف طلبك من القرطاسية والضيافة' : 'رُفض طلبك من القرطاسية والضيافة') + ': ' + q.no, '#/supplyreq', { at: q.at, ok: q.ok }));
  if (b.keys) add(tr('مفتاح أو بطاقة لديك فات موعد إرجاعها') + ': ' + b.keys, '#/home', { hot: 1 }); num(b.housing, 'عقود سكن عمال تنتهي خلال 30 يوما أو انتهت', '#/housing');
}
const prjSees = () => has('owner', 'admin') || can('proj');
let bellP = null;
async function drawBell(open) {
  if (!$('#bell')) return;
  if (S.view) { NOTIFS = []; for (const c of [$('#bcnt'), $('#bcnt2')]) if (c) c.hidden = true; if ($('#bpanel')) $('#bpanel').innerHTML = `<div class="bh" data-ready><b>${esc(tr('التنبيهات'))}</b></div><div class="muted small" style="padding:12px">${esc(tr('تنبيهات هذه المنشأة لأهلها، وتنبيهاتك في منشأتك.'))}</div>`; return; }   // 0384
  // 0410: what was loaded last is shown while the new list is on its way, and a list that does not come says so
  if (open && $('#bpanel')) { if (BELL_AT && BELL_CO === S.cid) bellShow(true); else $('#bpanel').innerHTML = '<div class="muted small" style="padding:12px">جار التحميل…</div>'; }
  // one load at a time: a screen change while the bell is still loading shares it (speed review: two full loads ran side by side)
  let late; const mine = bellP || (bellP = loadNotifs());
  try { NOTIFS = await Promise.race([mine, new Promise((_, no) => { late = setTimeout(() => no(new Error('late')), 25000); })]); BELL_AT = Date.now(); BELL_CO = S.cid; }
  catch (e) { if (!(BELL_AT && BELL_CO === S.cid) && $('#bpanel')) { $('#bpanel').innerHTML = `<div class="bh"><b>${esc(tr('التنبيهات'))}</b></div><div class="small" style="padding:12px">${esc(tr('تعذّر تحميل التنبيهات.'))} <button type="button" class="btn sm" id="brty">${esc(tr('إعادة المحاولة'))}</button></div>`; $('#brty').onclick = ev => { ev.stopPropagation(); drawBell(true); }; } return; }
  finally { clearTimeout(late); if (bellP === mine) bellP = null; }
  if (NAVC.redraw) { NAVC.redraw = 0; if ($('#nav')) drawNav(); }   // a count that adds or removes a menu link (NAVC.onb)
  bellShow();
}
function bellShow(old) {   // old: the last list, until the new one comes
  const seen = new Date(LS.get(seenKey()) || 0), isNew = x => !!x.at && new Date(x.at) > seen, n = NOTIFS.filter(x => x.hot || isNew(x)).length;
  for (const c of [$('#bcnt'), $('#bcnt2')]) if (c) { c.hidden = !n; c.textContent = n > 9 ? '9+' : n; }
  const p = $('#bpanel'); if (!p) return;
  p.innerHTML = `<div class="bh"${old ? ' aria-busy="true"' : ' data-ready'}><b>التنبيهات</b>${old ? ` <span class="muted small">${esc(tr('جار التحميل…'))}</span>` : ''}</div>${NOTIFS.length ? NOTIFS.map(x => `<a href="${x.h}" class="bi${x.hot ? ' hot' : ''}${isNew(x) ? ' new' : ''}">${x.ok === true ? '<span class="ok">✓</span> ' : x.ok === false ? '<span class="bad">✕</span> ' : ''}${esc(x.t)}${x.n ? ` <b>${esc(x.n)}</b>` : ''}${x.tail ? ' ' + esc(x.tail) : ''}${x.at ? ` <span class="muted small num">${esc(saT(x.at).slice(0, 10))}</span>` : ''}</a>`).join('') : '<div class="muted small" style="padding:12px">لا توجد تنبيهات</div>'}`;
  $$('a', p).forEach(a => a.onclick = () => { p.hidden = true; });
}
// tables wider than the screen: a shadow on the hidden side and a one-line hint (mostly phones)
function markWide(root = document) {
  const ts = $$('.tw', root), ws = ts.map(t => t.scrollWidth > t.clientWidth + 4);   // every width read first: one layout, not one per table (a long page has dozens)
  ts.forEach((t, i) => {
    const wide = ws[i]; t.classList.toggle('xs', wide);
    const h = t.previousElementSibling && t.previousElementSibling.classList.contains('xsh') ? t.previousElementSibling : null;
    if (wide && !h) t.insertAdjacentHTML('beforebegin', `<div class="xsh">${esc(tr('↔ اسحب الجدول جانبا لعرض باقي الأعمدة'))}</div>`);
    if (!wide && h) h.remove();
  });
}
window.addEventListener('resize', () => { clearTimeout(markWide.t); markWide.t = setTimeout(() => markWide(), 250); });
// 0371: on a phone the figures and the rows of tabs stand above the content, so a tapped tab looked dead: the page moves down to the tabs, with
// the content of the chosen one under them (only when the same page opens again with another tab, never on its first opening)
function tabShow(page, key) {
  const on = $$('nav.tabs a.on,.seg a.on', page).filter(a => (a.getAttribute('href') || '').split('?')[0] === key && !a.closest('dialog')).pop(); if (!on || !/\?/.test(location.hash)) return;
  const nav = on.closest('nav,.seg'), top = $('header.top'), y = nav.getBoundingClientRect().bottom + scrollY - on.getBoundingClientRect().height - ((top && getComputedStyle(top).position === 'sticky') ? top.offsetHeight : 0) - 12;
  if (nav.getBoundingClientRect().bottom + 80 > innerHeight || on.getBoundingClientRect().bottom > innerHeight * .55) scrollTo(0, Math.max(0, y));
}
// «ريادة»-only screens (0172) and the note shown instead of them
// figures of the whole company (need_all_branches in the database): not for someone limited to branches
const WHOLE_ROUTES = ['#/bankmatch', '#/segments', '#/eps', '#/subledger', '#/books', '#/budgetctl', '#/treasury', '#/custgroups', '#/fcacc', '#/safetystock', '#/acctfirm'];
const PREMIUM_ROUTES = ['#/report', '#/reportto', '#/swot', '#/limits', '#/predict', '#/branches'];
// 0242: departments by plan (the trial and first-edition plans open them all); the database enforces the same rule
const tierOn = k => !S.open || S.open[k] !== false;
const TIER_ROUTES = { '#/it': 'numow', '#/webmon': 'numow', '#/myit': 'numow', '#/mylegal': 'riyada', '#/gov': 'riyada', '#/iaudit': 'riyada', '#/boardpack': 'riyada', '#/sanctions': 'riyada', '#/doa': 'enterprise', '#/board': 'riyada', '#/strategy': 'enterprise', '#/boardpay': 'enterprise' };
const TIER_NAME = { numow: 'نمو', riyada: 'ريادة', enterprise: 'مؤسسات' };
const tierNote = k => `<div class="card" style="border:1px solid #C9B27B"><h2>${esc(tr('هذه الإدارة في باقة') + ' «' + tr(TIER_NAME[k]) + '» ' + tr('وما فوقها'))}</h2>
  <p class="muted">${esc(tr('تقنية المعلومات من باقة «نمو»، والشؤون القانونية ومسارات الاعتماد المتقدمة ومجلس الإدارة والحوكمة والمخاطر والتدقيق من «ريادة»، وجدول الصلاحيات والخطة الاستراتيجية ومكافآت المجلس ومجموعات الشركات في «مؤسسات». مكاتب المحاماة الشريكة متاحة في كل الباقات.'))}</p>
  ${salesAskBtn(tr('طلب تفعيل') + ': ' + tr('باقة') + ' «' + tr(TIER_NAME[k]) + '»')}</div>`;
const premiumNote = (what = '') => `<div class="card" style="border:1px solid #C9B27B"><h2>${esc(tr('هذه الميزة في باقة «ريادة»'))}</h2>
  <p class="muted">${esc(tr(what || 'تقارير الإدارة بالإيميل والتقرير التفاعلي والتحليلات التنبؤية والفروع والربط البرمجي متاحة في باقة «ريادة» و«مؤسسات».'))}</p>
  ${salesAskBtn(tr('طلب تفعيل') + ': ' + tr('باقة') + ' «' + tr('ريادة') + '»')}</div>`;
// 0302: «اطلب تفعيله» — owner/admin only, not inside the store app (IN_APP: no purchase paths there); opens a sales request in «دعم وعد» (the owner signs paper contracts)
const salesAskBtn = (subject, extra = '') => has('owner', 'admin') && !IN_APP ? `<p class="row" style="gap:6px;flex-wrap:wrap"><button type="button" class="btn sm pri" data-sask="${esc(subject)}">${esc(tr('اطلب تفعيله'))}</button>${extra}</p>` : '';
const salesAsk = (subject, body) => { S.supAsk = { kind: 'sales', body: body || '', subject: String(subject || tr('طلب تغيير الباقة أو فتح قسم')).slice(0, 120) }; if (location.hash.split('?')[0] === '#/support') route(); else location.hash = '#/support'; };
document.addEventListener('click', e => { const b = e.target.closest && e.target.closest('[data-sask]'); if (b) { e.preventDefault(); salesAsk(b.dataset.sask); } });
// screens whose texts come whole from the worker's-language part akx_ (help, guide, forms, calculators, legal texts, the welcome)
const legalOpen = async k => { if (XL) await needChunk('akx_' + XL).catch(() => {}); legalView(k); };   // signed out: the legal texts in the worker's language
const AKX_ROUTES = new Set(['#/help', '#/welcome', '#/guide', '#/forms', '#/tools', '#/privacy', '#/terms', '#/legal', '#/mylegal']);
const homeHash = () => /^(#\/?|#\/home)?$/.test((location.hash || '').split('?')[0]);
// 0304: who opened which financial or management report: every opening is written to the access log (the owner and auditors read it
// in «سجل الاطلاع»); a second opening within ten minutes is the same visit (access_add)
const RPT_LOG = { '#/report': 'التقرير التفاعلي', '#/empcost': 'تكلفة الموظف الشاملة', '#/rptsent': 'التقارير المرسلة', '#/analytics': 'التحليلات', '#/dash': 'لوحة التحكم', '#/reports': 'التقارير المالية', '#/ratios': 'النسب المالية',
  '#/predict': 'التوقعات', '#/fs': 'القوائم المالية', '#/books': 'الدفاتر', '#/budgets': 'الموازنات', '#/zakat': 'الزكاة', '#/myreports': 'تقاريري المخصصة', '#/hrdash': 'لوحة الموارد البشرية' };
// «زائدة» clean-up (2026-12-22): a screen merged into another keeps its old address (bookmarks, notifications, guides) and lands on
// the new page and tab. Each group adds its own lines here: old path → new hash (query of the old address is kept after the new one's)
// a value may be a function of the person (null = no move): #/offline lands in the attendance or the POS settings (offline.js offMoved)
const ROUTE_MOVED = { '#/nitaqatplus': '#/nitaqat?t=plan', '#/offline': () => typeof offMoved === 'function' ? offMoved() : null };
// a staff member without a department role or a personal permission: a department screen typed by address shows who it is for, not an empty
// page with its buttons. Answers the department whose screen it is, or '' when the person may open it (0368: also asked by the tabs of a
// cycle, so no tab leads to a refusal; a receipt or a delivery note is the storekeeper's own paper as well)
// 0371: a screen of his own menu is always his, also when it is folded into a cycle; and the screens that let another permission in, below.
const ROUTE_ALSO = { '#/crmlost': ['mkt'], '#/leadforms': ['mkt'], '#/agreements': ['purch'] };
// 0371: pages that ask for more than their department's permission. Used for the links inside other pages: a link to a page the person cannot
// open is no link for him (dashboards and reports sent marketing to the bank matching, sales to the profit and loss)
const ROUTE_ONLY = { '#/reportto': () => has('owner', 'admin'), '#/swot': () => has('owner', 'admin'), '#/limits': () => has('owner', 'admin'), '#/branches': () => has('owner', 'admin', 'hr', 'finance'), '#/restsetup': () => has('owner', 'admin', 'finance'),
  '#/bankmatch': () => can('je'), '#/dims': () => can('je'), '#/subledger': () => can('reports') && can('sales') && can('purch'), '#/bankrec': () => can('je'), '#/journal': () => can('je') || can('ledger') || can('reports'), '#/monthclose': () => can('reports'), '#/spend': () => can('reports'), '#/periods': () => has('owner', 'admin', 'finance'), '#/acctfirm': () => has('owner', 'admin', 'finance'),
  '#/nitaqat': () => isHR(), '#/leavecal': () => isHR() || isMgr() || hrCan('hr_att'), '#/docs': () => isHR() || hrCan('hr_emp'), '#/accesslog': () => has('owner', 'admin'), '#/customfields': () => has('owner', 'admin'),
  '#/pagreements': () => can('purch'), '#/webchat': () => can('sales'), '#/shoporders': () => can('sales'), '#/rentals': () => can('sales'), '#/fieldjobs': () => can('sales'), '#/workcenters': () => can('stock'), '#/stockset': () => has('owner', 'admin', 'finance') || can('stock') || can('purch'),
  '#/employees': () => isHR() || hrCan('hr_emp'), '#/penalties': () => isHR() || has('finance') || hrCan('hr_disc'), '#/dues': () => has('owner', 'admin', 'hr', 'finance'), '#/permits': () => isHR() || hrCan('hr_emp') || can('proj'), '#/companydocs': () => typeof coCan === 'function' && coCan(), '#/payroll': () => isHR() || has('finance') || hrCan('hr_pay'), '#/predict/finance': () => can('reports'), '#/audit': () => typeof grcAny === 'function' && grcAny(), '#/dash/branches': () => can('reports'), '#/report': q => /(^|&)v=an(&|$)/.test(q) || (typeof dashKeys === 'function' && dashKeys().length > 0),
  '#/reports': q => /(^|&)r=(is|bs|cf|tb)(&|$)/.test(q) ? can('reports') : can('reports') || can('vat') || can('ledger') || can('sales') || can('purch') };
function mayOpen(href) {
  const [path, q = ''] = String(href).split('?'), key = path.split('/').slice(0, 2).join('/'), only = ROUTE_ONLY[path] || ROUTE_ONLY[key], tk = TIER_ROUTES[key];
  return !!VIEWS[key] && !routeDenied(path) && modOn(routeModule(path)) && !(tk && !tierOn(tk)) && !(only && !only(q));
}
function deadLinks(root) {
  root.querySelectorAll('a[href^="#/"]').forEach(a => { if (mayOpen(a.getAttribute('href'))) return;
    if (a.classList.contains('btn')) a.remove(); else { a.removeAttribute('href'); a.classList.add('nolink'); } });
}
function routeDenied(path) {
  if (PLAN_ONLY.has(path.split('?')[0].split('/')[1])) return '';
  const key = path.split('/').slice(0, 2).join('/'), md = /^#\/(receipts|deliveries)(\/|$)/.test(path) && can('stock') ? 'stock' : routeModule(path);
  const lim = (plainEmp() || (has('manager') && !has('owner', 'admin', 'hr', 'finance', 'accountant', 'storekeeper'))) && !(S.perms && S.perms.size);
  // HR (or anyone) without that department's permission too: the 2026-12-14 trial got «الفاتورة غير موجودة» and «أضف عميلا أولا» instead
  // and anyone below the owner and admin without that department (the sweep: a sales user got «الأمر غير موجود» on a purchase order)
  return (lim || (has('hr') && !has('owner', 'admin', 'finance', 'accountant', 'storekeeper') && !can(md)) || (!has('owner', 'admin') && ['sales', 'purch', 'stock', 'proj'].includes(md) && !can(md))) && ['finance', 'sales', 'purch', 'stock', 'proj'].includes(md) && !/^#\/my/.test(key) && !(S.emp && ['#/complaints', '#/maintenance'].includes(key)) && !NAV_MINE.has(key) && !NAV_MINE.has(path) && !(ROUTE_ALSO[key] || []).some(can) ? md : '';
}
async function route() {
  if (!waadReadyOk && !homeHash()) await waadReady();   // every screen but the home page (home.js, first part) waits for the rest of the page
  if (!S.session || !S.cid || !$('#page')) return;
  for (const t of [...SEEN.keys()]) if (!(t === 'employees' && cache.emps)) SEEN.delete(t);   // a new screen reads again: what an earlier one had read is no measure of a change
  afterRest(() => { if (typeof asFab === 'function' && $('#page')) asFab(); });   // «اسأل رشيد» corner button (assistant.js, the rest of the page)
  { const [p0, q0] = (location.hash || '#/home').split('?'), mv0 = ROUTE_MOVED[p0], mv = typeof mv0 === 'function' ? mv0() : mv0;
    if (mv) { location.replace(mv + (q0 ? (mv.includes('?') ? '&' : '?') + q0 : '')); return; } }
  const [path, q] = (location.hash || '#/home').split('?');
  if (path !== '#/support') S.prevRoute = path;   // a support request says which screen it came from
  const parts = path.split('/'); // ['#', 'sales', 'id']
  let key = parts.slice(0, 2).join('/'), arg = parts.slice(2).join('/');
  // 0410: a public link (the kiosk, a customer's project) typed in a tab where somebody is signed in opens as it does in a new one
  if ((typeof kioskToken === 'function' && kioskToken()) || (typeof ppToken === 'function' && ppToken())) { location.reload(); return; }
  if (!VIEWS[key]) {   // 0366: say it, and leave the right address behind
    if (/^#\/[^/]/.test(path)) { toast(tr('هذه الصفحة غير موجودة، فتحنا لك الرئيسية')); history.replaceState(null, '', location.pathname + location.search + '#/home'); }
    key = '#/home'; arg = ''; }
  S.ro7 = !!S.view; S.caps = []; if (S.older && S.older.h !== location.hash) S.older = null;
  $('#side') && $('#side').classList.remove('open');
  drawNav();
  // each navigation renders into its own container, so a slow earlier page can never overwrite a newer one
  const page = document.createElement('div'); page.innerHTML = '<div class="muted">جار التحميل…</div>';
  $('#page').replaceChildren(page);
  if (S.view) { page.classList.add('ro7', 'vw'); if (viewShut(path)) { page.innerHTML = `<div class="note" data-vwshut>${esc(tr('هذه الصفحة ليست ضمن تفويض الاطلاع.'))}</div>`; appReady(); return; } }
  if (!S.premium && PREMIUM_ROUTES.some(r => path === r || path.startsWith(r + '/'))) { page.innerHTML = premiumNote(); return; }
  if (S.lim && WHOLE_ROUTES.includes(path)) { page.innerHTML = `<div class="note">${esc(tr('هذه العملية على مستوى المنشأة كلها وتحتاج مستخدما يرى كل الفروع'))}</div>`; return; }
  { const tk = TIER_ROUTES['#/' + (path.split('/')[1] || '')]; if (tk && !tierOn(tk)) { page.innerHTML = tierNote(tk); return; } }
  { const md = routeDenied(path); if (md) {
      page.innerHTML = `<div class="note">${esc(tr({ finance: 'هذه الصفحة للمالية والمحاسبة.', sales: 'هذه الصفحة لفريق المبيعات.', purch: 'هذه الصفحة لفريق المشتريات.', stock: 'هذه الصفحة لأمين المخزن.', proj: 'هذه الصفحة لإدارة المشاريع.' }[md]))}</div>`; return; } }
  if (S.renew && S.renew.phase === 'locked' && routeModule(path) && typeof stoppedText === 'function') { page.innerHTML = `<div class="note bad" data-stopped>${stoppedText()}</div>`; return; }   // 0376: stopped, not «outside your plan»
  if (!modOn(routeModule(path))) { page.innerHTML = `<div class="note">${esc(tr('هذا القسم غير مشمول في باقة منشأتك.'))} ${IN_APP ? '' : has('owner', 'admin') ? esc(tr('لتفعيله أرسل طلبا لإدارة وعد.')) : esc(tr('راجع مالك المنشأة.'))}${salesAskBtn(tr('طلب تفعيل') + ': ' + tr(MODULES[routeModule(path)] || ''))}</div>`; return; }
  if (S.fp && typeof fpRouteNote === 'function') { const fn = fpRouteNote(key); if (fn) { page.innerHTML = fn; appReady(); return; } }   // 0358: a screen that would show wrong figures with a kind hidden
  appReady();
  if (XL && AKX_ROUTES.has(key)) await needChunk('akx_' + XL).catch(() => {});
  try { NAMES_WANT.clear(); await VIEWS[key](page, arg, new URLSearchParams(q || ''));
    if (NAMES_WANT.size && page.isConnected && await namesOf([...NAMES_WANT]) && page.isConnected && !$('#dlg').open) return route();   // 0371: a record names somebody who has left
    if (S.fp && typeof fpPartNote === 'function') fpPartNote(key, page); if (typeof longSelects === 'function') longSelects(page); $$('input,select,textarea', page).forEach(nameControl); if (RPT_LOG[key] && page.isConnected && !ADMIN && !DEMO && !(page.children.length === 1 && page.firstElementChild.matches('.note, .err'))) accessNote('report', { ref: (key + (arg ? '/' + arg : '')).slice(0, 120), label: RPT_LOG[key] }); msgTr(page); if (S.lastKey === key && !arg && innerWidth <= 600 && page.isConnected) tabShow(page, key); S.lastKey = key; if (!arg) afterRest(() => page.isConnected && typeof tourChip === 'function' && tourChip(key, page)); if (!arg && page.isConnected) cycleTabs(page, key); if (viewOnlyPage(path) && page.isConnected) { page.classList.add('viewonly'); const h = $('.head', page); h && h.insertAdjacentHTML('afterend', `<div class="note small">${esc(tr('صلاحيتك في هذه الصفحة: عرض فقط.'))}</div>`); } setTimeout(() => page.isConnected && markWide(page), 60); if (key === '#/home') afterRest(() => { if (!page.isConnected) return; if (typeof guideWelcome === 'function') guideWelcome(page); if (typeof welcomeCard === 'function') (XL ? needChunk('akx_' + XL).catch(() => {}) : Promise.resolve()).then(() => page.isConnected && welcomeCard(page)); }); }
  catch (e) { if (e.status === 401 && !S.session) { if (!$('#af')) authView('in', 'انتهت الجلسة، سجّل الدخول مجددا'); return; } /* a late answer from a page left behind never replaces a sign-in screen already shown */ if (page.isConnected) page.innerHTML = `<div class="err">${esc(errWords(e.message))}</div><p style="margin-top:10px"><button type="button" class="btn" data-ia="back">${esc(tr('رجوع'))}</button> <a class="btn" href="#/home">${esc(tr('الرئيسية'))}</a></p>`; }
}
const onHash = () => /(^#|&)(access_token|error_code)=/.test(location.hash) ? boot() : !S.session && legalHash() ? legalOpen(legalHash()) : !S.session && $('#lback') ? authView() : ADMIN ? (S.platform && $('#ppage') ? platformView() : null) : S.platform && /^#\/platform/.test(location.hash) ? (location.href = ADMIN_URL) : S.platform && !$('#page') ? boot() : route();
window.addEventListener('hashchange', () => waadReadyOk ? onHash() : waadReady().then(onHash));   // before the rest of the page has arrived: once it has
window.addEventListener('hashchange', () => { if (!ADMIN && Date.now() - BELL_AT > 60000) drawBell(); });
// moving to another screen closes a dialog left open on the one before (it belonged to that screen)
window.addEventListener('hashchange', () => { const d = document.getElementById('dlg'); if (d && d.open && !d.dataset.keep) d.close(); });

/* ===== shared look-ups ===== */
const cache = {};
// a manager reads his team through my_team (0260): who they are, never pay or ID numbers; the full rows are for HR, finance and the owner
const teamOnly = () => !!S.emp && !has('owner', 'admin', 'hr', 'finance') && !(S.perms && S.perms.has('hr_emp'));
async function teamRows() { return teamOnly() ? await db.rpc('my_team', { p_company: S.cid }).catch(() => []) : []; }
async function withTeam(rows, ids) { if (!teamOnly()) return rows; const have = new Set(rows.map(r => r.id)), t = await teamRows();
  return rows.concat(t.filter(r => !have.has(r.id) && (!ids || ids.includes(r.id)))); }
async function employeesMap(force) { if (force || !cache.emps) { cache.emps = await withTeam(await db.get('employees', { company_id: 'eq.' + S.cid, order: 'emp_no' })); } const m = {}; cache.emps.forEach(e => m[e.id] = e); return m; }
// 0371: who is who by name (number, name, whether he works now, the user behind him) for the teams that work with every colleague and read nobody's file:
// IT, legal, the board, risk, projects, sales and service (staff_names). HR, finance and the owner have the whole rows already.
const namesFor = () => !plainEmp() || has('itadmin') || !!(S.perms && S.perms.size) || S.itTeam || S.legalTeam || S.govTeam || S.csTeam || S.myPM || !!(S.grc && S.grc.size);   // the server decides (names_ok); this only saves asking
async function staffNames() { if (!namesFor()) return []; if (!cache.names) { const r = await db.rpc('staff_names', { p_company: S.cid }).catch(() => null); if (!r) return []; cache.names = r; } return cache.names; }   // a failed answer is not kept
// The list holds who works now. Whoever has left is asked for by the id written on a record (namesOf), once
async function namesOf(ids) {
  if (!namesFor()) return false; const all = await staffNames(); if (!cache.names) return false; const seen = cache.asked || (cache.asked = new Set());
  const miss = [...new Set(ids)].filter(x => UUID_RE.test(x || '') && !seen.has(x) && !all.some(n => n.id === x || n.user_id === x)).slice(0, 500); if (!miss.length) return false;
  const r = await db.rpc('staff_names', { p_company: S.cid, p_ids: miss }).catch(() => null); if (!r) return false;
  miss.forEach(x => seen.add(x)); if (r.length) cache.names = cache.names.concat(r); return r.length > 0;
}
const LEFT_JOB = '1900-01-01';   // «has left», for the lists that filter by a last day; the day itself is never sent
const NAMES_WANT = new Set();    // ids a page asked its map for and did not find: route() asks for them and draws the page once more
// 0379: who asked for a material pass or for supplies: the name only, for the guard and the storekeeper, who read no employee file
async function askerNames() { const m = Object.assign({}, await employeesMap().catch(() => ({}))); (await db.rpc('asker_names', { p_company: S.cid }).catch(() => [])).forEach(x => { if (!m[x.id]) m[x.id] = x; }); return m; }
// papers and contracts expired or ending within 30 days: one rule for the home page, the bell, the menu and #/docs (probation ends and five years of service are dates, not papers)
const paperDue = a => (a.level === 'expired' || a.level === 'd30') && (a.kind === 'doc' || a.kind === 'contract');
async function namesMap() { const m = Object.assign({}, await employeesMap()); if (has('owner', 'admin', 'hr', 'finance') || (S.perms && S.perms.has('hr_emp'))) return m;
  (await staffNames()).forEach(x => { if (x.id && !m[x.id]) m[x.id] = { id: x.id, emp_no: x.emp_no, full_name: x.full_name, full_name_en: x.full_name_en, end_date: x.working ? null : LEFT_JOB, name_only: true }; });
  return new Proxy(m, { get(t, k) { if (typeof k === 'string' && !(k in t) && UUID_RE.test(k)) NAMES_WANT.add(k); return t[k]; } }); }
// the users with their names: [{ user_id, employee_id, role, extra_roles, name, it, gone }]; a role only for who may read the members
async function membersNamed(ids = []) {   // ids: users written on old records, who may have left
  const ms = await db.get('members', { company_id: 'eq.' + S.cid, select: 'user_id,employee_id,role,extra_roles' }).catch(() => []);
  await namesOf(ids.concat(ms.map(m => m.user_id)));   // who has left comes only when asked for by his id: without it he looked as if he still worked here
  const [us, em] = await Promise.all([userNames().catch(() => []), employeesMap().catch(() => ({}))]);
  const u = new Map(us.map(x => [x.user_id, x])), out = ms.map(m => { const x = u.get(m.user_id) || {}, e = em[m.employee_id]; u.delete(m.user_id);
    return Object.assign({}, m, { name: x.name || (e ? e.full_name : m.user_id === ((S.session || {}).user || {}).id ? tr('أنا') : ROLES[m.role] ? tr(ROLES[m.role]) : tr('مستخدم')), it: x.it == null ? ['owner', 'admin', 'itadmin'].includes(m.role) : x.it, gone: !!x.gone }); });
  return out.concat([...u.values()]);
}
// the users of the company by name: [{ user_id, name, it }], an outside board member too (he showed as a code)
async function userNames() { return (await staffNames()).filter(x => x.user_id).map(x => ({ user_id: x.user_id, name: LANG === 'en' && x.full_name_en || uT(x.full_name) || '', it: x.it, employee_id: x.id, gone: !x.working })).filter(x => x.name).sort((a, b) => a.name.localeCompare(b.name, 'ar')); }
// the requests waiting for me: the home page, the menu counts and the bell ask at the same moment on a start; one question serves them all
let pendingP = null;
function pendingForMe() { if (pendingP) return pendingP; pendingP = pendingForMe0(); pendingP.finally(() => { pendingP = null; }).catch(() => {}); return pendingP; }
async function pendingForMe0() {
  // two round trips instead of five (the server is far away: each wait is ~0.6 s)
  const [reqs, del, srv] = await Promise.all([db.get('requests', { company_id: 'eq.' + S.cid, status: 'eq.pending', order: 'created_at' }),
    db.rpc('delegated_pending', { p_company: S.cid }).catch(() => []),   // requests that reach me through a delegation (0135)
    db.rpc('my_actionable_requests', { p_company: S.cid }).catch(() => [])]);   // 0303: the server's answer (manager's manager, a named person, escalation)
  if (!reqs.length) return [];
  const ids = [...new Set(reqs.map(r => r.employee_id))], own0 = has('owner', 'admin');
  const [emps, ms, buyers] = await Promise.all([db.get('employees', { id: 'in.(' + ids.join(',') + ')', select: 'id,manager_id,department_id,full_name,emp_no' }).then(r => withTeam(r, ids)),
    own0 ? db.get('members', { company_id: 'eq.' + S.cid, select: 'user_id,role,extra_roles,employee_id' }).catch(() => []) : null,
    own0 ? db.get('member_perms', { company_id: 'eq.' + S.cid, perm: 'eq.purch', select: 'user_id' }).catch(() => []) : null]);
  // the owner stands in where nobody else can act (0085): no finance user, no HR/admin user, or a manager without a login
  if (own0) { const hasR = rs => ms.some(m => rs.includes(m.role) || (m.extra_roles || []).some(x => rs.includes(x))), accs = new Set(ms.filter(m => m.role === 'accountant' || (m.extra_roles || []).includes('accountant')).map(m => m.user_id));
    cache.ownMem = { noFin: !hasR(['finance']), noHR: !hasR(['hr', 'admin']), noBuyer: !buyers.some(b => accs.has(b.user_id)), linked: new Set(ms.map(m => m.employee_id).filter(Boolean)) }; cache.noFin = cache.ownMem.noFin; }
  const em = {}; emps.forEach(e => em[e.id] = e);
  const sv = new Set(srv || []), own = reqs.filter(r => canAct(r, em[r.employee_id]) || sv.has(r.id)).map(r => Object.assign(r, { _emp: em[r.employee_id] || { id: r.employee_id, full_name: '—', emp_no: '' } })), seen = new Set(own.map(r => r.id));
  return own.concat((del || []).filter(r => !seen.has(r.id)));
}
function canAct(r, e) {
  const st = r.route[r.step]; if (!st) return false;
  if (S.emp && r.employee_id === S.emp) return false;
  const om = has('owner') && cache.ownMem;   // (admins load it too, for the purchasing step)
  if (st === 'm') return !!(e && ((S.emp && e.manager_id === S.emp) || (om && e.manager_id && !om.linked.has(e.manager_id))));
  if (st === 'p') return has('hr', 'admin') || !!(om && om.noHR);
  if (st === 'b') return (can('purch') && !has('owner', 'admin', 'finance')) || (has('owner', 'admin') && !!(cache.ownMem ? cache.ownMem.noBuyer : true));
  if (st === 'h') return !!(S.company && S.company.hr_manager && S.company.hr_manager === S.session.user.id);
  if (st === 'f') return has('finance') || (has('owner') && cache.noFin === true);
  if (st === 'g') return has('owner');
  return false;
}

/* ===== two-step verification (TOTP authenticator app) ===== */
const authFetch = async (path, method = 'GET', body) => {
  const r = await fetch(CFG.url + '/auth/v1/' + path, { method, headers: { apikey: CFG.key, Authorization: 'Bearer ' + S.session.access_token, 'Content-Type': 'application/json' }, body: body ? JSON.stringify(body) : undefined }).catch(e => { throw new ApiError(arMsg(e.message), 0); });
  const j = r.status === 204 ? {} : await r.json().catch(() => ({})); if (!r.ok) throw new ApiError(/code|otp|invalid/i.test(j.msg || j.message || j.error_code || '') ? tr('الرمز غير صحيح أو انتهت صلاحيته') : authMsg(j), r.status); return j;
};
const totpFactors = async () => ((await authFetch('user')).factors || []).filter(f => f.factor_type === 'totp');
async function mfaVerify(factorId, code) {
  if (!/^\d{6}$/.test(code)) throw new Error('الرمز 6 أرقام من تطبيق المصادقة');
  const ch = await authFetch('factors/' + factorId + '/challenge', 'POST', {});
  const j = await authFetch('factors/' + factorId + '/verify', 'POST', { challenge_id: ch.id, code });
  setSession(Object.assign({ user: S.session.user }, j));
}
/* 0359 (0426: any account) locked after repeated wrong passwords from this network. The time left counts down and the page opens by itself */
function lockedView(lk) {
  const until = Date.now() + Math.max(1, +lk.minutes || 1) * 60000, staff = /@staff\.waad\.app$/i.test(((S.session || {}).user || {}).email || '');
  $('#app').innerHTML = `<div class="auth"><div class="abox">${brand()}<div class="card"><h2>${esc(tr('حسابك مقفل مؤقتا'))}</h2>
    <p>${esc(tr('تكررت محاولات دخول بكلمة مرور خاطئة من الشبكة التي تستخدمها الآن، فأوقفنا الدخول منها لحماية بيانات منشأتك.'))}</p>
    ${lk.others.length ? `<p>${esc(tr('المنشأة'))}: <b data-nt>${esc(lk.name)}</b></p>` : ''}<p role="status">${esc(tr('الدقائق المتبقية'))}: <b class="num" id="lkleft"></b></p>
    <h3>${esc(tr('ماذا تفعل؟'))}</h3><ul class="small" style="margin:0;padding-inline-start:18px;line-height:1.9">
      <li>${esc(tr('انتظر انتهاء المدة، وتفتح الصفحة وحدها.'))}</li>
      <li>${esc(tr('أو اطلب من مالك المنشأة أو مدير النظام فك القفل من الإعدادات، قسم «الأمان والدخول».'))}</li>
      ${staff ? '' : `<li>${esc(tr('أو سجّل الخروج واضغط «نسيت كلمة المرور؟»: الرابط الذي يصل إلى بريدك يفتح حسابك مباشرة.'))}</li>`}</ul>
    <p class="muted small">${esc(tr('إذا لم تكن أنت من أخطأ في كلمة المرور فأخبر مدير النظام، وفعّل التحقق بخطوتين لحسابك: الدخول به لا يُقفل.'))}</p>
    <button class="btn pri full" id="lktry">${esc(tr('إعادة المحاولة'))}</button>
    ${lk.others.length ? `<h3>${esc(tr('منشآتك الأخرى غير مقفلة'))}</h3>` + lk.others.map(c => `<button type="button" class="btn full" style="margin-top:6px" data-lkc="${esc(c.company_id)}">${esc(tr('فتح'))} <b data-nt>${esc(c.name)}</b></button>`).join('') : ''}</div>
    <p class="muted small" style="text-align:center"><a href="#" id="lko">${esc(tr('تسجيل الخروج'))}</a></p></div></div>`;
  const el = $('#lkleft'), tick = () => { if (!el.isConnected) return clearInterval(t); const m = Math.ceil((until - Date.now()) / 60000); if (m <= 0) { clearInterval(t); boot(); } else if (el.textContent !== String(m)) el.textContent = m; }, t = setInterval(tick, 5000); tick();
  $('#lktry').onclick = ev => busy(ev.target, boot);
  $$('[data-lkc]').forEach(b => b.onclick = () => busy(b, () => { S.cid = b.dataset.lkc; LS.set('waad.cid', S.cid); history.replaceState(null, '', '#/home'); return boot(); }));
  $('#lko').onclick = async e => { e.preventDefault(); await authApi.signOut(); authView(); };
}
function mfaChallengeView() {
  $('#app').innerHTML = `<div class="auth"><div class="abox">${brand()}<div class="card"><h2>التحقق بخطوتين</h2>
    <p class="muted small">افتح تطبيق المصادقة في جوالك (Google Authenticator أو Microsoft Authenticator) واكتب الرمز الظاهر لحساب وعد.</p>
    <form id="mf" novalidate>${field('رمز التحقق', '<input name="code" inputmode="numeric" autocomplete="one-time-code" maxlength="6" dir="ltr" required style="letter-spacing:6px;font-size:20px;text-align:center">')}<div id="merr2"></div><div style="height:12px"></div><button class="btn pri full" id="mfb">تحقق</button></form></div>
    <p class="muted small" style="text-align:center"><a href="#" id="mfr">${esc(tr('فقدت الجوال؟ استخدم رمز استرداد'))}</a> · <a href="#" id="mfo">تسجيل الخروج</a></p></div></div>`;
  $('#mf').code.focus();
  $('#mfo').onclick = async e => { e.preventDefault(); await authApi.signOut(); authView(); };
  // 0303: a one-time recovery code removes the lost authenticator; the person then adds a new one (and the company may require it)
  $('#mfr').onclick = e => { e.preventDefault(); modal(tr('رمز استرداد'), `<p class="muted small" style="margin-top:0">${esc(tr('اكتب أحد رموز الاسترداد العشرة التي حفظتها عند تفعيل التحقق بخطوتين. يعمل كل رمز مرة واحدة، ثم تضيف تطبيق مصادقة جديدا.'))}</p>${field('رمز الاسترداد', inp('rc', '', 'dir="ltr" required autocomplete="off" placeholder="XXXXX-XXXXX" style="letter-spacing:2px;text-align:center"'))}`,
    { ok: tr('تحقق'), onOk: async f => { const ok = await db.rpc('mfa_recovery_use', { p_code: f.rc }); if (!ok) throw new Error(tr('الرمز غير صحيح أو مستخدم من قبل'));
      toast(tr('أُزيل تطبيق المصادقة القديم. أضف تطبيقا جديدا الآن')); await refreshSession().catch(() => {}); boot(); } }); };
  $('#mf').onsubmit = async e => { e.preventDefault(); const code = e.target.code.value.trim();
    try { await busy($('#mfb'), async () => { const [f] = (await totpFactors()).filter(x => x.status === 'verified'); if (!f) throw new Error('لا يوجد تطبيق مصادقة مربوط'); await mfaVerify(f.id, code); }); boot(); }
    catch (er) { showErr('#merr2', er); } };
}
// 0201: the company requires it and this account has no authenticator yet: nothing opens until it is added
function mfaRequiredView() {
  $('#app').innerHTML = `<div class="auth"><div class="abox">${brand()}<div class="card"><h2>${esc(tr('التحقق بخطوتين مطلوب'))}</h2>
    <p class="small">${esc(tr('منشأتك تطلب من كل من له صلاحيات إدارية تفعيل التحقق بخطوتين لحماية بياناتها. فعّله الآن مرة واحدة، ثم يُطلب منك رمز من تطبيق المصادقة عند كل دخول.'))}</p>
    <button class="btn pri" id="mfrq" style="width:100%">${esc(tr('تفعيل الآن'))}</button>
    <p class="muted small" style="text-align:center"><a href="#" id="mfo">${esc(tr('تسجيل الخروج'))}</a></p></div></div></div>`;
  $('#mfo').onclick = async e => { e.preventDefault(); await authApi.signOut(); authView(); };
  $('#mfrq').onclick = () => mfaSetup(() => boot());
}
async function mfaSetup(after) {
  const fs = await totpFactors().catch(e => { toast(e.message); return null; }); if (!fs) return;
  const on = fs.find(f => f.status === 'verified');
  if (on && S.mfa && S.mfa.required) return modal('التحقق بخطوتين', `<div class="note">${esc(tr('مفعّل، ومنشأتك تجعله إلزاميا للإدارة فلا يمكن إيقافه من هنا.'))}</div>`, { ok: 'تم', onOk: async () => {} });
  if (on) {
    modal('التحقق بخطوتين', `<div class="note">${esc(tr('مفعّل، يُطلب رمز من تطبيق المصادقة عند كل دخول.'))}</div><p class="muted small">${esc(tr('عند الإيقاف يكفي البريد وكلمة المرور للدخول إلى حسابك.'))}</p>`, { ok: 'إيقاف التحقق بخطوتين', onOk: async () => {
      await authFetch('factors/' + on.id, 'DELETE'); S.mfa = { enrolled: false }; toast(tr('أُوقف التحقق بخطوتين')); ADMIN ? boot() : route(); } });
    return;
  }
  for (const f of fs) await authFetch('factors/' + f.id, 'DELETE').catch(() => {});   // leftovers of an unfinished setup
  let en; try { en = await authFetch('factors', 'POST', { factor_type: 'totp', friendly_name: 'Waad ' + Date.now() }); } catch (e) { return toast(e.message); }
  const t = en.totp || {}, secret = t.secret || '';
  modal('تفعيل التحقق بخطوتين', `<ol class="small" style="padding-inline-start:18px;margin-top:0"><li>${esc(tr('ثبّت تطبيق مصادقة في جوالك مثل Google Authenticator أو Microsoft Authenticator.'))}</li>
      <li>${esc(tr('امسح الرمز التالي من التطبيق، أو أدخل المفتاح يدويا.'))}</li><li>${esc(tr('اكتب الرمز المكوّن من 6 أرقام الذي يظهر في التطبيق.'))}</li></ol>
    <div style="text-align:center" data-nt>${QR.svg(t.uri || '', 180)}<div class="small num" dir="ltr" id="mfs" style="word-break:break-all;margin-top:6px">${esc(secret)}</div></div>
    <div class="fg">${field('رمز التحقق', '<input name="code" inputmode="numeric" autocomplete="one-time-code" maxlength="6" dir="ltr" required>')}</div>`, {
    ok: 'تفعيل', onOk: async f => { await mfaVerify(en.id, (f.code || '').trim()); S.mfa = { enrolled: true, aal: 'aal2' }; toast(tr('فُعّل التحقق بخطوتين'));
      const go = () => typeof after === 'function' ? after() : ADMIN ? boot() : route();
      if (!ADMIN && typeof recoveryCodesBox === 'function') setTimeout(() => recoveryCodesBox(go), 80); else go(); } });   // 0303: recovery codes right after
}
// report unexpected script errors (message and place only) so they can be fixed before anyone complains
let ERR_N = 0;
function reportError(message, source) {
  if (!S.session || !S.cid || ERR_N++ > 20 || !message) return;
  db.rpc('log_client_error', { p_company: S.cid, p_message: String(message).slice(0, 500), p_source: String(source || '').slice(0, 300), p_route: (location.hash || '').split('?')[0], p_agent: navigator.userAgent.slice(0, 200) }).catch(() => {});
}
// errors from outside Waad's own page are not ours to fix: browser extensions, translators and content blockers inject
// scripts whose errors reach us only as a bare «Script error.» with no place, or from an extension address
const foreignError = e => (/^Script error\.?$/.test(e.message || '') && !e.lineno) || /^(chrome|moz|safari(-web)?)-extension:|^webkit-masked-url:/.test(e.filename || '')
  || (e.filename && !e.filename.startsWith(location.origin) && !/^blob:|^data:/.test(e.filename));
window.addEventListener('error', e => { if (!foreignError(e)) reportError(e.message, (e.filename || '').split('/').pop() + ':' + e.lineno + ':' + e.colno); });
window.addEventListener('unhandledrejection', e => { const r = e.reason || {}; if (r.status && r.status < 500) return; reportError(r.message || String(r), r.stack && String(r.stack).split('\n')[1]); });

/* ===== request attachments: images are shrunk in the browser; PDFs up to 3 MB ===== */
const docLabel = l => l.doc_label_en ? xT(l.doc_label || '', l.doc_label_en) : l.doc_label || '';   // a worker's language: its own word, else English
const refLabel = l => l.ref_label_en ? xT(l.ref_label || '', l.ref_label_en) : l.ref_label || '';
const blobB64 = b => new Promise((res, rej) => { const fr = new FileReader(); fr.onload = () => res(String(fr.result).split(',')[1] || ''); fr.onerror = () => rej(new Error('تعذّر قراءة الملف')); fr.readAsDataURL(b); });
// phones and tablets: next to every picture upload, a button that opens the camera directly; the photo joins that field's files
const CAM_OK = (() => { try { return matchMedia('(pointer:coarse)').matches && !!new DataTransfer(); } catch (e) { return false; } })();
function camify(root) {
  $$('input[type=file]:not([data-cam]):not([capture])', root).forEach(inp => {
    inp.dataset.cam = 1; if (!/image/.test(inp.accept || '')) return;
    const lb = document.createElement('label'); lb.className = 'btn sm cam'; lb.style.marginTop = '6px';
    lb.innerHTML = `📷 ${esc(tr('تصوير بالكاميرا'))}<input type="file" accept="image/*" capture="environment" hidden data-cam="1">`;
    (inp.closest('label') || inp).insertAdjacentElement('afterend', lb);
    lb.querySelector('input').onchange = ev => { const f = ev.target.files[0]; if (!f) return; const dt = new DataTransfer();
      if (inp.multiple) [...inp.files].forEach(x => dt.items.add(x)); dt.items.add(f); inp.files = dt.files; ev.target.value = '';
      inp.dispatchEvent(new Event('change', { bubbles: true })); toast(tr('أُضيفت الصورة')); };
  });
}
if (CAM_OK) { let camQ = false; new MutationObserver(() => { if (camQ) return; camQ = true; requestAnimationFrame(() => { camQ = false; camify(document); }); }).observe(document.documentElement, { childList: true, subtree: true }); }
async function readAttachment(file) {
  const pdf = /\.pdf$/i.test(file.name) || (file.type === 'application/pdf' && !/\.(exe|com|bat|cmd|scr|pif|msi|lnk|hta|js|vbs|ps1|jar|apk|sh)$/i.test(file.name));
  if (pdf) { if (file.size > 3 * 1048576) throw new Error(tr('حجم الملف أكبر من 3 ميجابايت') + ': ' + file.name); return { name: file.name, mime: 'application/pdf', data: await blobB64(file) }; }
  if (!/^image\//.test(file.type) && !/\.(jpe?g|png|webp|heic|heif)$/i.test(file.name)) throw new Error(tr('المرفق صورة أو PDF فقط') + ': ' + file.name);
  let bmp; try { bmp = await createImageBitmap(file); } catch (e) { throw new Error(tr('تعذّر فتح الصورة، صوّرها بصيغة JPG أو PDF') + ': ' + file.name); }
  const k = Math.min(1, 1600 / Math.max(bmp.width, bmp.height)), c = document.createElement('canvas');
  c.width = Math.round(bmp.width * k); c.height = Math.round(bmp.height * k); const x = c.getContext('2d'); x.fillStyle = '#fff'; x.fillRect(0, 0, c.width, c.height); x.drawImage(bmp, 0, 0, c.width, c.height);
  const blob = await new Promise(r => c.toBlob(r, 'image/jpeg', 0.82));
  if (!blob || blob.size > 3 * 1048576) throw new Error(tr('حجم الملف أكبر من 3 ميجابايت') + ': ' + file.name);
  return { name: file.name.replace(/\.[^.]+$/, '') + '.jpg', mime: 'image/jpeg', data: await blobB64(blob) };
}
// tells the access log what was opened (0128); never holds up the screen
function accessNote(kind, o = {}) { if (S.cid) db.rpc('access_note', { p_company: S.cid, p_kind: kind, p_emp: o.emp || null, p_ref: o.ref == null ? null : String(o.ref), p_label: o.label || null }).catch(() => {}); }
async function openAttachment(id, table = 'request_attachments') {
  accessNote('file', { ref: table + ':' + id, label: table });
  const w = window.open('', '_blank');
  try { const a = await fileBytes(table, id), u = a.u;
    // only PDFs and pictures open in a tab; anything else (Word, Excel, drawings…) is downloaded — a stored HTML or SVG file
    // opened from a blob would run inside the system with the user's session
    const inline = /^(application\/pdf|image\/(jpeg|png|webp|gif))$/.test(String(a.mime || '').toLowerCase());
    const url = URL.createObjectURL(new Blob([u], { type: inline ? a.mime : 'application/octet-stream' }));
    if (!inline) { if (w) w.close(); const l = document.createElement('a'); l.href = url; l.download = a.name || 'file'; document.body.appendChild(l); l.click(); l.remove(); setTimeout(() => URL.revokeObjectURL(url), 4000); return; }
    if (w) w.location = url; else location.href = url;
  } catch (er) { if (w) w.close(); toast(er.message); }
}
