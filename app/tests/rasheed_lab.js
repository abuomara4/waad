'use strict';
/* Rasheed without a browser: the real sources of the page (core.js navItems, HELP, GUIDE, the engine, assistant.js, the generated
   knowledge) run in Node with an empty page and a stand-in for the database, and site/assistant.js the same way. Used by
   rasheed_test.js; by hand:  node app/tests/rasheed_lab.js owner|hr|emp|sales|site "question" "follow-up" … */
const fs = require('fs'), path = require('path'), vm = require('vm'), W = path.join(__dirname, '..', '..');
const read = f => fs.readFileSync(path.join(W, f), 'utf8');
// an element that accepts anything
function anyEl() { const f = function () {}; const store = {};
  return new Proxy(f, { get(t, k) { if (k === Symbol.toPrimitive) return () => ''; if (k === Symbol.iterator) return function* () {}; if (k in store) return store[k];
      if (k === 'length') return 0; if (k === 'then') return undefined; if (['innerHTML', 'textContent', 'value', 'lang', 'dir', 'className'].includes(k)) return ''; if (k === 'querySelectorAll') return () => []; if (k === 'querySelector' || k === 'closest' || k === 'getElementById') return () => null;
      return (store[k] = anyEl()); }, set(t, k, v) { store[k] = v; return true; }, apply() { return anyEl(); }, has() { return true; } }); }
