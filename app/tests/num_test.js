// node app/tests/num_test.js — 0368: numbers as people write them (must say 0 failed)
const N = require('../src/numpure.js');
let pass = 0, fail = 0;
const eq = (a, b, n) => { if (a === b) pass++; else { fail++; console.log('FAIL', n, JSON.stringify(a), 'not', JSON.stringify(b)); } };
// text pasted or read from a file: what it must come to, written out by hand
[['٥٢٫٥', '52.5'], ['٧٥٫٩٥', '75.95'], ['١٠٠٫٧٥', '100.75'], ['٥٢.٥', '52.5'], ['٥٢,٥', '52.5'], ['٥٢،٥', '52.5'], ['۵۲٫۵', '52.5'], ['۱۲۳۴۵۶۷۸۹۰', '1234567890'],
  ['١٬٢٣٤٫٥٠', '1234.50'], ['١٬٢٣٤٬٥٦٧', '1234567'], ['1,234.50', '1234.50'], ['1.234,50', '1234.50'], ['1,234', '1234'], ['1,250', '1250'], ['12,345', '12345'], ['0,125', '0.125'], ['1,25', '1.25'], ['1,2', '1.2'],
  ['1234,567', '1234.567'], ['1,234,567', '1234567'], ['1.234.567', '1234567'], ['1.250', '1.250'], ['52.5', '52.5'], ['.5', '0.5'], ['٫٥', '0.5'], ['52.', '52'], ['-52,5', '-52.5'], ['−٥٢٫٥', '-52.5'], ['(500.25)', '-500.25'], ['500-', '-500'],
  [' 1 234,50 ', '1234.50'], ['١٬٢٣٤٫٥ ر.س', '1234.5'], ['SAR 1,234.50', '1234.50'], ['\u2066\u20C1\u00A01,234.50\u2069', '1234.50'], ['', ''], ['abc', ''], ['10-20', ''], ['1,23,4', ''], ['1.2.3', ''], ['٥٫٥٫٥', ''], [0, '0'], [52.5, '52.5'], [null, '']]
  .forEach(([t, w]) => eq(N.num(t), w, 'num ' + t));
[['٥٬٠٠٠٫٥', '5000.5'], ['5,000', '5000'], ['E-100', 'E-100'], ['١٢٣ شارع', '123 شارع'], ['0012', '0012'], ['10-20', '10-20'], ['3,75', '3.75'], ['', '']].forEach(([t, w]) => eq(N.cell(t), w, 'cell ' + t));
[['سعر ١٬٢٣٤٫٥ ريال', 'سعر 1234.5 ريال'], ['أ٫ب', 'أ٫ب'], ['٠٥٠١٢٣٤٥٦٧', '0501234567']].forEach(([t, w]) => eq(N.text(t), w, 'text ' + t));
// typing, key by key, as the box handles it (bind): '<' erases, '|' is select all and type over; a number box reads an unfinished «1.» as nothing
const type = (keys, dec) => { let v = '', st = null, all = false; for (const k of keys) {
    if (k === '|') { all = true; continue; } if (k === '<') { v = v.slice(0, -1); const r = N.follow(st, /\.$/.test(v) ? '' : v, dec); st = r.st; continue; }
    if (/[.\u066B]/.test(k)) st = null;
    const p = N.special(k, true) ? N.typed(k, dec) : { put: k, comma: false }; if (p.comma && v.includes('.')) continue; if (p.comma) st = { i: v };
    v = (all ? '' : v) + p.put; all = false; const r = N.follow(st, /\.$/.test(v) ? '' : v, dec); st = r.st; if (r.set) v = r.set; } return v; };
[['٥٢٫٥', '52.5'], ['٥٢.٥', '52.5'], ['٥٢,٥', '52.5'], ['٥٢،٥', '52.5'], ['52,5', '52.5'], ['٧٥٫٩٥', '75.95'], ['١٠٠٫٧٥', '100.75'], ['١٬٢٣٤٫٥', '1234.5'], ['1,234.50', '1234.50'], ['1,234,567.25', '1234567.25'], ['١,٢٥٠', '1250'], ['0,125', '0.125'], ['۲۰', '20'], ['1.5,', '1.5'],
  ['1,5|2.375', '2.375'], ['1,5<<<2.375', '2.375'], ['1,5<<<1.375', '1.375'], ['1,5|1٫375', '1.375'], ['1,5|2375', '2375'], ['1,2345', '1.2345'], ['3,7575', '3.7575'], ['1,234567', '1.234567'], ['1,234|5.125', '5.125'], ['12,5<<250', '12250']]
  .forEach(([k, w]) => eq(type(k), w, 'typed ' + k));
// a box of exchange rates: a comma is always the decimals
[['3,7575', '3.7575'], ['3,757', '3.757'], ['٣,٧٥٧', '3.757'], ['3.757', '3.757']].forEach(([k, w]) => { eq(type(k, true), w, 'rate ' + k); eq(N.num(k, true), w, 'pasted rate ' + k); });
eq(N.special('5', true), false, 'Latin digits are left to the browser'); eq(N.special('52.5', true), false, 'a pasted plain number too'); eq(N.special(',', false), false, 'a comma in a text box is a comma'); eq(N.special('٫', false), false, 'and so is ٫');
console.log(pass + ' passed, ' + fail + ' failed'); process.exit(fail ? 1 : 0);
