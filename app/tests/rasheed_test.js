'use strict';
/* node app/tests/rasheed_test.js [-v] [bank file] — asks Rasheed every question of the bank (rasheed_bank.js), on the website and in the
   system, and grades the answer: right / partly / wrong / unanswered. Everything must be right. The date is fixed, so the figures that
   change by date (GOSI, Nitaqat) stay comparable. */
const LAB = require('./rasheed_lab.js'), path = require('path');
const V = process.argv.includes('-v'), file = process.argv.slice(2).find(x => !x.startsWith('-')), BANKS = file ? [path.resolve(file)] : ['./rasheed_bank.js', './rasheed_bank2.js', './rasheed_bank3.js', './rasheed_bank4.js'].filter(f => { try { require.resolve(f); return true; } catch (e) { return false; } });
const arr = x => (x == null ? [] : Array.isArray(x) ? x : [x]);
const NORM = LAB.site('ar').AE.norm;
const REFUSE = /(ليست ضمن صلاحيات|ضمن صلاحيات حسابك|within your account|not within)/, OUTSIDE = /(خارج ما اجيب عنه|outside what I cover)/i;
function grade(x, r) {
  const txt = x.text + '\n' + NORM(x.text), n = [];
  const cited = new Set([x.law, ...[...(x.text + ' ' + x.ref).matchAll(/(?:الماد[ةه]|المواد|المادتان|Articles?|Art\.|م)\s*\(?(\d{1,3})(?:[^\d\n]{1,4}(\d{1,3})(?![\d,%]))?/g)].flatMap(m => [+m[1], +m[2]])].filter(Boolean));
  const okA = !r.a || arr(r.a).some(a => cited.has(a)), t = arr(r.t).map(re => re.test(txt)), bad = arr(r.n).some(re => re.test(txt));
  const go = !r.go || arr(r.go).some(g => String(x.go).includes(g) || (x.raw.acts || []).some(b => String(b.act).includes(g)) || String(x.act).includes(g) || (g === '#/requests' && /^req:/.test(x.act))), act = !r.act || r.act.test(x.act);
  if (r.out) return OUTSIDE.test(txt) ? 'right' : x.unsure ? 'unanswered' : 'wrong';
  if (OUTSIDE.test(txt) || x.unsure || /لم أجد إجابة دقيقة|could not find a clear answer/.test(x.text)) return 'unanswered';
  if (r.no) return REFUSE.test(txt) ? 'right' : 'wrong';
  if (r.ask && !(x.raw.opts || []).length) return 'wrong';
  if (!r.ask && x.raw.ask && !(t.length || r.a)) return 'partly';
  if (bad) return 'wrong';
  const all = [okA, go, act, ...t]; if (all.every(Boolean)) return 'right';
  return all.some((v, i) => v && (i > 2 || (i === 0 && r.a) || (i === 1 && r.go) || (i === 2 && r.act))) ? 'partly' : 'wrong';
}
(async () => {
  const T0 = Date.now(), made = {}, get = k => made[k] || (made[k] = (() => { const [r, l] = k.split(':'); return r === 'site' ? LAB.site(l) : LAB.app(r, l); })());
  const tot = {}, bad = []; let asked = 0;
  for (const f of BANKS) for (const [sec, rows] of Object.entries(require(f))) for (const [who, q, r, ctx] of rows)
    for (const k of who === 'L' ? (/^[\x20-\x7e]+$/.test(q) ? ['site:en', 'owner:en'] : ['site', 'owner']) : [who]) {
      const A = get(k); A.reset(); let g, x; A.calls && (A.calls.length = 0);
      try { for (const c of arr(ctx)) await A.ask(c); x = await A.ask(q); g = grade(x, r); } catch (e) { g = 'wrong'; x = { text: 'ERROR ' + e.stack.slice(0, 200), go: '' }; }
      asked++; const s = tot[sec] || (tot[sec] = { right: 0, partly: 0, wrong: 0, unanswered: 0 }); s[g]++; if (g !== 'right') bad.push([sec, g, k, (ctx ? ctx.join(' ← ') + ' ← ' : '') + q, x.text.replace(/\s+/g, ' ').slice(0, 170) + ' → ' + (x.go || x.act || '')]);
    }
  // --ask: the questions answered right, without figures or earlier turns, as the examples he falls back on (site/kb/rasheed_ask.tsv)
  if (process.argv.includes('--ask')) { const wrong = new Set(bad.map(b => b[3])), seen = new Set(), out = [];
    for (const f of BANKS) for (const rows of Object.values(require(f))) for (const [who, q, r, ctx] of rows) { const k = NORM(q); if (ctx || r.ask || r.no || /\d/.test(k) || /:en/.test(who) || q.length > 90 || wrong.has(q) || seen.has(k)) continue; seen.add(k); out.push((r.out ? 'o' : who === 'L' ? 's' : who === 'site' ? 'w' : 'a') + '\t' + q); }
    require('fs').writeFileSync(path.join(__dirname, '../../site/kb/rasheed_ask.tsv'), out.join('\n') + '\n'); console.log('rasheed_ask.tsv: ' + out.length + ' questions'); }
  const sum = { right: 0, partly: 0, wrong: 0, unanswered: 0 }; for (const [s, v] of Object.entries(tot)) { for (const g in v) sum[g] += v[g]; if (V || v.right !== Object.values(v).reduce((a, b) => a + b, 0)) console.log(s.padEnd(16), JSON.stringify(v)); }
  bad.slice(0, V ? 9999 : 25).forEach(b => console.log(b.join(' | ')));
  console.log(`Rasheed: ${asked} questions, right ${sum.right}, partly ${sum.partly}, wrong ${sum.wrong}, unanswered ${sum.unanswered} (${((Date.now() - T0) / 1000).toFixed(1)} s)`);
  console.log(bad.length + ' failed'); process.exit(bad.length ? 1 : 0);
})();
