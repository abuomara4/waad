// node app/tests/projpure_test.js — the portfolio colours worked by hand (must say 0 failed)
const PRG = require('../src/projpure.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };
const T = '2026-12-22', C = { amber: 5, red: 10 };
ok(PRG.rag({ actual: 40, planned: 43, status: 'active' }, C, T).time === 'green', 'time: 3 points behind is green');
ok(PRG.rag({ actual: 40, planned: 45, status: 'active' }, C, T).time === 'amber', 'time: 5 points behind is amber');
ok(PRG.rag({ actual: 40, planned: 50, status: 'active' }, C, T).time === 'red', 'time: 10 points behind is red');
ok(PRG.rag({ actual: 90, planned: 90, status: 'active', due: '2026-12-21' }, C, T).time === 'red', 'time: past its due date and unfinished is red');
ok(PRG.rag({ actual: 100, planned: 100, status: 'active', due: '2026-12-01' }, C, T).time === 'green' && PRG.rag({ actual: 60, status: 'done' }, C, T).time === 'green', 'time: finished is green');
ok(PRG.rag({ actual: 10, status: 'active' }, C, T).time === 'none', 'time: without dates there is nothing to judge');
// cost: budget 100,000, 50 % done → earned 50,000
ok(PRG.rag({ actual: 50, budget: 100000, cost: 54000 }, C, T).cost === 'green', 'cost: 4 % ahead of progress is green');
ok(PRG.rag({ actual: 50, budget: 100000, cost: 55000 }, C, T).cost === 'amber', 'cost: 5 % ahead is amber');
ok(PRG.rag({ actual: 50, budget: 100000, cost: 61000 }, C, T).cost === 'red', 'cost: 11 % ahead is red');
ok(PRG.rag({ actual: 100, budget: 100000, cost: 100001 }, C, T).cost === 'red', 'cost: over the whole budget is red');
ok(PRG.rag({ actual: 50, cost: 5000 }, C, T).cost === 'none', 'cost: without a budget there is nothing to judge');
ok(PRG.rag({ actual: 50, budget: 100000, cost: 56000 }, { amber: 8, red: 20 }, T).cost === 'green', "the company's own thresholds");
ok(PRG.rag({ scope: 'green', open_cos: 2 }, C, T).scope === 'amber' && PRG.rag({ scope: 'red', open_cos: 1 }, C, T).scope === 'red' && PRG.rag({}, C, T).scope === 'none', 'scope: waiting change orders make it at least amber');
ok(PRG.rag({ actual: 40, planned: 45, status: 'active', budget: 100, cost: 120, scope: 'green' }, C, T).overall === 'red' && PRG.rag({}, C, T).overall === 'none', 'overall: the worst of the three');
const rows = [{ dep: 'a', contract: 10, cost: 4, rag: { overall: 'red' } }, { dep: 'a', contract: 5, cost: 1, rag: { overall: 'green' } }, { dep: 'b', contract: 7, cost: 2, rag: { overall: 'amber' } }];
const g = PRG.groups(rows, 'dep');
ok(g.a.n === 2 && g.a.red === 1 && g.a.green === 1 && g.a.contract === 15 && g.b.amber === 1, 'groups count colours and add the figures', g);
console.log(`${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);
