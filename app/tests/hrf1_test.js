// node app/tests/hrf1_test.js — 0337 the HR menu's sub-sections, the team's absences now, the PKCE pieces (must say 0 failed)
const H = require('../src/hrf1pure.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };

ok(H.subOf('#/payroll') === 'الرواتب والتأمينات' && H.subOf('#/paygroups/x') === 'الرواتب والتأمينات', 'subOf: payroll screens');
ok(H.subOf('#/okrs?v=team') === 'الأداء والتدريب والمواهب', 'subOf: the query part is ignored');
ok(H.subOf('#/att') === 'الحضور والورديات والإجازات' && H.subOf('#/attfaces') === 'الحضور والورديات والإجازات', 'subOf: attendance and the photo check');
ok(H.subOf('#/nosuch') === H.OTHER && H.subOf('') === H.OTHER, 'subOf: an unknown screen goes under «أخرى»');
const all = H.SUBS.flatMap(s => s[1]);
ok(all.length === new Set(all).size, 'SUBS: every screen in one sub-section only', all.filter((k, i) => all.indexOf(k) !== i));

const few = [{ h: '#/payroll', t: 'a' }, { h: '#/eos', t: 'b' }];
ok(H.split(few) === null, 'split: a short group stays flat');
const many = ['#/hrdash', '#/employees', '#/att', '#/payroll', '#/eos', '#/recruit', '#/reviews', '#/nitaqat', '#/safety', '#/x1', '#/docs', '#/roster', '#/loans', '#/offers', '#/training', '#/payroll']
  .map((h, i) => ({ h, t: 't' + i }));
const sp = H.split(many);
ok(sp && sp.map(s => s.sub).join('|') === H.SUBS.map(s => s[0]).concat([H.OTHER]).join('|'), 'split: the sub-sections in the list order, «أخرى» last', sp && sp.map(s => s.sub));
ok(sp.reduce((a, s) => a + s.items.length, 0) === 15, 'split: each link once (a repeated screen is shown once)');
ok(sp[0].items[0].h === '#/hrdash' && sp[3].items.map(i => i.h).join() === '#/payroll,#/loans', 'split: links keep their order inside a sub-section', sp[3].items);
ok(H.split(many.slice(0, 14)) === null && H.split(many.slice(0, 15)) !== null, 'split: from 15 links up');

const team = [{ id: 1, st: 'none', shift_start: '08:00:00' }, { id: 2, st: 'none', shift_start: '09:00' }, { id: 3, st: 'in', shift_start: '07:00' }, { id: 4, st: 'none', shift_start: null }, { id: 5, st: 'leave', shift_start: '07:00' }];
ok(H.absentNow(team, '09:15').map(r => r.id).join() === '1', 'absentNow: only who has not punched 30 minutes after the shift began');
ok(H.absentNow(team, '09:31').map(r => r.id).join() === '1,2', 'absentNow: the later shift joins once its grace is over');
ok(H.absentNow(team, 'bad').length === 0 && H.absentNow(null, '10:00').length === 0, 'absentNow: nothing on bad input');

const v = H.pkce(Array.from({ length: 64 }, (_, i) => i * 7));
ok(v.length === 64 && /^[A-Za-z0-9._~-]+$/.test(v), 'pkce: a 64-character verifier from the allowed alphabet', v);
ok(H.b64url([251, 255, 191]) === '-_-_' && H.b64url([0]) === 'AA', 'b64url: URL-safe, no padding');

console.log(pass + ' passed, ' + fail + ' failed');
if (fail) process.exit(1);
