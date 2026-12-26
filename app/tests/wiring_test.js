// 0371: what is written in one place and used in another must meet. node app/tests/wiring_test.js
//  1. a class or an id that the code looks for ($('.mb', d), closest('.x')) is written somewhere: three buttons of the IT desk were put into
//     a part no dialog has, and never appeared
//  2. one address opens one screen: #/bookings was given to two, and the second could never be opened
//  3. a list of people or records in a form carries the saved value (none / opt), and a menu link has a screen
const fs = require('fs'), path = require('path'), SRC = path.join(__dirname, '..', 'src');
let bad = 0; const ok = (c, n) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) bad++; };
const files = fs.readdirSync(SRC).filter(f => f.endsWith('.js') && !/i18n|_kb|_xl|help_lib|guide_lib/.test(f)), src = {}; files.forEach(f => { src[f] = fs.readFileSync(path.join(SRC, f), 'utf8'); });
const build = fs.readFileSync(path.join(__dirname, '..', 'build.py'), 'utf8'), all = Object.values(src).concat(build);
const SEL = /(?:\$\$?|querySelector(?:All)?|closest|matches)\(\s*(?:'([^'\n]+)'|"([^"\n]+)"|`([^`\n]+)`)/g;
const use = new Map(), words = new Set(), cls = new Set();
// of an expression inside a class only its quoted words count, not the names of its variables («${mb}» writes no class mb)
const lit = t => t.replace(/\$\{((?:[^{}]|\{[^{}]*\})*)\}/g, (x, e) => ' ' + (e.match(/'[^']*'|"[^"]*"|`[^`]*`/g) || []).join(' ') + ' ').replace(/\$\{[^]*$/, ' ');
const add = (t, re, to) => { for (const m of t.matchAll(re)) lit(m[1] || '').split(/[^\w-]+/).forEach(w => w && to.add(w)); };
for (const [f, s] of Object.entries(src)) {
  for (const m of s.matchAll(SEL)) {
    const q = (m[1] || m[2] || m[3]).replace(/\$\{[^}]*\}/g, '').replace(/\[[^\]]*\]/g, ''), line = s.slice(0, m.index).split('\n').length;
    for (const x of q.matchAll(/([.#])([A-Za-z_][\w-]*)/g)) { const k = x[1] + x[2]; if (!use.has(k)) use.set(k, f + ':' + line); }
  }
  (s.replace(SEL, ' ').match(/[\w-]+/g) || []).forEach(w => words.add(w));
}
(build.match(/[\w-]+/g) || []).forEach(w => words.add(w));
for (const s of all) { add(s, /class=\\?["']((?:\$\{(?:[^{}]|\{[^{}]*\})*\}|[^"'])*)/g, cls); for (const m of s.matchAll(/(?:className\s*\+?=|classList\.\w+\(|setAttribute\(.class.,)([^;\n]{0,200})/g)) (m[1].match(/'[^']*'|"[^"]*"|`[^`]*`/g) || []).forEach(q => lit(q).split(/[^\w-]+/).forEach(w => w && cls.add(w))); }
// written by a helper from its argument (field(…, 'en-only'), the calculators' two languages from the website)
const HELPED = new Set(['.ar', '.en-only', '.faq', '#ainst', '#apox', '#lgox', '#trox', '#skx']);
const lost = [...use].filter(([k]) => !HELPED.has(k) && (k[0] === '.' ? !cls.has(k.slice(1)) : !words.has(k.slice(1)))).map(x => x.join(' '));
ok(use.size > 1500 && !lost.length, `selectors: every class and id looked for is written somewhere (${use.size}) ${lost.slice(0, 8).join(', ')}`);
const seen = {}, two = [];
for (const [f, s] of Object.entries(src)) for (const m of s.matchAll(/^[^\S\n]*VIEWS\['(#\/[\w/]+)'\]\s*=(?!=)/gm)) {
  const before = s.slice(Math.max(0, m.index - 200), m.index);
  if (before.includes(`base = VIEWS['${m[1]}']`)) continue;   // a later file that wraps the screen and calls it
  if (seen[m[1]]) two.push(`${m[1]} (${seen[m[1]]}, ${f})`); else seen[m[1]] = f;
}
ok(Object.keys(seen).length > 400 && !two.length, `routes: one address, one screen (${Object.keys(seen).length}) ${two.join(', ')}`);
const core = src['core.js'], menu = [...new Set(Object.values(src).flatMap(s => [...s.matchAll(/\{ h: '(#\/[\w]+)[^']*', t: '/g)].map(m => m[1])))], dead = menu.filter(h => !seen[h] && !core.includes(`'${h}': `) && !['#/orders', '#/purchases'].includes(h));   // those two are given their screen by a shared list function
ok(menu.length > 200 && !dead.length, `menu: every link has its screen (${menu.length}) ${dead.join(', ')}`);
const bare = [];
for (const f of ['it.js', 'it_more.js', 'legalx.js', 'legal2.js', 'gov.js', 'gov7.js', 'gov27.js', 'grc.js', 'grc7.js', 'grc8.js', 'projects.js', 'projects2.js', 'pmo.js', 'proj8.js', 'pl22.js', 'cs.js'])
  for (const m of src[f].matchAll(/<option value="">—<\/option>\$\{[^`]{0,120}?opt\((\w+)\.(?:id|user_id), (?:[^()]|\([^()]*\))*?, ([^()'"]+)\)\)/g)) bare.push(f + ':' + src[f].slice(0, m.index).split('\n').length);
ok(!bare.length, 'forms: the lists of the teams that do not read everybody keep a saved value they cannot show ' + bare.slice(0, 6).join(', '));
console.log(bad + ' failed'); process.exit(bad ? 1 : 0);
