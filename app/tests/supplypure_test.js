// node app/tests/supplypure_test.js — supply planning figures worked by hand (must say 0 failed)
const SCM = require('../src/supplypure.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };
// safety stock: 300 a month, σ 60, 10 days lead: 1.6449 × √(10 × 3600 ÷ 30.4) = 56.6 → 57; with σL 3 days: √(1184.2 + 9.868² × 9) = 45.39 → 74.7 → 75
ok(SCM.safety(SCM.Z[95], 300, 60, 10, 0) === 57, 'safety stock: demand variability only (as ss_calc in SQL)', SCM.safety(SCM.Z[95], 300, 60, 10, 0));
ok(SCM.safety(SCM.Z[95], 300, 60, 10, 3) === 75, 'safety stock: with lead-time variability', SCM.safety(SCM.Z[95], 300, 60, 10, 3));
ok(SCM.safety(SCM.Z[95], 300, 0, 10, 0) === 0, 'safety stock: steady demand and lead time need none');
// reorder level: 300 ÷ 30.4 × 10 = 98.7 + 57 = 155.7 → 156
ok(SCM.rop(300, 10, 57) === 156, 'reorder level = demand over the lead time + safety stock', SCM.rop(300, 10, 57));
ok(SCM.Z[97.5] === 1.96 && SCM.LEVELS[0] === 80 && SCM.LEVELS.length === 9, 'service levels: the offered z values');
// accuracy: actual 100 + 50, forecast 110 + 40 → errors 10 + 10 = 20 ÷ 150 = 13.3 %, bias 0
let w = SCM.wape([{ a: 100, f: 110 }, { a: 50, f: 40 }]);
ok(w.wape === 13.3 && w.bias === 0, 'accuracy: weighted error and bias', w);
w = SCM.wape([{ a: 100, f: 120 }]);
ok(w.wape === 20 && w.bias === 20, 'accuracy: over-forecast shows a positive bias', w);
ok(SCM.wape([{ a: 0, f: 5 }]).wape === null, 'accuracy: no actual, no percentage');
// sharing: enough → each its need; short → in proportion, rounded down
ok(JSON.stringify(SCM.share([30, 20], 100)) === '[30,20]', 'distribution: enough stock covers every need');
ok(JSON.stringify(SCM.share([30, 10], 20)) === '[15,5]', 'distribution: short stock is shared in proportion');
ok(SCM.share([7, 5], 9).reduce((s, n) => s + n, 0) <= 9, 'distribution: never more than the free stock');
// Incoterms 2020: eleven rules; D terms default to ownership at delivery
ok(SCM.INCOTERMS.length === 11 && SCM.ownAt('DDP') === 'delivery' && SCM.ownAt('FOB') === 'ship' && SCM.ownAt('CIF') === 'ship', 'incoterms: the eleven rules and the default ownership moment');
// Umm al-Qura: 1 Ramadan 1447 = 18 February 2026 (Node has the calendar through ICU)
const h = SCM.hijri(new Date('2026-02-18T12:00:00Z'));
if (h) {
  ok(h.y === 1447 && h.m === 9 && h.d === 1, 'calendar: 1 Ramadan 1447 is 18 February 2026', h);
  const s = SCM.seasons('2026-01-01', '2026-12-31'), r = s.find(x => x.kind === 'ramadan'), f = s.find(x => x.kind === 'eid_fitr'), a = s.find(x => x.kind === 'eid_adha');
  ok(r && r.starts === '2026-02-18' && r.name === 'رمضان 1447', 'calendar: Ramadan 1447 window starts on its first day', r);
  ok(f && f.starts > r.ends && Math.round((new Date(f.ends) - new Date(f.starts)) / 864e5) === 3, 'calendar: Eid al-Fitr = 1–4 Shawwal, right after Ramadan', f);
  ok(a && Math.round((new Date(a.ends) - new Date(a.starts)) / 864e5) === 4, 'calendar: Eid al-Adha = 9–13 Dhu al-Hijjah', a);
} else console.log('skip: no Umm al-Qura calendar in this Node');
console.log(pass + ' passed, ' + fail + ' failed');
if (fail) process.exit(1);
