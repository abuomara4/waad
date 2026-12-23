// node app/tests/pmopure_test.js — the project office's arithmetic and the MS Project / Primavera files, worked by hand (must say 0 failed)
const PMO = require('../src/pmopure.js'), SCH = require('../src/schedx.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };
// business case: cost 250,000; benefit 120,000 − running 20,000 = 100,000 a year for 5 years
let f = PMO.feas({ cost: 250000, benefit: 120000, opex: 20000, years: 5, rate: 0 });
ok(f.net === 100000 && f.npv === 250000 && f.roi === 100 && f.payback === 2.5 && f.pays, 'feasibility: no discount — NPV 500,000 − 250,000, ROI 100 %, payback 2.5 years', f);
f = PMO.feas({ cost: 250000, benefit: 120000, opex: 20000, years: 5, rate: 8 });
// 100,000 × (1 − 1.08^−5) ÷ 0.08 = 399,271.00 → NPV 149,271.00
ok(Math.abs(f.npv - 149271) < 1, 'feasibility: at 8 % the yearly 100,000 is worth 399,271 today', f);
f = PMO.feas({ cost: 100000, benefit: 10000, opex: 15000, years: 3, rate: 5 });
ok(f.net === -5000 && f.payback === null && !f.pays && f.npv < -100000, 'feasibility: running cost above the benefit never pays back', f);
ok(PMO.feas({}) === null, 'feasibility: nothing to judge without figures');
// pick within a budget, in score order
const P = PMO.pick([{ id: 'a', cost: 400 }, { id: 'b', cost: 700 }, { id: 'c', cost: 300 }, { id: 'd' }], 1000);
ok(P.map(x => x.fit).join() === 'true,false,true,true' && P[2].used === 700, 'pick: b does not fit, c still does; a request without cost fits', P);
ok(PMO.pick([{ cost: 1 }], 0)[0].fit === false, 'pick: no budget, nothing fits');
// programme roll-up weighted by cost budget
const R = PMO.roll([{ contract: 0, budget: 300, cost: 100, actual: 50, rag: 'green' }, { contract: 0, budget: 100, cost: 90, actual: 100, rag: 'red' }, { budget: 0, actual: 0 }], 350);
ok(R.n === 3 && R.budget === 400 && R.cost === 190 && R.progress === 62.5 && R.worst === 'red' && R.red === 1 && R.none === 1 && R.over && R.left === -50, 'programme: progress = (300×50 + 100×100) ÷ 400, over its budget', R);
ok(PMO.roll([{ actual: 20 }, { actual: 40 }], 0).progress === 30 && PMO.roll([], 0).progress === 0, 'programme: equal weights without figures');
// reporting periods
ok(JSON.stringify(PMO.period('weekly', '2026-12-23')) === '{"from":"2026-12-20","to":"2026-12-26"}', 'period: the week Sunday to Saturday');
ok(JSON.stringify(PMO.period('monthly', '2026-02-10')) === '{"from":"2026-02-01","to":"2026-02-28"}', 'period: the calendar month');

// ---- MS Project XML
const msp = `<?xml version="1.0" encoding="UTF-8"?><Project xmlns="http://schemas.microsoft.com/project"><Name>برج &amp; مكاتب</Name><Tasks>
<Task><UID>0</UID><ID>0</ID><Name>المشروع</Name><OutlineLevel>0</OutlineLevel><Summary>1</Summary></Task>
<Task><UID>1</UID><ID>1</ID><Name>الأعمال المدنية</Name><OutlineLevel>1</OutlineLevel><Start>2027-01-03T08:00:00</Start><Finish>2027-01-20T17:00:00</Finish><Summary>1</Summary></Task>
<Task><UID>2</UID><ID>2</ID><Name>حفر</Name><OutlineLevel>2</OutlineLevel><Start>2027-01-03T08:00:00</Start><Finish>2027-01-10T17:00:00</Finish><Duration>PT48H0M0S</Duration><Summary>0</Summary>
  <Baseline><Number>0</Number><Start>2026-12-01T08:00:00</Start><Finish>2026-12-05T17:00:00</Finish></Baseline></Task>
<Task><UID>3</UID><ID>3</ID><Name>صب &lt;خرسانة&gt;</Name><OutlineLevel>3</OutlineLevel><Start>2027-01-12T08:00:00</Start><Finish>2027-01-20T17:00:00</Finish><Duration>PT56H0M0S</Duration><Summary>0</Summary>
  <PredecessorLink><PredecessorUID>2</PredecessorUID><Type>3</Type><LinkLag>9600</LinkLag><LagFormat>7</LagFormat></PredecessorLink>
  <PredecessorLink><PredecessorUID>1</PredecessorUID><Type>1</Type></PredecessorLink></Task>
<Task><UID>4</UID><ID>4</ID><Name>تسليم</Name><OutlineLevel>1</OutlineLevel><Start>2027-01-21T08:00:00</Start><Finish>2027-01-21T08:00:00</Finish><Duration>PT0H0M0S</Duration><Milestone>1</Milestone><Summary>0</Summary>
  <PredecessorLink><PredecessorUID>3</PredecessorUID><Type>1</Type></PredecessorLink></Task>
</Tasks><Resources><Resource><UID>1</UID><Name>x</Name><Start>2020-01-01T00:00:00</Start></Resource></Resources></Project>`;
let m = SCH.parse(msp);
ok(m.name === 'برج & مكاتب' && m.milestones.length === 1 && m.milestones[0].key === 'S1' && m.tasks.length === 3, 'MS Project: one milestone (top summary) and three tasks', m);
ok(m.tasks[0].start === '2027-01-03' && m.tasks[0].days === 6 && m.tasks[0].ms === 'S1', 'MS Project: the task own dates, not its baseline; 48 h = 6 days', m.tasks[0]);
ok(m.tasks[1].title === 'صب <خرسانة>' && m.tasks[1].ms === 'S1' && m.tasks[1].deps.length === 1 && m.tasks[1].deps[0].t === 'SS' && m.tasks[1].deps[0].lag === 2, 'MS Project: a deeper task belongs to its top summary; SS with 2 days lag; a link to a summary dropped', m.tasks[1]);
ok(m.tasks[2].ms === null && m.tasks[2].days === 0 && m.tasks[2].deps[0].key === '3', 'MS Project: a top-level milestone outside any summary', m.tasks[2]);
// ---- Primavera XER
const xer = ['ERMHDR\t19.12\t2026-12-23\tProject\tadmin', '%T\tPROJECT', '%F\tproj_id\tproj_short_name', '%R\t7\tTWR-1', '%R\t8\tOTHER',
  '%T\tPROJWBS', '%F\twbs_id\tproj_id\tseq_num\tproj_node_flag\twbs_short_name\twbs_name\tparent_wbs_id', '%R\t70\t7\t0\tY\tTWR\tالبرج\t', '%R\t71\t7\t1\tN\tCIV\tالمدني\t70', '%R\t72\t7\t1\tN\tEXC\tالحفريات\t71',
  '%T\tTASK', '%F\ttask_id\tproj_id\twbs_id\ttask_code\ttask_name\ttask_type\ttarget_start_date\ttarget_end_date\ttarget_drtn_hr_cnt',
  '%R\t100\t7\t72\tA1000\tحفر\tTT_Task\t2027-01-03 08:00\t2027-01-10 17:00\t48', '%R\t101\t7\t71\tA1010\tصب\tTT_Task\t2027-01-12 08:00\t2027-01-20 17:00\t56',
  '%R\t102\t7\t70\tA1020\tتسليم\tTT_FinMile\t2027-01-21 08:00\t2027-01-21 08:00\t0', '%R\t900\t8\t80\tB1\tآخر\tTT_Task\t2027-01-01 08:00\t2027-01-02 08:00\t8',
  '%T\tTASKPRED', '%F\ttask_pred_id\ttask_id\tpred_task_id\tproj_id\tpred_proj_id\tpred_type\tlag_hr_cnt', '%R\t1\t101\t100\t7\t7\tPR_FF\t-16', '%R\t2\t102\t101\t7\t7\tPR_FS\t0', '%R\t3\t102\t900\t7\t8\tPR_FS\t0', '%E'].join('\r\n');
let p = SCH.parse(xer);
ok(p.name === 'TWR-1' && p.tasks.length === 3 && p.milestones.length === 1 && p.milestones[0].name === 'المدني', 'XER: the project with most activities; the WBS under the project node is the milestone', p);
ok(p.tasks[0].ms === 'W71' && p.tasks[0].days === 6 && p.tasks[1].deps[0].t === 'FF' && p.tasks[1].deps[0].lag === -2 && p.tasks[2].ms === null && p.tasks[2].days === 0 && p.tasks[2].deps.length === 1,
  'XER: a deeper WBS rolls up; FF with 2 days lead; a link to another project dropped', p.tasks);
ok(p.milestones[0].start === '2027-01-03' && p.milestones[0].end === '2027-01-20', 'XER: the milestone spans its tasks');
// ---- writing and reading back
const ms = [{ id: 'm1', name: 'التصميم', start_date: '2027-02-01', end_date: '2027-02-10' }];
const ts = [{ id: 't1', title: 'مخططات & حسابات', start_date: '2027-02-01', due_date: '2027-02-05', duration_days: 5, milestone_id: 'm1', depends_on: [] },
  { id: 't2', title: 'مراجعة', start_date: '2027-02-08', due_date: '2027-02-10', duration_days: 3, milestone_id: 'm1', depends_on: ['t1'], dep_links: { t1: { t: 'SS', lag: 1 } } },
  { id: 't3', title: 'اعتماد', start_date: '2027-02-11', due_date: '2027-02-11', duration_days: 0, depends_on: ['t2'], dep_links: {} }];
const back = (txt, kind) => { const r = SCH.parse(txt); return r.tasks.map(t => [t.title, t.start, t.finish, t.days, t.ms ? 'm' : '-', t.deps.map(d => d.t + d.lag).join('|')].join(';')).join(' / ') + ' #' + r.milestones.length + kind; };
const want = 'مخططات & حسابات;2027-02-01;2027-02-05;5;m; / مراجعة;2027-02-08;2027-02-10;3;m;SS1 / اعتماد;2027-02-11;2027-02-11;0;-;FS0 #1';
ok(back(SCH.writeMsp({ no: 'PRJ-0001', name: 'مبنى', start: '2027-02-01' }, ms, ts), 'm') === want + 'm', 'MS Project file written and read back the same', back(SCH.writeMsp({ no: 'PRJ-0001', name: 'مبنى' }, ms, ts), 'm'));
ok(back(SCH.writeXer({ no: 'PRJ-0001', name: 'مبنى' }, ms, ts, '2026-12-23'), 'x') === want + 'x', 'XER file written and read back the same', back(SCH.writeXer({ no: 'PRJ-0001', name: 'مبنى' }, ms, ts, '2026-12-23'), 'x'));
ok(SCH.kind('\uFEFFERMHDR\t1') === 'xer' && SCH.kind('<?xml version="1.0"?><Project>') === 'msp' && SCH.kind('hello') === null, 'file kind from its first characters');
let bad = ''; try { SCH.parse('a,b,c'); } catch (e) { bad = e.message; } ok(bad === 'unknown-format', 'an unknown file is refused');
console.log(`${pass} passed, ${fail} failed`); process.exit(fail ? 1 : 0);
