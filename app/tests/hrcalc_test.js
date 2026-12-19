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

console.log(pass + ' passed, ' + fail + ' failed');
if (fail) process.exit(1);
