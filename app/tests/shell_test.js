// node app/tests/shell_test.js — inside the phone apps: where a link goes, file names, links that open the app (app/src/shell.js)
const A = require('assert'), fs = require('fs'), path = require('path'), vm = require('vm'); let n = 0; const ok = (c, m) => { A.ok(c, m); n++; };
const src = fs.readFileSync(path.join(__dirname, '../src/shell.js'), 'utf8'), ctx = { URL, URLSearchParams, Blob, atob, escape, unescape, Uint8Array };
vm.runInNewContext(src + '\nthis.X = { shellPlan, shellName, shellDeep, shellDataBlob, shellNative };', ctx); const X = ctx.X;
const page = 'https://waad.example/site/app/?src=app', P = (h, download) => X.shellPlan(h, { page, download });
ok(!X.shellNative(), 'a browser is not the app: nothing is changed');
ok(P('blob:https://waad.example/1', true) === 'file' && P('blob:https://waad.example/1') === 'show' && P('data:image/png;base64,AA==', true) === 'file', 'files the page made: saved or shown');
ok(P('#/home') === 'in' && P('https://waad.example/site/app/?src=app#/x') === 'in' && P('https://waad.example/site/app/index.html#/x') === 'outside', 'screens stay in');
ok(P('../privacy.html') === 'outside' && P('https://waad.example/site/admin/') === 'outside', 'the website and the admin site go to the browser');
ok(P('https://wa.me/966500000000') === '' && P('tel:920000000') === '' && P('mailto:a@b.co') === '' && P('https://waad.example.evil.test/site/app/') === '' && P('http://') === '', 'the rest is the app\'s own business');
ok(P('files/x.xlsx', true) === 'file', 'a file on our own host is saved');
ok(X.shellName('رواتب/2026:12', 'application/pdf') === 'رواتب-2026-12.pdf' && X.shellName('a.xlsx', 'application/pdf') === 'a.xlsx' && X.shellName('', 'text/csv;charset=utf-8') === 'waad.csv', 'names');
ok(X.shellName('../../etc/passwd') === '-..-etc-passwd' && !/[\\/]/.test(X.shellName('..\\..\\x')) && X.shellName('...') === 'waad' && X.shellName('a\u202Efdp.exe') === 'afdp.exe', 'no path and no hidden direction marks in a name');
ok(X.shellName('ا'.repeat(200) + '.pdf').length === 84, 'a long name keeps its ending');
const D = u => X.shellDeep(u, page, 'sa.waad.app');
ok(D('sa.waad.app://open#/requests').hash === '#/requests' && D('https://waad.example/site/app/#/approvals').hash === '#/approvals', 'a link opens its screen');
ok(D('https://waad.example/site/app/?c=1fb695').search === '?src=app&c=1FB695' && D('https://waad.example/site/app/?c=<b>') === null, 'a company code in a link');
ok(D('sa.waad.app://open#access_token=x&type=recovery') === null && D('sa.waad.app://open#/x"><img>') === null, 'never a sign-in token or anything but a screen');
for (const k of ['access_token', 'refresh_token', 'error', 'error_code', 'type', 'code']) ok(D('sa.waad.app://open#/x&' + k + '=A.B.C&refresh_token=R') === null && D('sa.waad.app://open#/x?' + k + '=A') === null, 'nor a token behind a route: ' + k);
ok(D('sa.waad.app://open#/kiosk/' + 'ab12'.repeat(10)) === null && D('sa.waad.app://open#/requests?t=1&x=2') === null && D('sa.waad.app://open#/requests?t=1').hash === '#/requests', 'a route only: no private link, no query');
const R = 'https://waad.example/site/app/#access_token=A&refresh_token=R&type=recovery'; ok(D(R).outside === R && !D(R).hash, 'a password e-mail that lands in the app goes on to the browser');
ok(D('https://evil.test/site/app/#/home') === null && D('https://waad.example/site/#/home') === null && D('javascript:alert(1)') === null && D('') === null, 'nor another page');
// «حذف حسابي»: every place the database counts has its words and a page that exists, and the other way round (0363)
const SRC = path.join(__dirname, '../src'), ad = fs.readFileSync(path.join(SRC, 'acctdel.js'), 'utf8'), sq = fs.readFileSync(path.join(__dirname, '../../supabase/migrations/0363_account_deletion.sql'), 'utf8'), AU = vm.runInNewContext('(' + ad.match(/const AD_USES = (\{[\s\S]*?\});/)[1] + ')');
const fn = sq.slice(sq.indexOf('function public.account_uses('), sq.indexOf(') x(k, n)')), kq = [...fn.matchAll(/^    \('(\w+)', \(select/gm)].map(m => m[1]).concat('ai');   // 'ai' was added by 0377
ok(kq.length > 25 && kq.slice().sort().join() === Object.keys(AU).sort().join(), 'the same places in the database and on the screen: ' + kq);
const all = fs.readdirSync(SRC).filter(f => f.endsWith('.js')).map(f => fs.readFileSync(path.join(SRC, f), 'utf8')).join('\n');
for (const [k, [t, h]] of Object.entries(AU)) ok(t && all.includes("VIEWS['" + h.split('?')[0].split('/').slice(0, 2).join('/') + "']"), k + ' opens a page that exists: ' + h);
for (const f of ['core.js', 'extras8.js', 'lawfirm.js']) ok(/id="adb"/.test(fs.readFileSync(path.join(SRC, f), 'utf8')), 'the way to delete an account is in ' + f); ok(/function pendingView\(\)[\s\S]{0,1900}accountDeleteBox\(S\.cid\)/.test(all), 'and on the page of a company that waits for approval');
(async () => { const b = X.shellDataBlob('data:text/csv;charset=utf-8;base64,' + Buffer.from('اسم').toString('base64')); ok(await b.text() === 'اسم' && /^text\/csv/.test(b.type), 'data address to file');
  ok(await X.shellDataBlob('data:text/plain,%D8%A7').text() === 'ا', 'and one that is not base64'); console.log('shell: ' + n + ' passed'); })().catch(e => { console.error(e); process.exit(1); });
