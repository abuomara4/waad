// node app/tests/hrcalc_test.js — the HR plan and bonus figures worked out by hand (must say 0 failed)
const H = require('../src/hrcalc.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };

// Saudization plan: 10 Saudis weighted 8.5 out of 40 staff (21.25%)
const m = Array.from({ length: 12 }, () => ({}));
m[0] = { sh: 2 };                    // +2 Saudis: 10.5 / 42 = 25%
m[1] = { fx: 2 };                    // 2 foreigners leave: 10.5 / 40 = 26.25%
m[2] = { sw: 1 };                    // one Saudi raised from half to full weight (default half 0.5): 11 / 40 = 27.5%
m[3] = { sx: 1, fh: 1 };             // a Saudi leaves, a foreigner joins: 10 / 40 = 25%
const s = H.nitSim({ saudi_w: 8.5, total: 40 }, m);
ok(s.length === 12, 'twelve months', s.length);
ok(s[0].saudi_w === 10.5 && s[0].total === 42 && s[0].pct === 25, 'month 1: two Saudi hires', s[0]);
ok(s[1].pct === 26.25, 'month 2: two foreigners leave', s[1]);
ok(s[2].saudi_w === 11 && s[2].pct === 27.5, 'month 3: a half-weight Saudi becomes full', s[2]);
ok(s[3].saudi_w === 10 && s[3].total === 40 && s[3].pct === 25, 'month 4: a Saudi leaves, a foreigner joins', s[3]);
ok(s[11].pct === 25, 'months without changes keep the figure', s[11]);
ok(H.nitSim({ saudi_w: 1, total: 4 }, [{ sw: 1 }], 0.25)[0].saudi_w === 1.75, 'the half weight the company entered is used', H.nitSim({ saudi_w: 1, total: 4 }, [{ sw: 1 }], 0.25));
ok(H.nitSim({ saudi_w: 0, total: 0 }, [{}])[0].pct === 0, 'no staff: 0%, never a division by zero');
ok(H.nitSim({ saudi_w: 1, total: 1 }, [{ sx: 5, fx: 5 }])[0].total === 0, 'never below zero');

// annual bonus: basic 10,000 × 12 = 120,000; target 10%; rating 4 → 125%; company 80%; 9 months prorated
ok(H.bonus({ base: 120000, targetPct: 10, perf: 125, companyFactor: 80, months: 9, minMonths: 3, prorate: true }) === 9000, '120,000 × 10% × 125% × 80% × 9/12 = 9,000');
ok(H.bonus({ base: 120000, targetPct: 10, perf: 125, companyFactor: 80, months: 9, minMonths: 3, prorate: false }) === 12000, 'not prorated: the full year');
ok(H.bonus({ base: 120000, targetPct: 10, perf: 100, companyFactor: 100, months: 2, minMonths: 3, prorate: true }) === 0, 'below the minimum months: nothing');
ok(H.bonus({ base: 120000, targetPct: 10, perf: null, companyFactor: 100, months: 12, minMonths: 3, prorate: true }) === 0, 'no approved rating when the plan follows a cycle: nothing');
ok(H.bonus({ base: 100000, targetPct: 7, perf: 110, companyFactor: 95, months: 7.5, minMonths: 0, prorate: true }) === 4571.88, 'rounded to halalas (100,000 × 7% × 110% × 95% × 7.5/12 = 4,571.875)');

// salary position in the grade: midpoint of 8,000–12,000 is 10,000; bands 0.9 / 1.1
ok(H.band(8500, 8000, 12000, 0.9, 1.1) === 'low', '8,500 is 0.85 of the midpoint: low');
ok(H.band(10000, 8000, 12000, 0.9, 1.1) === 'mid', 'at the midpoint: mid');
ok(H.band(11500, 8000, 12000, 0.9, 1.1) === 'high', '11,500 is 1.15: high');
ok(H.band(9000, 8000, 12000, 0.9, 1.1) === 'mid', 'exactly 0.9 stays mid');
ok(H.band(9000, null, null, 0.9, 1.1) === 'mid', 'no grade range: mid');

// official Nitaqat rule by date (decisions 61706 and 88444)
ok(H.nitOfficial('2027-04-24').full === 4000 && H.nitOfficial('2027-04-24').ref === '61706', 'until 24 Apr 2027: decision 61706, 4,000');
ok(H.nitOfficial('2027-04-25').full === 5000 && H.nitOfficial('2027-04-25').half === 4000, 'from 25 Apr 2027: 5,000 / 4,000');
ok(H.nitOfficial('2028-04-24').full === 5000 && H.nitOfficial('2028-04-25').full === 6000 && H.nitOfficial('2030-01-01').half === 5000, 'from 25 Apr 2028: 6,000 / 5,000');
ok(H.nitNext('2026-12-19').from === '2027-04-25' && H.nitNext('2028-04-25') === null, 'the next phase is announced, none after the last');
const r26 = H.nitRuleOn('2026-12-19'), r27 = H.nitRuleOn('2027-06-01'), r28 = H.nitRuleOn('2028-06-01');
ok(H.nitWeight(true, 4000, null, r26) === 1 && H.nitWeight(true, 3500, null, r26) === 0.5 && H.nitWeight(true, 2999, null, r26) === 0, '2026: 4,000 = 1, 3,500 = ½, below 3,000 = 0');
ok(H.nitWeight(true, 4500, null, r27) === 0.5 && H.nitWeight(true, 5000, null, r27) === 1 && H.nitWeight(true, 3999, null, r27) === 0, '2027: 4,500 = ½, 5,000 = 1, 3,999 = 0');
ok(H.nitWeight(true, 5500, null, r28) === 0.5 && H.nitWeight(true, 6000, null, r28) === 1, '2028: 5,500 = ½, 6,000 = 1');
ok(H.nitWeight(true, 5000, 'disabled', r27) === 4 && H.nitWeight(true, 4500, 'disabled', r27) === 0.5, 'disabled: 4 at 5,000, below it the ordinary rule');
ok(H.nitWeight(true, 5000, 'disabled', r28) === 0.5 && H.nitWeight(true, 6000, 'disabled', r28) === 4, '2028: disabled 4 only from 6,000');
ok(H.nitWeight(true, 5000, 'flexible', r27) === 1 && H.nitWeight(true, 3000, 'flexible', r26) === 0.333, 'flexible: 1 from 2027 at 5,000; ⅓ before');
ok(H.nitWeight(true, 8000, 'part_time', r26) === 0.5 && H.nitWeight(true, 2500, 'part_time', r26) === 0 && H.nitWeight(true, 3500, 'part_time', r27) === 0, 'part-time ½ only above its wage floor');
ok(H.nitWeight(false, 9000, 'disabled', r27) === 0, 'a non-Saudi never takes an official Saudi weight');
const rc = H.nitRuleOn('2027-06-01', { full: 4000, w: { gcc: 1, disabled: 2 } });
ok(H.nitWeight(true, 4200, null, rc) === 1 && H.nitWeight(false, 3000, 'gcc', rc) === 1 && H.nitWeight(true, 3000, 'disabled', rc) === 2, 'a figure the company entered wins over the official one');
ok(r26.weeks === 26 && H.nitRuleOn('2026-12-19', { weeks: 13 }).weeks === 13, '26 weeks (decision 1407) unless the company entered another');

// Hadaf employment support and Tamheer (HRDF guide, Feb 2026)
ok(H.hadafPct({}) === 30 && H.hadafPct({ female: true }) === 40 && H.hadafPct({ female: true, sme: true }) === 50, '30% plus 10% per factor');
ok(H.hadafPct({ female: true, disabled: true, sme: true, sector: true, outside: true, occupation: true }) === 50, 'never above 50% of the wage');
ok(H.hadafMonthly(5000, 30) === 1500 && H.hadafMonthly(8000, 50) === 3000 && H.hadafMonthly(12000, 30) === 3000, 'min(3,000, share of the wage)');
ok(H.hadafMonthly(5000, 90) === 2500, 'a share above 50% is held at 50%');
ok(H.hadafEligible(4000) && H.hadafEligible(15000) && !H.hadafEligible(3999) && !H.hadafEligible(15001), 'eligible wage 4,000–15,000');
ok(H.hadafMin('2027-04-24') === 4000 && H.hadafMin('2027-04-25') === 5000 && H.hadafMin('2028-04-25') === 6000 && H.hadafMin('2027-04-30', '2026-06-01') === 4000 && H.hadafMin('2027-05-01', '2026-06-01') === 5000 && H.hadafMin('2027-04-25', '2027-04-25') === 5000 && H.hadafMin('2028-05-01', '2027-04-25') === 6000 && H.hadafMin('2028-04-30', '2027-04-25') === 5000 && !H.hadafEligible(4500, '2027-05-01', '2026-06-01'), 'eligible wage by date: 5,000 from 25 Apr 2027 (running support from May), 6,000 from 2028');
ok(H.tamheerCheck({ age: 30, expYears: 1, months: 6, trainees: 1, saudis: 10 }).length === 0, 'Tamheer: all conditions met');
ok(H.tamheerCheck({ age: 31, expYears: 2, months: 7, trainees: 2, saudis: 10 }).join() === 'age,experience,months,share', 'Tamheer: age, experience, months and the 10% share');
ok(H.addMonths('2027-01-01', 24) === '2028-12-31' && H.addMonths('2026-03-15', 6) === '2026-09-14' && H.addMonths('2026-08-31', 6) === '2027-02-27', 'support periods end the day before');

// 0305: salary files per bank and per establishment, insurance moves
{ const rows = [{ bank: '80', net: 100 }, { bank: '10', net: 50.5 }, { bank: '80', net: 1 }, { bank: '', net: 7 }], T = [{ bank: 'Rajhi', codes: ['80'] }, { bank: 'Any', codes: [] }];
  const g = H.bankSplit(rows, T); ok(g.length === 2 && g[0].total === 101 && g[1].rows.length === 2 && g[1].total === 57.5, 'one file per bank, the rest in the open one');
  const h = H.bankSplit(rows, [T[0]]); ok(h.length === 2 && h[1].tpl === null && h[1].rows.length === 2, 'lines no bank file takes are shown apart');
  ok(H.bankSplit(rows, []).length === 1 && H.bankSplit([], T).length === 0, 'no templates, no lines');
  const e = H.estSplit([{ est: 'b' }, { est: null }, { est: 'b' }]); ok(e.length === 2 && e[0].est === null && e[1].rows.length === 2, 'one group per establishment');
  const m = H.insMoves([{ start_date: '2026-01-05', status: 'active' }, { start_date: '2025-01-01', end_date: '2026-01-10', status: 'removed' }, { start_date: '2025-01-01', status: 'active' }], '2026-01-01', '2026-01-31'); ok(m.add.length === 1 && m.del.length === 1, 'insurance: additions and removals of the period'); }

console.log(pass + ' passed, ' + fail + ' failed');
if (fail) process.exit(1);
