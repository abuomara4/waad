// G32: texts the database writes round a typed value (sys_texts.js, uT / uN in core.js): Waad's own words are translated, the typed value is
// left as it is; run with real English pairs (app/i18n/en.tsv). node app/tests/systext_test.js
const fs = require('fs'), path = require('path'), vm = require('vm'), R = path.join(__dirname, '..'), rd = f => fs.readFileSync(path.join(R, f), 'utf8');
const core = rd('src/core.js'), a = core.indexOf('const EN_NAMES'), b = core.indexOf('// the names of days and months in the language on the screen');
const EN = {}; rd('i18n/en.tsv').split('\n').forEach(l => { const [k, v] = l.split('\t'); if (v) EN[k] = v; });
const run = (xl, xld) => { const c = { EN, LANG: 'en', XL: xl, XLD: xld, console }; vm.createContext(c); vm.runInContext(rd('src/sys_texts.js') + '\n' + core.slice(a, b) + '\nthis.f = { uT, uN, trTo, learnName, xClean };', c); return s => ({ T: c.f.xClean(c.f.trTo(c.f.uT(s))), N: c.f.xClean(c.f.trTo(c.f.uN(s))), learn: c.f.learnName }); };
let bad = 0; const ok = (c, n) => { if (!c) bad++; console.log((c ? 'PASS ' : 'FAIL ') + n); }, en = run('', {}), AR = /[\u0621-\u064a]/, N = 'سالم باوزير';
for (const [s, want] of [['تسوية مخزون — هيل حب', /^Stock adjustment — هيل حب$/], ['عهدة نقدية — ' + N, /^[A-Z][^\u0621-\u064a]* — سالم باوزير$/], ['مخالصة نهائية · ' + N + ' (1009)', /^[A-Z][^\u0621-\u064a]* · سالم باوزير \(1009\)$/],
  ['فرق مطابقة البنك: رسوم سويفت', /^[A-Za-z][^\u0621-\u064a]*: رسوم سويفت$/], ['استبعاد أصل ثابت — مكيف مركزي 5', /^[A-Z][^\u0621-\u064a]* — مكيف مركزي 5$/], ['بدل سكن مقدم 6 شهر: ' + N, /^[A-Za-z][^\u0621-\u064a]*: سالم باوزير$/]])
  ok(want.test(en(s).N), `memo: ${s} → ${en(s).N}`);
for (const s of ['موظف جديد: ' + N + ' (1009)', 'انتهاء خدمة: ' + N + ' (1009)', 'متأثر بالعطل: ' + N, 'سحب صلاحية في وعد: ' + N, 'من سجل كفاءة المعدات: ' + N]) { const t = en(s).T; ok(t.includes(N) && !AR.test(t.replace(N, '')), `subject: ${s} → ${t}`); }
ok(en('انتظار العامل · خط التجميع').T === 'Waiting for the operator · خط التجميع', 'joined with a dot: ' + en('انتظار العامل · خط التجميع').T);
ok(en('من سجل كفاءة المعدات: 2026-12-23 · 60 دقيقة · صوت غير معتاد').T.endsWith('2026-12-23 · 60 minutes · صوت غير معتاد'), 'parts of a value: ' + en('من سجل كفاءة المعدات: 2026-12-23 · 60 دقيقة · صوت غير معتاد').T);
for (const s of ['اجتماع خاص', '(بدون عنوان)']) ok(!AR.test(en(s).T), `whole: ${s} → ${en(s).T}`);
for (const s of ['الموافقة على فتح فرع الدمام', 'صرف رواتب الموظفين المتأخرة هذا الشهر', 'من المدير إلى الفريق', 'زيادة قواعد', 'م3', 'اعتماد ميزانية 2027 بمبلغ 30 مليون ريال']) ok(en(s).T === s && (s === 'م3' || AR.test(en(s).N)), `typed: ${s} → ${en(s).T}`);
// every template of the database: nothing of Waad's own words is Arabic on the English screen, and the value inside is not touched
const T = vm.runInNewContext(rd('src/sys_texts.js') + ';SYS_TEXTS'), left = [];
for (const p of T) { const s = p.map((x, i) => x + (i < p.length - 1 ? (/[\u0621-\u064a]\s$/.test(p[0]) || i ? 'Q-7' : 'ققق ككك') : '')).join(''), t = en(s).T; if (AR.test(t.replace('ققق ككك', '')) || (s.includes('ققق') && !t.includes('ققق ككك'))) left.push(s + ' → ' + t); }
ok(!left.length, `templates: ${T.length} texts of the database read in English round a typed value ${left.slice(0, 6).join(' | ')}`);
// a name with its own form in the reader's language keeps it; without one, the English name its owner gave; without that, as typed
const ur = run('ur', { ur: { 'محمد علي': 'محمد علی' } }); ur('x').learn('محمد علي', 'Mohammed Ali'); ur('x').learn('هيل حب', 'Cardamom');
ok(ur('محمد علي').T === 'محمد علی' && ur('هيل حب').T === 'Cardamom' && ur(N).T === N, 'names in Urdu: its own form, else the owner\'s English name, else as typed');
console.log(bad + ' failed'); process.exit(bad ? 1 : 0);
