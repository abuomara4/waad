// node app/tests/fix69_test.js — 0369: one Arabic search, the employee form's checks, the forms' words, a text translated once (must say 0 failed)
const fs = require('fs'), path = require('path'), src = f => fs.readFileSync(path.join(__dirname, '../src/' + f), 'utf8');
const { arKey, arWords, arHit } = require('../src/arkey.js'), SFX = require('../src/salesfixpure.js'), I = require('../src/imp66pure.js'), F = require('../src/forms_lib.js');
let pass = 0, fail = 0; const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };
// ---------- search (the database's twin has the same pairs: 10_test_all.sql, 0369)
for (const [t, q] of [['أروى بنت إبراهيم التلالي', 'اروى التلالي'], ['إياد', 'اياد'], ['هيفاء محمد التلالي', 'التلالي هيفاء'], ['فاطمة', 'فاطمه'], ['مصطفى', 'مصطفي'], ['عبد الرحمن', 'عبدالرحمن'], ['عبدالله', 'عبد الله'], ['مُحَمَّد', 'محمد'], ['محـــمد', 'محمد'], ['طلب 1025', '١٠٢٥'], ['Ahmed', 'AHMED'], ['أي شيء', '  '], ['100% قطن', '100%']])
  ok(arHit(t, q), 'search finds: ' + q + ' in ' + t, arKey(t));
