// node app/tests/sections_test.js — a screen that opens with «may this person use sales / stock / purchasing / projects / entries?»
// belongs to that section in MOD_ROUTES: otherwise a plan without the section shows its menu entry, and the owner reads «غير مصرح» inside (found 2027-01-02).
const fs = require('fs'), path = require('path'), R = path.join(__dirname, '..', 'src') + '/', c = fs.readFileSync(R + 'core.js', 'utf8');
const i = c.indexOf('const MOD_ROUTES'), MR = eval('(' + c.slice(c.indexOf('{', i), c.indexOf('};', i) + 1) + ')'), CAP = { purch: 'purch', stock: 'stock', sales: 'sales', je: 'finance', proj: 'proj' }, bad = []; let seen = 0;
for (const f of fs.readdirSync(R).filter(x => x.endsWith('.js'))) for (const m of fs.readFileSync(R + f, 'utf8').matchAll(/VIEWS\['#\/([a-z0-9]+)'\]\s*=\s*([\s\S]{0,420})/g)) {
  const g = m[2].split("VIEWS['")[0].match(/^[^;]*?if \(!can\('([a-z_]+)'\)\)\s*(\{|return)/); if (!g || !CAP[g[1]] || m[1] === 'parties') continue; seen++;
  if (!MR[CAP[g[1]]].includes(m[1]) && !Object.values(MR).some(a => a.includes(m[1]))) bad.push(m[1] + ' (' + f + ') → ' + CAP[g[1]]); }
console.log(seen > 60 && !bad.length ? `PASS ${seen} screens that ask for a section's permission are in the section list` : 'FAIL ' + seen + ' ' + bad.join(', ')); process.exitCode = bad.length || seen <= 60 ? 1 : 0;
// … and every entry the menu lists under sales, purchasing, stock or projects belongs to a section
const a = c.indexOf('function navItems') > 0 ? c.indexOf('function navItems') : c.indexOf('navItems ='), nav = c.slice(a, a + 60000), all = new Set(Object.values(MR).flat()), loose = new Set(); let n = 0;
for (const s of nav.split(/(?=\bg\((?:'|tierOn))/)) { const t = (s.match(/^g\('([^']+)'\)/) || [])[1]; if (!['المبيعات', 'المشتريات', 'المخزون', 'المشاريع', 'خدمة العملاء', 'التصنيع'].includes(t)) continue;
  for (const m of s.matchAll(/h: '#\/([a-z0-9]+)/g)) { n++; if (!all.has(m[1]) && !['parties', 'forms', 'breakdowns'].includes(m[1])   /* any worker reports a breakdown: its menu entry asks for the stock section itself */) loose.add(t + ': ' + m[1]); } }
console.log(n > 60 && !loose.size ? `PASS ${n} menu entries of sales, purchasing, stock and projects belong to a section` : 'FAIL ' + n + ' ' + [...loose].join(', ')); if (loose.size || n <= 60) process.exitCode = 1;
// … and a screen that was tied to a section for the plan only keeps its own rule on who opens it: the verifier of a service, a technician (the release test of 2027-01-02)
const po = (c.match(/const PLAN_ONLY = new Set\(\[([^\]]+)\]/) || [])[1] || '', pin = ['servcerts', 'fieldjobs', 'webchat', 'purchappr', 'kitchen', 'rentals'].filter(x => !po.includes("'" + x + "'")), inFn = /function routeDenied\(path\) \{\s*if \(PLAN_ONLY\.has/.test(c);
console.log(!pin.length && inFn ? 'PASS an employee with a job on such a screen is not shut out by the section' : 'FAIL plan-only screens ' + pin.join(', ')); if (pin.length || !inFn) process.exitCode = 1;
