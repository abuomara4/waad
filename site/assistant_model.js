'use strict';
/* node site/assistant_model.js — learns Rasheed's second reader (app/src/assistant_engine.js `topics`) from the phrasings of each topic
   (site/kb/rasheed_train.tsv: topic, question), the tested bank's questions (site/kb/rasheed_ask.tsv) and the topics' own titles and texts,
   and writes its weights to site/kb/rasheed_model.json. Run it after adding phrasings, topics or screens; then python3 site/build.py.
   A topic: fact:<id of kb/rasheed.py FACTS> · route:<screen> · data:, svc:, price:, calc: (a question of DATA in kb/rasheed.py) · out */
const fs = require('fs'), path = require('path'), vm = require('vm'), D = __dirname, TOP = 125;
const read = f => fs.readFileSync(path.join(D, f), 'utf8'), g = {}; vm.createContext(g);
vm.runInContext(read('../app/src/assistant_engine.js') + '\n;globalThis.AE = AE;', g); const { AE } = g;
const a = {}; vm.runInNewContext(read('../app/src/assistant_kb.js') + '\n;this.AKB = AKB; this.AKP = AKP;', a); const w = {}; vm.runInNewContext('var window = this;' + read('assistant-kb.js'), w);
const S = []; for (const f of ['kb/rasheed_train.tsv', 'kb/rasheed_ask.tsv']) read(f).split('\n').forEach(l => { const i = l.indexOf('\t'); if (i > 0) S.push([l.slice(0, i), l.slice(i + 1)]); });
const facts = new Map(); [...a.AKB, ...w.AKB].forEach(d => { if (d.c === 'k') facts.set(d.i, d); });
facts.forEach((d, i) => { S.push(['fact:' + i, d.t[0]], ['fact:' + i, d.t[1]], ['fact:' + i, d.t[0] + ' ' + d.x[0].slice(0, 260)]); });
{ const M = JSON.parse(read('../app/src/assistant_kb.js').match(/\nconst AKM = (.*);\s*$/)[1]); a.AKB.forEach(d => { const id = 'law:' + d.n, t = d.c === 'l' && M.a && M.a[id]; if (t) S.push([id, t[0]], [id, t[1]], [id, t[0] + ' ' + d.tx.slice(0, 260)]); }); }   // an article answered by its own text
const known = new Set(S.map(x => x[0])); a.AKP.forEach(p => { const id = 'route:' + p.r; if (known.has(id)) S.push([id, p.t[0]], [id, p.t[1]], [id, p.t[0] + ' ' + p.d[0] + ' ' + p.b.map(b => b[1]).join(' ')]); });
const gone = S.filter(x => /^fact:/.test(x[0]) && !facts.has(x[0].slice(5))); if (gone.length) { console.error('phrasings of topics that do not exist: ' + [...new Set(gone.map(x => x[0]))].join(', ')); process.exit(1); }
// what is outside is a hundred different things: it is learned as 45 kinds (out, out:1 …), each the questions that share the most words
function split(S) { const O = S.filter(x => x[0] === 'out'), K = 45; if (O.length < K * 3) return S; const F = O.map(x => { const f = [...AE.feats(x[1])].filter(([k]) => /^[ws]/.test(k)); return new Map(f); }), df = new Map(); F.forEach(f => f.forEach((_, k) => df.set(k, (df.get(k) || 0) + 1)));
  const w = k => Math.log(O.length / df.get(k)), unit = m => { let n = 0; m.forEach(v => { n += v * v; }); n = Math.sqrt(n) || 1; const o = new Map(); m.forEach((v, k) => o.set(k, v / n)); return o; }, V = F.map(f => unit(new Map([...f].map(([k, v]) => [k, v * w(k)])))), dot = (a, b) => { let s = 0; a.forEach((v, k) => { const u = b.get(k); if (u) s += u * v; }); return s; };
  let C = V.filter((_, i) => i % Math.floor(O.length / K) === 0).slice(0, K), at = []; for (let r = 0; r < 12; r++) { at = V.map(v => { let b = 0, m = -1; C.forEach((c, j) => { const s = dot(v, c); if (s > m) { m = s; b = j; } }); return b; }); C = C.map((c, j) => { const m = new Map(); V.forEach((v, i) => { if (at[i] === j) v.forEach((x, k) => m.set(k, (m.get(k) || 0) + x)); }); return m.size ? unit(m) : c; }); }
  const id = new Map(O.map((x, i) => [x, 'out:' + at[i]])); return S.concat(O.map(x => [id.get(x), x[1]])); }
function learn(S0) { const S = split(S0);
  const X = S.map(x => AE.feats(x[1])), cls = [...new Set(S.map(x => x[0]))], cd = new Map(); X.forEach((x, i) => x.forEach((_, k) => { let s = cd.get(k); if (!s) cd.set(k, s = new Set()); s.add(S[i][0]); }));
  const idf = k => Math.log((cls.length + 1) / (cd.get(k).size + 0.5)), sum = new Map(cls.map(c => [c, new Map()]));
  X.forEach((x, i) => { let n = 0; x.forEach((v, k) => { n += (v * idf(k)) ** 2; }); n = Math.sqrt(n) || 1; const c = sum.get(S[i][0]); x.forEach((v, k) => c.set(k, (c.get(k) || 0) + v * idf(k) / n)); });
  const c = cls.map(id => { const top = [...sum.get(id)].sort((p, q) => q[1] - p[1]).slice(0, TOP).map(([k, v]) => [k, Math.sqrt(v)]), n = Math.sqrt(top.reduce((s, [, v]) => s + v * v, 0)), by = new Map();
    top.forEach(([k, v]) => { const h = AE.slot(k), x = v / n * idf(k) / 2; if (!(by.get(h) >= x)) by.set(h, x); });   // the question's side carries the plain weight, this side the rarity
    return [id, [...by].map(([h, v]) => AE.B64[h >> 12] + AE.B64[(h >> 6) & 63] + AE.B64[h & 63] + AE.B64[Math.max(1, Math.min(63, Math.round(v * 63)))]).join('')]; });
  return c;
}
module.exports = { S, learn, AE };
if (require.main === module) { const c = learn(S);
  fs.writeFileSync(path.join(D, 'kb/rasheed_model.json'), JSON.stringify({ c })); console.log(`rasheed_model.json: ${c.length} topics from ${S.length} phrasings`); }
