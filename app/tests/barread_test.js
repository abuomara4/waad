// Tests for the barcode reader of app/src/barread.js (0308) against the labels Waad prints (app/src/extras7.js): every code printed is read back,
// also blurred, tilted in brightness, at uneven widths and upside down; a damaged one is refused, never misread.
// Run: node app/tests/barread_test.js   (must end with "0 failed")
const fs = require('fs'), path = require('path'), vm = require('vm');
let pass = 0, fail = 0;
const ok = (c, name) => { if (c) pass++; else fail++; console.log((c ? 'PASS ' : 'FAIL ') + name); };
const rd = f => fs.readFileSync(path.join(__dirname, '../src/' + f), 'utf8'), a = rd('extras7.js'), b = rd('barread.js'), ctx = { Uint8Array };
vm.createContext(ctx);
const cut = a.slice(a.indexOf('const C128 = '), a.indexOf('function barcodeSvg'));
vm.runInContext(cut + '\n' + b.slice(0, b.indexOf('/* ---------- the camera window')) + '\nthis.barRead = barRead; this.barLine = barLine; this.C = C128; this.ean = ean13Bits; this.w128 = code128Widths;', ctx);
const { barRead, barLine, C, ean, w128 } = ctx;
let seed = 7; const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
const bitsOf = s => ean(s) || w128(s).map((n, i) => (i % 2 ? '0' : '1').repeat(n)).join('');
// a photo of a label: module width in pixels (not whole), quiet zone, blur, a light gradient and noise
const photo = (bits, px, { blur = 1, noise = 8, grad = 40, flip = false, quiet = 10, h = 60 } = {}) => { const q = '0'.repeat(quiet), s = q + bits + q, n = Math.round(s.length * px), g = new Float64Array(n);
  for (let i = 0; i < n; i++) { let t = 0; for (let k = 0; k < 8; k++) t += s[Math.min(s.length - 1, Math.floor((i + k / 8) / px))] === '1' ? 30 : 225; g[i] = t / 8; }   // a pixel sees all the light that falls on it
  for (let k = 0; k < blur; k++) { const c = g.slice(); for (let i = 1; i < n - 1; i++) g[i] = (c[i - 1] + c[i] * 2 + c[i + 1]) / 4; }
  if (flip) g.reverse(); const data = new Uint8Array(n * h * 4);
  for (let y = 0; y < h; y++) for (let x = 0; x < n; x++) { const v = Math.max(0, Math.min(255, g[x] - grad * x / n + (rnd() - 0.5) * 2 * noise)); data.set([v, v, v, 255], (y * n + x) * 4); }
  return { data, width: n, height: h }; };
const codes = ['6281000000014', '4006381333931', '9780201379624', 'IT-001', 'WH/2026-77', '1234567890', 'abc XYZ 12'];
for (const c of codes) for (const px of [2.3, 3, 4.7]) ok(barRead(photo(bitsOf(c), px), C) === c, `${c} read back at ${px} pixels a line`);
ok(barRead(photo(bitsOf('6281000000014'), 3, { flip: true }), C) === '6281000000014' && barRead(photo(bitsOf('IT-001'), 3, { flip: true }), C) === 'IT-001', 'read upside down');
ok(barRead(photo(bitsOf('6281000000014'), 5, { blur: 6, noise: 14, grad: 90 }), C) === '6281000000014', 'read out of focus, under uneven light');
const side = photo(bitsOf('IT-001'), 3, { h: 40 }), rot = { width: side.height, height: side.width, data: new Uint8Array(side.data.length) };
for (let y = 0; y < side.height; y++) for (let x = 0; x < side.width; x++) for (let k = 0; k < 4; k++) rot.data[(x * side.height + y) * 4 + k] = side.data[(y * side.width + x) * 4 + k];
ok(barRead(rot, C) === 'IT-001', 'read when the label stands on its side');
let wrong = 0, read = 0; for (let t = 0; t < 160; t++) { const c = codes[t % codes.length], s = bitsOf(c).split(''), p = 12 + Math.floor(rnd() * (s.length - 24)), n = 1 + Math.floor(rnd() * 3); for (let k = 0; k < n; k++) s[p + k] = s[p + k] === '1' ? '0' : '1'; const r = barRead(photo(s.join(''), 3), C); if (r) { read++; if (r !== c) wrong++; } }
ok(wrong === 0, `160 damaged labels: none read as another code (${read} still read right)`);
let ghosts = 0; for (let t = 0; t < 100; t++) { let s = ''; while (s.length < 110) s += (s.length % 2 ? '1' : '0').repeat(0) + (rnd() < 0.5 ? '1' : '0').repeat(1 + Math.floor(rnd() * 4)); if (barRead(photo(s, 3), C)) ghosts++; }
ok(ghosts === 0, '100 random patterns: no code seen where there is none');
ok(barLine(new Uint8Array(500).fill(200), C) === null && barLine(new Uint8Array(10), C) === null, 'a blank line has no code');
console.log(`${pass} passed, ${fail} failed`); process.exit(fail ? 1 : 0);
