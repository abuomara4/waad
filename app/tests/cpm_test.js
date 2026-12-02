// node app/tests/cpm_test.js — the critical path worked out by hand (must say 0 failed)
const CPM = require('../src/cpm.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };

// A(3) → B(2) → D(4); A → C(5) → D; E(1) alone.  Paths: A-B-D = 9, A-C-D = 12 → critical A, C, D; total 12.
// B: es 3, ef 5, lf = ls(D) = 8, ls 6, slack 3.  E: es 0, ef 1, lf 12, ls 11, slack 11.
const T = [{ id: 'A', dur: 3 }, { id: 'B', dur: 2, deps: ['A'] }, { id: 'C', dur: 5, deps: ['A'] }, { id: 'D', dur: 4, deps: ['B', 'C'] }, { id: 'E', dur: 1 }];
const r = CPM.run(T);
ok(r.total === 12, 'project length = the longest path (3 + 5 + 4)', r.total);
ok(JSON.stringify(r.critical.slice().sort()) === '["A","C","D"]', 'critical tasks have no slack', r.critical);
ok(r.es.D === 8 && r.ef.D === 12, 'D starts when the later of B and C finishes', [r.es.D, r.ef.D]);
ok(r.slack.B === 3 && r.ls.B === 6 && r.lf.B === 8, 'B may slip 3 days without delaying the project', [r.slack.B, r.ls.B, r.lf.B]);
ok(r.slack.E === 11 && r.lf.E === 12, 'an unlinked task can finish as late as the project end', [r.slack.E, r.lf.E]);
ok(r.order.indexOf('A') < r.order.indexOf('B') && r.order.indexOf('C') < r.order.indexOf('D'), 'tasks are ordered after what they depend on');

// dates: start 2026-12-06; A days 0–2 (6–8 Dec), C 3–7 (9–13 Dec), D 8–11 (14–17 Dec)
const d = CPM.dates(r, '2026-12-06', T);
ok(d.A.start === '2026-12-06' && d.A.end === '2026-12-08', 'A runs 6–8 Dec', d.A);
ok(d.C.start === '2026-12-09' && d.C.end === '2026-12-13', 'C runs 9–13 Dec', d.C);
ok(d.D.start === '2026-12-14' && d.D.end === '2026-12-17', 'D runs 14–17 Dec', d.D);
ok(d.B.late_start === '2026-12-12', 'B may start as late as 12 Dec', d.B);
ok(CPM.addD('2026-12-31', 1) === '2027-01-01' && CPM.addD('2028-02-28', 1) === '2028-02-29', 'date arithmetic crosses years and leap days');

// a zero-day milestone task and a link to a missing task
const r2 = CPM.run([{ id: 'X', dur: 2 }, { id: 'M', dur: 0, deps: ['X', 'ghost'] }, { id: 'Y', dur: 3, deps: ['M'] }]);
ok(r2.total === 5 && r2.es.M === 2 && r2.ef.M === 2 && r2.critical.length === 3, 'a zero-day milestone passes the date through; unknown links are ignored', r2);

// a cycle is refused
let threw = false; try { CPM.run([{ id: 'P', dur: 1, deps: ['Q'] }, { id: 'Q', dur: 1, deps: ['P'] }]); } catch (e) { threw = e.message === 'cycle'; }
ok(threw, 'a cycle between tasks is refused');

// property: on random acyclic networks every task's slack ≥ 0, a critical chain spans the whole project, and every link holds
let seed = 7; const rnd = () => (seed = (seed * 1103515245 + 12345) % 2147483648) / 2147483648;
let good = true;
for (let n = 0; n < 300 && good; n++) {
  const k = 2 + Math.floor(rnd() * 12), ts = [];
  for (let i = 0; i < k; i++) ts.push({ id: 't' + i, dur: Math.floor(rnd() * 9), deps: Array.from({ length: i }, (_, j) => 't' + j).filter(() => rnd() < 0.3) });
  const x = CPM.run(ts);
  for (const t of ts) {
    if (x.slack[t.id] < 0) good = false;
    for (const dp of t.deps) if (x.es[t.id] < x.ef[dp] || x.lf[dp] > x.ls[t.id]) good = false;
  }
  if (!ts.some(t => x.slack[t.id] === 0 && x.ef[t.id] === x.total)) good = false;
  if (!ts.some(t => x.slack[t.id] === 0 && x.es[t.id] === 0)) good = false;
}
ok(good, 'random networks: no negative slack, every link respected, a critical chain from day 0 to the end');

console.log(`${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);
