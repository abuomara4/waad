'use strict';
/* node app/tests/rasheed_test.js [-v] [bank file] — asks Rasheed every question of the bank (rasheed_bank.js), on the website and in the
   system, and grades the answer: right / partly / wrong / unanswered. Everything must be right. The date is fixed, so the figures that
   change by date (GOSI, Nitaqat) stay comparable. */
const LAB = require('./rasheed_lab.js'), path = require('path');
const V = process.argv.includes('-v'), file = process.argv.slice(2).find(x => !x.startsWith('-')), BANKS = file ? [path.resolve(file)] : ['./rasheed_bank.js', './rasheed_bank2.js', './rasheed_bank3.js', './rasheed_bank4.js', './rasheed_bank5.js', './rasheed_bank6.js', './rasheed_bank7.js', './rasheed_bank8.js', './rasheed_bank9.js', './rasheed_bank10.js', './rasheed_bank11.js', './rasheed_bank12.js', './rasheed_bank13.js', './rasheed_review.js', './rasheed_blind98.js', './rasheed_para.js', './rasheed_figs.js', './rasheed_blind28a.js', './rasheed_blind28b.js', './rasheed_blind28c.js', './rasheed_blind28d.js', './rasheed_blind29.js', './rasheed_blind29b.js', './rasheed_blind0102.js', './rasheed_blind0102b.js', './rasheed_blind0102c.js', './rasheed_blind0102d.js'].filter(f => { try { require.resolve(f); return true; } catch (e) { return false; } });
const arr = x => (x == null ? [] : Array.isArray(x) ? x : [x]);
const rxs = x => arr(x).map(v => (typeof v === 'string' ? new RegExp(v) : v));
const NORM = LAB.site('ar').AE.norm;
const REFUSE = /(ليست ضمن صلاحيات|ضمن صلاحيات حسابك|within your account|not within)/, OUTSIDE = /(خارج ما اجيب عنه|outside what I cover)/i;
function grade(x, r) {
  const txt = x.text + '\n' + NORM(x.text), n = [];
  const cited = new Set([x.law, ...[...(x.text + ' ' + x.ref).matchAll(/(?:الماد[ةه]|المواد|المادتان|Articles?|Art\.|م)\s*\(?(\d{1,3})(?:[^\d\n]{1,4}(\d{1,3})(?![\d,%]))?/g)].flatMap(m => [+m[1], +m[2]])].filter(Boolean));
  const okA = !r.a || arr(r.a).some(a => cited.has(a)), t = rxs(r.t).map(re => re.test(txt)), bad = rxs(r.n).some(re => re.test(txt));
  const go = !r.go || arr(r.go).some(g => String(x.go).includes(g) || (x.raw.acts || []).some(b => String(b.act).includes(g)) || String(x.act).includes(g) || (g === '#/requests' && /^req:/.test(x.act))), act = !r.act || r.act.test(x.act);
  if (x.raw.ask === 'which' && !r.ask) return r.out ? 'wrong' : 'unanswered';
  if (r.out) return OUTSIDE.test(txt) ? 'right' : x.unsure ? 'unanswered' : 'wrong';
  if (OUTSIDE.test(txt) || x.unsure || /لم أجد إجابة دقيقة|could not find a clear answer/.test(x.text)) return 'unanswered';
  if (r.no) return REFUSE.test(txt) ? 'right' : 'wrong';
  if (r.ask && !(x.raw.opts || []).length) return 'wrong';
  if (!r.ask && x.raw.ask && !(t.length || r.a)) return 'partly';
  if (bad) return 'wrong';
  const all = [okA, go, act, ...t]; if (all.every(Boolean)) return 'right';
  return all.some((v, i) => v && (i > 2 || (i === 0 && r.a) || (i === 1 && r.go) || (i === 2 && r.act))) ? 'partly' : 'wrong';
}
// his sums are the calculators' sums (site/pages/tools.html), and his plans are the published ones (site/pages/pricing.html)
function sums() {
  const fs = require('fs'), vm = require('vm'), W = path.join(__dirname, '..', '..'), src = fs.readFileSync(path.join(W, 'site/pages/tools.html'), 'utf8').match(/<script>\s*(\(function[\s\S]*?)<\/script>/)[1], X = LAB.site('ar').AE.SUM, bad = [];
  const g = { document: { documentElement: { lang: 'en' }, getElementById: () => null, querySelectorAll: () => [], querySelector: () => null, addEventListener() {} }, location: { hash: '', search: '' }, history: {}, addEventListener() {}, MutationObserver: class { observe() {} }, URLSearchParams, NUMX: {} }; g.window = g;
  const D = class extends Date { constructor(...a) { if (a.length) super(...a); else super(LAB.NOW); } }; g.Date = D;
  vm.runInNewContext(src.replace('var opts = function', 'window.__calc = calc; var opts = function'), g);
  const run = (id, v) => { let out = ''; const f = { querySelector: () => ({ set innerHTML(h) { out = h; } }) }; for (const k in v) f[k] = { value: String(v[k]) }; g.__calc[id](f); return [...out.matchAll(/<b class="num">([^<]*)<\/b>/g)].map(m => { const t = m[1].replace(/[^\d.%-]/g, ''); return parseFloat(t); }); };
  const eq = (n, a, b) => { if (!(Math.abs(a - b) <= 0.011)) bad.push(`${n}: Rasheed ${a}, the calculator ${b}`); };
  for (const [w, y] of [[8000, 6], [5000, 3], [12000, 12], [4000, 1], [7300, 5], [9100, 10]]) for (const r of ['end', 'resign']) { const s = new Date(Date.UTC(2010, 0, 1)), e = new Date(Date.UTC(2010 + y, 0, 1) - 864e5).toISOString().slice(0, 10), c = run('teos', { wage: w, start: s.toISOString().slice(0, 10), end: e, reason: r }), x = X.eos(w, y); eq('eos ' + w + '/' + y + '/' + r, r === 'end' ? x.full : x.res, c[3]); }
  for (const [b, h] of [[8000, 2000], [1000, 200], [60000, 5000]]) for (const f of ['2020-01-01', '2025-01-01']) { const c = run('tgosi', { basic: b, housing: h, other: 0, saudi: '1', first: f }), x = X.gosi(b + h, f > '2024-07', LAB.TODAY); eq('gosi employee', x.emp, c[1]); eq('gosi employer', x.er, c[2]); }
  for (const [t, b, n] of [[6000, 4000, 10], [8000, 8000, 5]]) eq('overtime', X.ot(t, b, n).pay, run('tot', { total: t, basic: b, hours: 8, ot: n })[2]);
  for (const [w, n] of [[9000, 45], [6000, 100], [5000, 120]]) eq('sick', X.sick(w, n).pay, run('tsick', { wage: w, prev: 0, days: n })[3]);
  for (const [w, y, l] of [[9000, 3, 0], [9000, 6, 0], [7000, 0, 5]]) eq('art. 77', X.unfair(w, y, l), run('tnot', { wage: w, years: y, ct: l ? 'fixed' : 'open', left: l, by: 'er' })[1]);
  for (const [a, m] of [[1000, 'ex'], [1150, 'in']]) eq('vat', X.vat(a, m === 'in').v, run('tvat', { amt: a, mode: m })[1]);
  const pr = fs.readFileSync(path.join(W, 'site/pages/pricing.html'), 'utf8').replace(/,/g, ''); LAB.site('ar').AE.PLANS.filter(p => !p.q).forEach(p => { if (!pr.includes(String(p.p))) bad.push('pricing.html has no ' + p.p); });
  return bad;
}
// «which one do you mean?»: right when the answer behind one of the buttons is
async function among(A, x, r) { if (x.raw.ask !== 'which') return false; for (const o of x.raw.opts) { A.reset(); if (grade(await A.ask(o.t || o, o.id), r) === 'right') return true; } return false; }
let chose = 0; const picks = [];
(async () => {
  const wrongSums = sums(); wrongSums.forEach(x => console.log('FAIL ' + x));
  const T0 = Date.now(), made = {}, get = k => made[k] || (made[k] = (() => { const [r, l] = k.split(':'); return r === 'site' ? LAB.site(l) : LAB.app(r, l); })());
  const tot = {}, bad = []; let asked = 0;
  for (const f of BANKS) for (const [sec, rows] of Object.entries(require(f))) for (const [who, q, r, ctx] of rows)
    for (const k of who === 'L' ? (/^[\x20-\x7e]+$/.test(q) ? ['site:en', 'owner:en'] : ['site', 'owner']) : [who]) {
      const A = get(k); A.reset(); let g, x; A.calls && (A.calls.length = 0);
      try { for (const c of arr(ctx)) await A.ask(c); x = await A.ask(q); g = grade(x, r); } catch (e) { g = 'wrong'; x = { text: 'ERROR ' + e.stack.slice(0, 200), go: '' }; }
      if (g !== 'right' && !r.out && await among(A, x, r)) { g = 'right'; chose++; if (V) picks.push(q); }
      asked++; const s = tot[sec] || (tot[sec] = { right: 0, partly: 0, wrong: 0, unanswered: 0 }); s[g]++; if (g !== 'right') bad.push([sec, g, k, (ctx ? ctx.join(' ← ') + ' ← ' : '') + q, x.text.replace(/\s+/g, ' ').slice(0, 170) + ' → ' + (x.go || x.act || '')]);
    }
  // one long talk: every question again, one after the other with nothing reset; an earlier question must never answer a later one
  let talk = 0;
  for (const f of BANKS) for (const rows of Object.values(require(f))) for (const [who, q, r, ctx] of rows) { if (ctx || /^(?:و|طيب|طب|and |what about)/.test(NORM(q))) continue;
    for (const k of who === 'L' ? (/^[\x20-\x7e]+$/.test(q) ? ['site:en', 'owner:en'] : ['site', 'owner']) : [who]) { talk++; let g, x; try { x = await get(k).ask(q); g = grade(x, r); } catch (e) { g = 'wrong'; x = { text: String(e), go: '' }; } if (g !== 'right' && !r.out && await among(get(k), x, r)) g = 'right'; if (g !== 'right') bad.push(['talk', g, k, q, x.text.replace(/\s+/g, ' ').slice(0, 170)]); } }
  // every figure and service the second reader knows, asked by every role: always an answer that can be drawn (a null one once broke the
  // chat until the page was reloaded)
  let roles = 0; const D0 = require('fs').readFileSync(path.join(__dirname, '../../site/kb/rasheed_train.tsv'), 'utf8').split('\n').filter(l => /^(data|svc|price|calc):/.test(l)).map(l => l.split('\t')[1]);
  if (!file) for (const k of ['owner', 'hr', 'fin', 'emp', 'sales', 'asas']) for (const q of D0) { roles++; const A = get(k); A.reset(); try { const x = await A.ask(q); if (!x.raw || !(x.raw.text || x.raw.title || (x.raw.steps || []).length)) throw new Error('empty answer'); A.html(x); } catch (e) { bad.push(['roles', 'wrong', k, q, String(e.message)]); } }
  // --ask: the topic of every question answered right (no earlier turn), added to what the second reader learns from (kb/rasheed_ask.tsv)
  if (process.argv.includes('--ask')) { const wrong = new Set(bad.map(b => b[3])), seen = new Set(), out = [];
    for (const f of BANKS) for (const rows of Object.values(require(f))) for (const [who, q, r, ctx] of rows) { if (ctx || r.no || who === 'emp:en' || wrong.has(q) || seen.has(q)) continue; seen.add(q); const A = get(who === 'L' ? 'site' : who); A.reset(); const x = await A.ask(q), c = x.raw;
      const id = r.out ? 'out' : c.id ? 'fact:' + c.id : c.price ? 'price:all' : /^(wage|years)$/.test(c.ask || '') ? 'calc:eos' : r.go && !x.act && x.go.startsWith('#/') ? 'route:' + x.go.split('?')[0] : ''; if (id) out.push(id + '\t' + q); }
    // a question that is wrong today keeps the topic it had
    const file = path.join(__dirname, '../../site/kb/rasheed_ask.tsv'), had = new Set(out.map(l => l.split('\t')[1])); require('fs').readFileSync(file, 'utf8').split('\n').forEach(l => { const t = l.split('\t')[1]; if (t && !had.has(t)) out.push(l); });
    require('fs').writeFileSync(path.join(__dirname, '../../site/kb/rasheed_ask.tsv'), out.join('\n') + '\n'); console.log('rasheed_ask.tsv: ' + out.length + ' questions'); }
  const sum = { right: 0, partly: 0, wrong: 0, unanswered: 0 }; for (const [s, v] of Object.entries(tot)) { for (const g in v) sum[g] += v[g]; if (V || v.right !== Object.values(v).reduce((a, b) => a + b, 0)) console.log(s.padEnd(16), JSON.stringify(v)); }
  bad.slice(0, V ? 9999 : 25).forEach(b => console.log(b.join(' | ')));
  if (V) picks.forEach(q => console.log('choice: ' + q));
  console.log(`Rasheed: ${asked} questions, right ${sum.right} (${chose} by a choice of topics), partly ${sum.partly}, wrong ${sum.wrong}, unanswered ${sum.unanswered} and ${talk} again in one talk, ${roles} by role (${((Date.now() - T0) / 1000).toFixed(1)} s)`);
  const n = bad.length + wrongSums.length; console.log(n + ' failed'); process.exit(n ? 1 : 0);
})();