ok(!arHit('1000 قطن', '100%') && !arHit('سعد', 'سعيد') && !arHit('هيفاء محمد', 'هيفاء التلالي'), 'search: every word is needed');
ok(arHit(['1104', null, 'أروى'], 'اروي 1104') && arWords(' ').length === 0, 'search over several fields');
ok(SFX.findMatch([{ v: 1, t: 'عبد العزيز ۱۲' }, { v: 2, t: 'سالم' }], 'عبدالعزيز 12').length === 1, 'the pickers use the same');
{ const L = Array.from({ length: 50000 }, (_, i) => arKey('مؤسسة الأمل رقم ' + i)), t0 = Date.now(), w = arWords('الامل 49999'); const n = L.filter(k => w.every(x => k.includes(x))).length; ok(n === 1 && Date.now() - t0 < 400, 'fast on 50,000 names', Date.now() - t0); }
// ---------- the employee form (A10)
const staff = [{ emp_no: '7', full_name: 'زميل', national_id: '1000000008', iban: 'SA0380000000608010167519', hire_date: '2024-01-01' }], P = (r, o) => I.person(Object.assign({ emp_no: '9', full_name: 'أنا', hire_date: '2025-01-01' }, r), staff, o);
ok(P({ national_id: '1000000008' }).errs.some(e => /رقم الهوية نفسه لموظف آخر/.test(e) && /زميل/.test(e)), 'form: the ID of a colleague stops and names him', P({ national_id: '1000000008' }));
ok(P({ iban: 'SA' + '0'.repeat(22) }).errs.length === 1 && P({ iban: 'SA0380000000608010167518' }).warns.length === 1 && P({ iban: 'SA0380000000608010167518' }).errs.length === 0, 'form: an IBAN of zeros stops, wrong check digits are asked');
ok(P({ iban: 'SA0380000000608010167519' }).warns.some(w => /الآيبان نفسه/.test(w)), 'form: one IBAN for two people is asked');
ok(P({ phone: '12345' }).errs.length === 1 && P({ email: 'abc' }).errs.length === 1 && P({ national_id: '1000000009' }).warns.length === 1, 'form: mobile, e-mail, ID check digit');
ok(P({ phone: '12345', email: 'abc' }, { phone: '12345', email: 'abc' }).errs.length === 0, 'form: an old value left alone does not block another change');
ok(P({ phone: '0500000001', email: 'a@b.sa', national_id: '1000000016' }).errs.length === 0, 'form: right values pass');
// ---------- forms: for a woman, and the currency once
const lib = Object.fromEntries(F.FORM_LIB.map(x => [x.k, x]));
ok(Object.entries(F.FORM_FEM).every(([k, l]) => lib[k] && l.every(([a]) => lib[k].ar.includes(a))), 'forms: every phrase for a woman stands in its form');
ok(/تعمل لديها/.test(F.formFem('salary_certificate', lib.salary_certificate.ar)) && !/ يعمل | له هذ|طلبه(?![ء-ي])/.test(F.formFem('experience_certificate', lib.experience_certificate.ar)), 'forms: «تعمل لديها»');
{ const M = /(^|[\s،.])(يعمل لد|يطلب \{e|يُفيد \{e|وراتبه(?![ء-ي])|راتبه |طلبه(?![ء-ي])|له هذه|الموظف \{e|الموظف: \{e|استلم \{e|أعاد \{e|يُكلف \{e|يُكلّف \{e|وله |ويلتزم|ويتعهّد)/; const bad = F.FORM_LIB.filter(x => x.subject === 'employee' && M.test(F.formFem(x.k, x.ar))).map(x => x.k); ok(!bad.length, 'forms: none still speaks of a man', bad); }
{ const bad = F.FORM_LIB.filter(x => /\{e\.(basic|housing|transport|gross)\}( ريال|)/.test(F.formCur(x.ar)) && /ريال/.test(F.formCur(x.ar).split('\n\n').find(p => /\{e\.(basic|gross)\}/.test(p)) || '')).map(x => x.k); ok(!bad.length && F.formCur('الإجمالي {e.gross}') === 'الإجمالي {e.gross}', 'forms: the riyal is said once', bad); }
// ---------- a text is translated once, and a sentence with numbers whole
const c = src('core.js'), a = c.indexOf('const XLS = {'), b = c.indexOf('const TR_ATTRS'), body = c.slice(a, b).replace("let XL = (() => { const x = LS.get('waad.xl'); return LANG === 'en' && XLS[x] ? x : ''; })();", 'let XL = "ur";');
const D = {}; { let cur = null; for (const l of src('i18n_xl.js').split('\n')) { const m = /(?:^const XLD = \{|^)"(ur|hi|tl|bn|zh)":\{/.exec(l); if (m) { cur = D[m[1]] = {}; } if (cur) { const r = /^(?:.*?":\{)?("(?:[^"\\]|\\.)*"):("(?:[^"\\]|\\.)*")/.exec(l); if (r) cur[JSON.parse(r[1])] = JSON.parse(r[2]); } } }
const EN = Object.fromEntries(fs.readFileSync(path.join(__dirname, '../i18n/en.tsv'), 'utf8').split('\n').filter(Boolean).map(l => l.split('\t')));
const T = new Function('LANG', 'EN', 'XLD', 'needChunk', body + '\nreturn { tr, xT, xClean, set: x => { XL = x; } };')('en', EN, D, () => Promise.resolve());
const twice = Object.keys(D.ur).filter(k => /^[ء-ي ]+$/.test(k) && D.ur[D.ur[k]] != null && D.ur[D.ur[k]] !== D.ur[k]);
ok(twice.length > 20, 'there are such words (' + twice.length + ')');
{ const bad = twice.filter(k => T.xClean(T.tr(T.tr(k))) !== T.xClean(T.tr(k)) || T.xClean(T.tr(T.tr(k))) !== D.ur[k]); ok(!bad.length, 'Urdu: translated once: ' + T.xClean(T.tr(T.tr('المبلغ'))), bad.slice(0, 5)); }
ok(T.xClean(T.tr(T.tr('المبلغ') + ': ' + 'النوع')) === D.ur['المبلغ'] + ': ' + D.ur['النوع'], 'Urdu: a new word beside a translated one is still translated');
const R = '3 أيام تؤخذ خلال 7 أيام من تاريخ الولادة، م113';
for (const l of ['ur', 'hi', 'tl', 'bn', 'zh']) { T.set(l); const w = T.xClean(T.tr(R)); ok(w === D[l]['{1} أيام تؤخذ خلال {2} أيام من تاريخ الولادة، م{3}'].replace('{1}', 3).replace('{2}', 7).replace('{3}', 113) && T.xClean(T.tr(T.tr(R))) === w, l + ': the birth leave as one sentence', w);
  const res = (src('hr.js').match(/حسب المادة 79 مكرر:[^<]*/) || [''])[0], y = T.xClean(T.tr(res)); ok(res && !/[{}]/.test(y) && /79/.test(y) && /30/.test(y) && /7/.test(y) && y !== res && !/[أإ]/.test(y), l + ': the resignation text as one sentence', y); }
{ // every sentence of the dictionary with numbers still stands in the code
  const code = fs.readdirSync(path.join(__dirname, '../src')).filter(f => !/i18n|assistant/.test(f)).map(f => src(f)).join('\n'), miss = Object.keys(D.ur).filter(k => /\{\d\}/.test(k)).filter(k => { const parts = k.split(/\{\d\}/).map(x => x.trim()).filter(x => x.length > 3); return !parts.every(p => code.includes(p)); });
  ok(!miss.length, 'the sentences with numbers are those on the screens', miss); }
{ // the calculators (#/tools) in the workers' languages: every Arabic half of the markup, and what the HR calculators write; the unknown stays English, never Arabic
  const h = fs.readFileSync(path.join(__dirname, '../../site/pages/tools.html'), 'utf8'), pairs = [...h.matchAll(/<span class="ar">([^<]*)<\/span><span class="en">/g)].map(m => m[1].trim()), js = [...h.matchAll(/(?:row|WX)\('((?:[^'\\]|\\.)*)', '((?:[^'\\]|\\.)*)'/g)];
  for (const l of ['ur', 'hi', 'tl', 'bn', 'zh']) { T.set(l); const miss = pairs.filter(k => !D[l][k]); ok(pairs.length > 200 && !miss.length, l + ': every note and label of the calculators', miss);
    const ar = js.filter(([, a, e]) => { const w = T.xClean(T.xT(a, e)); return w === a || /[أإ]/.test(w); }).map(m => m[1]); ok(!ar.length, l + ': no Arabic left where the calculators write', ar.slice(0, 4)); } }
T.set(''); ok(T.tr('المبلغ') === EN['المبلغ'] && !T.tr(R).includes('\u2060') && /within 7 days/.test(T.tr(R)), 'English: no marks, whole sentences too', T.tr(R));
// ---------- the punches of devices in calls the server finishes
{ const P = Array.from({ length: 40 }, (_, i) => ({ no: i, at: Array(i === 3 ? 1500 : 70).fill('x') })), c = I.punchCalls(P); ok(c.flat().length === 40 && c.every(x => x.length === 1 || x.reduce((a, p) => a + p.at.length, 0) <= 1000) && c.length === 5, 'file: about 1,000 punches a call, nobody cut in two', c.map(x => x.length)); }
{ // the bridge itself, as it is downloaded: a server that gives up above 300 punches, one that refuses, and a second device behind it
  const x = src('payx.js'), a = x.indexOf('const pxBridge ='), t = x.slice(a, x.indexOf('`;', a) + 2), py = new Function('CFG', t + '\nreturn pxBridge;')({ url: 'http://x', key: 'k' })({ A: 't', B: 't' }, 8090).split('class WaadBridgeHandler')[0];
  const dir = fs.mkdtempSync(path.join(require('os').tmpdir(), 'brg')), f = path.join(dir, 'b.py');
  fs.writeFileSync(f, py + `
import io
log = []; mode = {'max': 300}
def send(sn, rows):
    log.append((sn, len(rows)))
    if sn == 'B': raise urllib.error.HTTPError('u', 403, 'no', None, io.BytesIO(b'{"code":"42501"}'))
    if len(rows) > mode['max']: raise urllib.error.HTTPError('u', 500, 'x', None, io.BytesIO(b'{"code":"57014"}'))
    done.extend(rows)
done = []
save([{'sn': 'B', 'rows': [1, 2]}, {'sn': 'A', 'rows': list(range(2000))}]); flush()
one = (sorted(done) == list(range(2000)), [i['sn'] for i in load()], len([1 for s, n in log if s == 'B']), max(n for s, n in log if s == 'A' and n <= 300))
log.clear(); done.clear(); mode['max'] = 0; save([{'sn': 'A', 'rows': list(range(2000))}]); flush(); n1 = len(log); left = sum(len(i['rows']) for i in load())
mode['max'] = 300; flush()
print(json.dumps([one, n1, left, sorted(done) == list(range(2000)), load()]))
`); const r = require('child_process').spawnSync('python3', [f], { encoding: 'utf8' }), o = r.status === 0 ? JSON.parse(r.stdout.trim().split('\n').pop()) : r.stderr;
  ok(o[0] && o[0][0] === true && o[0][1].join() === 'B' && o[0][2] === 1, 'bridge: a batch that is too slow is cut until it goes; a refused one is not cut and holds nobody up', o);
  ok(o[1] <= 8 && o[2] === 2000 && o[3] === true && o[4].length === 0, 'bridge: a server that never answers is tried a few times, everything is kept and goes later', o); fs.rmSync(dir, { recursive: true }); }
console.log(pass + ' passed, ' + fail + ' failed'); process.exit(fail ? 1 : 0);
