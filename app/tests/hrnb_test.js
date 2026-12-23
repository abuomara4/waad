// node app/tests/hrnb_test.js — 0322 vesting, risk scores, the calendar grid and inspection scores worked out by hand (must say 0 failed)
const H = require('../src/hrnbpure.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };

// months as Postgres age() counts them
ok(H.months('2024-01-15', '2025-01-14') === 11 && H.months('2024-01-15', '2025-01-15') === 12 && H.months('2024-01-31', '2024-02-29') === 0, 'months', [H.months('2024-01-31', '2024-02-29')]);
ok(H.addMonths('2024-01-31', 1) === '2024-02-29' && H.addMonths('2024-11-15', 3) === '2025-02-15', 'addMonths');
// the same cases as the DB test (lti_vest_at)
ok(H.vestAt(400, '2024-01-15', 48, 12, 12, '2025-01-14', true) === 0, 'before the cliff');
ok(H.vestAt(400, '2024-01-15', 48, 12, 12, '2025-01-15', true) === 100, 'at the cliff');
ok(H.vestAt(400, '2024-01-15', 48, 12, 12, '2026-07-15', true) === 200, 'yearly steps');
ok(H.vestAt(400, '2024-01-15', 48, 12, 1, '2026-07-15', true) === 250, 'monthly steps after the cliff');
ok(H.vestAt(400, '2024-01-15', 48, 12, 12, '2030-01-01', true) === 400, 'all at the end');
ok(H.vestAt(1000, '2024-01-01', 36, 0, 1, '2024-02-01', false) === 27.78 && H.vestAt(1000, '2024-01-01', 36, 0, 1, '2024-02-01', true) === 27, 'cash in decimals, shares whole');
// the schedule: 4 yearly tranches of 100
const s = H.schedule({ units: 400, grant_date: '2024-01-15', vest_months: 48, cliff_months: 12, every_months: 12, kind: 'rsu' });
ok(s.length === 4 && s[0].on === '2025-01-15' && s[0].units === 100 && s[3].cum === 400 && s[3].on === '2028-01-15', 'schedule yearly', s);
// monthly after a 12-month cliff: first tranche 12/48 at the cliff, then 36 monthly tranches, total 400
const s2 = H.schedule({ units: 400, grant_date: '2024-01-15', vest_months: 48, cliff_months: 12, every_months: 1, kind: 'rsu' });
ok(s2[0].units === 100 && s2.length === 37 && s2[s2.length - 1].cum === 400 && s2.reduce((a, x) => a + x.units, 0) === 400, 'schedule monthly with a cliff', [s2.length, s2[0]]);
// risk bands
ok(H.risk(16)[0] === 'حرج' && H.risk(15)[0] === 'حرج' && H.risk(12)[0] === 'عالٍ' && H.risk(6)[0] === 'متوسط' && H.risk(4)[0] === 'منخفض', 'risk bands');
const mx = H.hseMax([{ l: 4, s: 4, l2: 2, s2: 3, more: 'ستارة', done: false }, { l: 3, s: 3 }]);
ok(mx.init === 16 && mx.res === 9 && mx.open === 1, 'assessment: highest initial and residual, open controls', mx);
// calendar grid: December 2026 starts on a Tuesday → Saturday-first grid has 3 blanks, 31 days, 5 weeks
const w = H.calWeeks(2026, 12);
ok(w.length === 5 && w[0][3] === '2026-12-01' && w[0][2] === null && w[4].includes('2026-12-31'), 'calendar weeks', w[0]);
ok(H.calWeeks(2026, 2).every(x => x.length === 7), 'every week has 7 cells');
// inspection score
const sc = H.inspScore([{ ok: true }, { ok: false }, { ok: null }, { ok: true }]);
ok(sc.items === 4 && sc.answered === 3 && sc.ok === 2 && sc.fail === 1 && sc.pct === 67, 'inspection score', sc);

console.log(`${pass} passed, ${fail} failed`);
if (fail) process.exit(1);