function box() {
  const ls = {}, doc = { documentElement: anyEl(), body: anyEl(), head: anyEl(), querySelector: () => null, querySelectorAll: () => [], getElementById: () => null, createElement: () => anyEl(), addEventListener() {}, removeEventListener() {}, visibilityState: 'visible', cookie: '', title: '' };
  class D0 extends Date { constructor(...a) { if (a.length) super(...a); else super(NOW); } static now() { return NOW; } }
  const g = { Date: D0, console: { log() {}, warn() {}, error() {}, info() {} }, document: doc, navigator: { userAgent: 'node', language: 'ar', onLine: true, webdriver: true }, location: { hash: '', href: 'http://localhost/', search: '', pathname: '/', origin: 'http://localhost', host: 'localhost', hostname: 'localhost', reload() {}, replace() {} },
    localStorage: { getItem: k => (k in ls ? ls[k] : null), setItem(k, v) { ls[k] = String(v); }, removeItem(k) { delete ls[k]; }, key: () => null, length: 0 }, history: { replaceState() {}, pushState() {} },
    setTimeout: () => 0, clearTimeout() {}, setInterval: () => 0, clearInterval() {}, requestAnimationFrame: () => 0, queueMicrotask, fetch: () => Promise.reject(new Error('no network')), matchMedia: () => ({ matches: false, addEventListener() {}, addListener() {} }),
    addEventListener() {}, removeEventListener() {}, dispatchEvent() {}, URL, URLSearchParams, TextEncoder, TextDecoder, Intl, Blob, atob, btoa, crypto: globalThis.crypto, performance, structuredClone, AbortController, Event, CustomEvent: Event, innerWidth: 1280, innerHeight: 800, scrollTo() {}, CSS: { escape: s => s },
    HTMLElement: class {}, Element: class {}, Node: class {}, MutationObserver: class { observe() {} disconnect() {} }, IntersectionObserver: class { observe() {} disconnect() {} }, ResizeObserver: class { observe() {} disconnect() {} }, FileReader: class {}, Image: class {}, FormData: class {} };
  g.sessionStorage = g.localStorage; g.window = g; g.self = g; g.top = g; g.globalThis = g; return g;
}
// ---- the sample company behind the stand-in database: every figure is chosen here, so a wrong one shows ----
const NOW = Date.parse('2026-12-27T09:00:00Z'), TODAY = '2026-12-27', plus = n => new Date(Date.parse(TODAY) + n * 864e5).toISOString().slice(0, 10);
const FIG = { headcount: 87, saudi: 31, present: 70, expected: 80, late: 6, leave: 5, probation: 9, clearance: 2, nit: 34.5, turnover: 12.4, leftM: 3, joinM: 4, left: 14.25, ent: 21, net: 7350, cash: 1200, bank: 54000, supp: 9800, suppLate: 2300, overdue: 4100, sales: 125000, exp: 40000, rev: 100000 };
function mockDb(calls) {
  // eos_calc's rule, written again from the law's text (Art. 84, 85): the lab must not borrow Rasheed's own sum
  const eos = p => { const s = new Date(p.p_start + 'T00:00:00Z'), e = new Date(Date.parse(p.p_end) + 864e5); let y = e.getUTCFullYear() - s.getUTCFullYear(); const an = k => Date.UTC(s.getUTCFullYear() + k, s.getUTCMonth(), s.getUTCDate());
    if (an(y) > +e) y--; const yrs = y + (+e - an(y)) / (an(y + 1) - an(y)), full = p.p_wage * (Math.min(yrs, 5) / 2 + Math.max(yrs - 5, 0)), fr = p.p_reason !== 'resign' ? 1 : yrs < 2 ? 0 : yrs <= 5 ? 1 / 3 : yrs < 10 ? 2 / 3 : 1;
    return [{ award: Math.round(full * fr * 100) / 100, full: Math.round(full * 100) / 100, fraction: fr, years: yrs }]; };
  const rpc = { eos_calc: eos, hr_dashboard: () => ({ today: { present: FIG.present, expected: FIG.expected, late: FIG.late, leave: FIG.leave }, probation: FIG.probation, clearance_open: FIG.clearance, active: FIG.headcount, saudi: FIG.saudi, turnover: FIG.turnover, by_dept: [{ name: 'المبيعات', n: 40 }, { name: 'المالية', n: 47 }], payroll: [{ p: '2026-11', gross: 610000, net: 570000, employer_gosi: 41000 }] }),
    hr_kpi_ref: () => ({ headcount: FIG.headcount, saudi: FIG.saudi, turnover: FIG.turnover, leavers: FIG.leftM, joiners: FIG.joinM }), nit_now: () => ({ pct: FIG.nit }),
    att_sheet: () => [{ employee_id: 'e1', status: 'absent', late_min: 0 }, ...[17, 12, 9, 8, 6, 5].map(m => ({ employee_id: 'e2', status: 'present', late_min: m }))], doc_alerts: () => [{ employee_id: 'e1', kind: 'doc', label: 'iqama', level: 'soon', days_left: 12 }, { employee_id: 'e2', kind: 'contract', label: 'contract', level: 'expired', days_left: -3 }],
    vat_summary: () => [{ output_vat: 15000, input_vat: 6000, net_vat: 9000 }], ask_money_sum: () => ({ v: FIG.sales, n: 12, returns: 0, net: FIG.sales }), income_statement: () => [{ section: 'revenue', amount: FIG.rev }, { section: 'net_profit', amount: FIG.rev - FIG.exp }],
    trial_balance: () => [{ code: '1110', debit: FIG.cash, credit: 0 }, { code: '1120', debit: FIG.bank, credit: 0 }], aging: () => [{ party: 'مورد الخير', net: FIG.supp, d1_30: FIG.suppLate }], overdue_customers: () => [{ name: 'عميل أول', overdue: FIG.overdue }], reorder_list: () => [{ item_id: 'i1', on_hand: 2 }], project_summary: () => [{ name: 'برج الندى', status: 'active', tasks: 10, tasks_done: 4 }], leave_balance: () => FIG.left };
  const get = { requests: [{ kind: 'leave', status: 'pending', route: ['manager'], step: 0, created_at: TODAY + 'T08:00:00Z' }], employee_documents: [{ doc_type: 'iqama', expiry_date: plus(40) }], contracts: [{ contract_type: 'fixed', start_date: '2025-01-01', end_date: '2026-12-31' }], payroll_lines: [{ run_id: 'r1', net: FIG.net, gross: 8000 }], payroll_runs: [{ id: 'r1', year: 2026, month: 11, status: 'approved' }],
    legal_cases: [{ status: 'open' }, { status: 'closed' }], it_tickets: [{ status: 'open' }], service_tickets: [{ status: 'new' }, { status: 'open' }], items: [{ id: 'i1', name: 'ورق' }], branches: [], parties: [], projects: [{ status: 'active' }] };
  return { rpc: async (n, a) => { calls.push('rpc:' + n); if (!(n in rpc)) { if (/^assistant_/.test(n)) return []; throw new Error('lab: no rpc ' + n); } return rpc[n](a || {}); }, get: async (t, a) => { calls.push('get:' + t); if (!(t in get)) throw new Error('lab: no table ' + t); return get[t]; } };
}
let APPSRC = null;
function appSource() {
  if (APPSRC) return APPSRC;
  const b = read('app/build.py').split("html = f'''")[1].split('waadReadyNow();')[0], files = [...b.matchAll(/\{r\('([\w]+\.js)'\)\}/g)].map(m => m[1]);
  const EN = {}; read('app/i18n/en.tsv').split('\n').forEach(l => { if (l && l[0] !== '#') { const i = l.indexOf('\t'); if (i > 0) EN[l.slice(0, i)] = l.slice(i + 1); } });
  const src = f => read('app/src/' + f).replace(/^'use strict';/, '').replace(/__WAAD_\w+__/g, 'x');
  APPSRC = [['pre', 'const WAAD_SPLIT = false, EN = ' + JSON.stringify(EN) + '; let EN_OK = true; const WAAD_CHUNKS = {}; var toolsMount = () => {}, TOOLS_HTML = "";'], ...files.map(f => [f, src(f)]), ['forms_lib.js', src('forms_lib.js')], ['assistant_kb.js', src('assistant_kb.js')]];
  return APPSRC;
}
const ROLES = { owner: { roles: ['owner'], emp: null, plan: 'enterprise' }, asas: { roles: ['owner'], emp: null, plan: 'asas' }, hr: { roles: ['hr'], emp: 'e1', plan: 'enterprise' }, emp: { roles: ['employee'], emp: 'e1', plan: 'enterprise' }, sales: { roles: ['sales'], perms: ['sales'], emp: 'e1', plan: 'enterprise' }, fin: { roles: ['finance'], emp: 'e1', plan: 'enterprise' } };
const MODS = { asas: ['hr', 'finance'], enterprise: ['hr', 'finance', 'sales', 'purch', 'stock', 'proj'] };
function app(role, lang) {
  const g = box(), R = ROLES[role], calls = []; vm.createContext(g);
  const code = appSource().filter(([f]) => f !== 'demo.js').map(([, s]) => s).join('\n;\n').replace(/^\s*boot\(\);/gm, '');
  const setup = `;(${function (R, MODS, lang) {
    LANG = lang === 'en' ? 'en' : 'ar'; S.session = { user: { id: 'u1', email: 'a@b.test' } }; S.cid = 'c1'; S.role = R.roles[0]; S.roles = new Set(R.roles); S.emp = R.emp; S.perms = new Set(R.perms || []); S.myEmp = R.emp ? { id: R.emp, full_name: 'سالم أحمد', hire_date: '2023-01-01' } : null; S.companies = [{ company_id: 'c1', name: 'شركة المختبر' }];
    S.company = { id: 'c1', name: 'شركة المختبر', att_enabled: true, fy_end_month: 12 }; S.sub = { status: 'active', modules: MODS[R.plan], tier: R.plan, plan: R.plan, ends_on: '2099-01-01', paid_until: '2099-01-01' }; S.premium = R.plan !== 'asas'; S.canPR = true;
    S.open = R.plan === 'asas' ? { asas: true, numow: false, riyada: false, enterprise: false } : { asas: true, numow: true, riyada: true, enterprise: true };
  }})(${JSON.stringify(R)}, ${JSON.stringify(MODS)}, ${JSON.stringify(lang || 'ar')});
  globalThis.__lab = { ask: (q, id) => asAnswer(q, id), T2: (p, en) => { AS_EN = en; const r = aT(p); AS_EN = false; return r; }, pat: q => asAnswer1(AE.say(q)), html: a => asMsgHtml1({ a }), nav: () => navItems().filter(i => i.h).map(i => i.h), db, AE, docs: () => asIndex().docs, S, AS, T: aT };`;
  // the calls a screen makes on the way (leave balance, employees) answer from the sample company
  vm.runInContext(code + setup, g, { filename: 'waad-app.js' });
  const m = mockDb(calls); g.__lab.db.rpc = m.rpc; g.__lab.db.get = m.get; g.__m = { ent: FIG.ent, left: FIG.left, ref: { headcount: FIG.headcount, saudi: FIG.saudi, turnover: FIG.turnover, leavers: FIG.leftM, joiners: FIG.joinM } };
  vm.runInContext('leaveBalance = async () => ({ left: __m.left, ent: __m.ent }); hrRef = async () => __m.ref; employeesMap = async () => ({ e1: { full_name: "سالم أحمد" }, e2: { full_name: "منى خالد" } });', g);
  return { ask: async (q, id) => flat(await g.__lab.ask(q, id), null, g.__lab.T2), pat: async q => { const a = await g.__lab.pat(q); return a && !a.out ? (a.turn || !(a.id || a.rt) ? 'trust' : a.rt || 'fact:' + a.id) : ''; }, html: a => g.__lab.html(a.raw), nav: g.__lab.nav, docs: g.__lab.docs, calls, reset: () => { g.__lab.AS.ctx = null; } , AE: g.__lab.AE };
}
function site(lang) {
  const g = box(); vm.createContext(g); g.document.documentElement = { lang: lang || 'ar' };
  vm.runInContext(read('site/assistant-kb.js') + '\n;' + read('site/assistant.js') + '\n;globalThis.__AE = AE;', g);
  const T = p => (Array.isArray(p) ? p[lang === 'en' ? 1 : 0] : p || '');
  return { ask: async (q, id) => flat(g.__asAnswer(q, id), T, (p, e) => (Array.isArray(p) ? p[e || lang === 'en' ? 1 : 0] || p[0] : p || '')), AE: g.__AE, pat: async q => { const a = g.__asPatterns(g.__AE.say(q)); return a && !a.out ? (a.turn || !a.id ? 'trust' : 'fact:' + a.id) : ''; }, reset: () => g.__asReset && g.__asReset() };
}
// an answer as one text: what the person reads, and where it sends them
function flat(a, T, T2) { if (T2) T = p => T2(p, !!a.en);
  const t = x => (x == null ? '' : typeof x === 'string' ? x : T(x));
  const body = [t(a.title), a.note, a.text, ...(a.list || []), ...(a.steps || []).map(t)].concat(a.took || [], ...(a.also || []).map(x => [t(x.title), x.text, x.ref])).filter(Boolean).join('\n');
  return { text: body, title: t(a.title), ref: a.ref || '', law: a.lawx ? a.lawx.n : a.law ? +((String(t(a.title) + JSON.stringify(a.title))).match(/Article (\d+)/) || [])[1] || null : null, go: a.go || a.link || '', act: a.act || '', rel: a.rel || [], unsure: !!(a.sugg || a.unsure || a.out), raw: a };
}
module.exports = { app, site, FIG, ROLES, TODAY, NOW };
if (require.main === module) (async () => { const [who, ...qs] = process.argv.slice(2), [r, l] = who.split(':'), A = r === 'site' ? site(l) : app(r, l);
  for (const q of qs) { const x = await A.ask(q); console.log('\n؟ ' + q + '\n' + (x.unsure ? '[unsure] ' : '') + x.text + '\n   → ' + x.go + ' ' + x.act + (x.law ? ' · م' + x.law : '') + (x.rel.length ? ' · rel: ' + x.rel.join(' | ') : '')); } })();
