'use strict';
/* ===== 0308: reading a product barcode with the phone's camera in the warehouse — receiving, transfers, counts, production and spare parts.
   Phones whose browser has BarcodeDetector use it; the others (iPhone) use the reader below, on the device, with no outside library:
   EAN-13, EAN-8, UPC-A and Code 128 from single lines of the picture. Pure functions, tested in app/tests/barread_test.js against extras7.js's own labels. ===== */
const BR_L = ['3211', '2221', '2122', '1411', '1132', '1231', '1114', '1312', '1213', '3112'];
const BR_G = BR_L.map(x => x.split('').reverse().join(''));
const BR_FIRST = ['LLLLLL', 'LLGLGG', 'LLGGLG', 'LLGGGL', 'LGLLGG', 'LGGLLG', 'LGGGLL', 'LGLGLG', 'LGLGGL', 'LGGLGL'];
// how far a group of runs is from a pattern (both as shares of their total width); 9 = one of the runs is off by most of a module
function brDist(runs, from, pat, mods) { const n = pat.length; let t = 0; for (let i = 0; i < n; i++) t += runs[from + i]; if (!t) return 9; const u = t / mods; let e = 0;
  for (let i = 0; i < n; i++) { const d = Math.abs(runs[from + i] / u - +pat[i]); if (d > 0.72) return 9; e += d; } return e / mods; }
function brDigit(runs, from, sets) { let best = 0.13, d = null; for (const [s, k] of sets) for (let v = 0; v < 10; v++) { const e = brDist(runs, from, s[v], 7); if (e < best) { best = e; d = [v, k]; } } return d; }
const brCheck = s => { let t = 0; for (let i = s.length - 2, w = 3; i >= 0; i--, w = 4 - w) t += +s[i] * w; return (10 - t % 10) % 10 === +s[s.length - 1]; };
// runs: widths of alternating light / dark stretches; dark0 = the index of the first dark run
function brEan(runs, i, eight) { const half = eight ? 4 : 6, need = 3 + half * 4 + 5 + half * 4 + 3; if (i + need > runs.length) return null;
  if (brDist(runs, i, '111', 3) > 0.3 || brDist(runs, i + 3 + half * 4, '11111', 5) > 0.3 || brDist(runs, i + need - 3, '111', 3) > 0.3) return null;
  const quiet = runs[i - 1], u = (runs[i] + runs[i + 1] + runs[i + 2]) / 3; if (i > 0 && quiet < u * 4) return null;
  let s = '', par = '';
  for (let k = 0; k < half; k++) { const d = brDigit(runs, i + 3 + k * 4, eight ? [[BR_L, 'L']] : [[BR_L, 'L'], [BR_G, 'G']]); if (!d) return null; s += d[0]; par += d[1]; }
  for (let k = 0; k < half; k++) { const d = brDigit(runs, i + 3 + half * 4 + 5 + k * 4, [[BR_L, 'L']]); if (!d) return null; s += d[0]; }
  if (!eight) { const f = BR_FIRST.indexOf(par); if (f < 0) return null; s = f + s; }
  return brCheck(s) ? s : null; }
function br128(runs, i, C) { const at = (k, from = 0) => { let best = 0.12, v = -1; for (let c = from; c < 106; c++) { const e = brDist(runs, k, C[c], 11); if (e < best) { best = e; v = c; } } return v; };
  if (i + 6 > runs.length) return null; const st = at(i, 103); if (st < 0) return null; if (i > 0 && runs[i - 1] < (runs[i] + runs[i + 1] + runs[i + 2] + runs[i + 3] + runs[i + 4] + runs[i + 5]) / 11 * 5) return null;
  const vs = [st]; let k = i + 6;
  while (k + 6 <= runs.length) { if (k + 7 <= runs.length && brDist(runs, k, '2331112', 13) < 0.12) break; const v = at(k); if (v < 0 || vs.length > 60) return null; vs.push(v); k += 6; }
  if (vs.length < 3 || k + 7 > runs.length) return null;
  const chk = vs.pop(); let sum = vs[0]; for (let j = 1; j < vs.length; j++) sum += vs[j] * j; if (sum % 103 !== chk) return null;
  let set = { 103: 'A', 104: 'B', 105: 'C' }[vs[0]], out = '', shift = '';
  for (let j = 1; j < vs.length; j++) { const v = vs[j], s = shift || set; shift = '';
    if (s === 'C') { if (v < 100) out += String(v).padStart(2, '0'); else if (v === 100) set = 'B'; else if (v === 101) set = 'A'; continue; }
    if (v < 96) out += String.fromCharCode(s === 'A' && v > 63 ? v - 64 : v + 32); else if (v === 98) shift = s === 'A' ? 'B' : 'A'; else if (v === 99) set = 'C'; else if (v === 100 && s === 'A') set = 'B'; else if (v === 101 && s === 'B') set = 'A'; }
  return out || null; }
// one line of grey values (0–255) → the code on it, read in both directions
function barLine(g, C) {
  const n = g.length, w = Math.max(12, Math.round(n / 24)); if (n < 60) return null;
  // the edges between light and dark, placed between two pixels where the brightness crosses the middle of its surroundings
  const diff = new Float64Array(n), runs = []; let cur = 0, from = 0;
  for (let i = 0; i < n; i++) { let lo = 255, hi = 0; for (let j = Math.max(0, i - w); j <= Math.min(n - 1, i + w); j++) { const v = g[j]; if (v < lo) lo = v; if (v > hi) hi = v; } diff[i] = hi - lo > 40 ? (lo + hi) / 2 - g[i] : -1; }
  for (let i = 0; i < n; i++) { const b = diff[i] > 0 ? 1 : 0; if (b !== cur) { const x = i ? i - 1 + diff[i - 1] / (diff[i - 1] - diff[i]) + 0.5 : 0; runs.push(x - from); from = x; cur = b; } } runs.push(n - from);
  if (runs.length % 2 === 0) runs.push(0);   // it starts and ends with a light run, so the reversed line keeps the same places
  for (const rs of [runs, runs.slice().reverse()]) for (let i = 1; i < rs.length - 20; i += 2) { const r = brEan(rs, i, false) || (C && br128(rs, i, C)) || brEan(rs, i, true); if (r) return r; }
  return null;
}
// a picture (ImageData) → a code: lines across the middle, then down it; two lines must agree
function barRead(img, C) {
  const { data: d, width: w, height: h } = img, seen = {}, grey = o => (d[o] * 3 + d[o + 1] * 6 + d[o + 2]) / 10;
  // five neighbouring lines averaged: the grain of the picture goes, the bars stay
  const line = (n, f, step, m) => { const g = new Float64Array(n), k = Math.min(2, m); for (let i = 0; i < n; i++) { let t = 0; for (let j = -k; j <= k; j++) t += grey((f(i) + j * step) * 4); g[i] = t / (2 * k + 1); } return barLine(g, C); };
  for (let k = 0; k < 15; k++) { const off = (k % 2 ? 1 : -1) * Math.ceil(k / 2) * 0.05 + 0.5, y = Math.min(h - 1, Math.max(0, Math.round(h * off))), x = Math.min(w - 1, Math.max(0, Math.round(w * off)));
    for (const r of [line(w, i => y * w + i, w, Math.min(y, h - 1 - y)), line(h, i => i * w + x, 1, Math.min(x, w - 1 - x))]) if (r) { seen[r] = (seen[r] || 0) + 1; if (seen[r] > 1) return r; } }
  return null;
}
/* ---------- the camera window ---------- */
async function barCam(onCode) {
  if (!(navigator.mediaDevices && navigator.mediaDevices.getUserMedia)) return toast(tr('لا توجد كاميرا متاحة لهذا المتصفح، اكتب الرمز أو استخدم قارئ باركود'));
  let stream; try { stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment', width: { ideal: 1280 } } }); } catch (e) { return toast(tr('لم يُسمح باستخدام الكاميرا')); }
  const d = document.createElement('dialog'); d.className = 'bcam'; d.setAttribute('aria-label', tr('المسح بالكاميرا'));
  d.innerHTML = `<div class="dh"><b>${esc(tr('المسح بالكاميرا'))}</b><button type="button" class="x" aria-label="${esc(tr('إغلاق'))}">×</button></div><video playsinline muted></video><p class="small" role="status">${esc(tr('وجّه الكاميرا إلى الباركود'))}</p>`;
  document.body.appendChild(d); d.showModal(); const v = $('video', d); v.srcObject = stream; await v.play().catch(() => {});
  const det = 'BarcodeDetector' in window ? new BarcodeDetector() : null, c = document.createElement('canvas'), g = c.getContext('2d', { willReadFrequently: true }); let last = '', at = 0, live = true;
  const end = () => { if (!live) return; live = false; stream.getTracks().forEach(t => t.stop()); d.close(); d.remove(); };
  $('.x', d).onclick = end; d.addEventListener('close', end); window.addEventListener('hashchange', end, { once: true });
  const look = async () => { if (det) { const r = await det.detect(v); return r[0] && r[0].rawValue; }
    if (!v.videoWidth) return null; const s = Math.min(1, 900 / v.videoWidth); c.width = Math.round(v.videoWidth * s); c.height = Math.round(v.videoHeight * s); g.drawImage(v, 0, 0, c.width, c.height); return barRead(g.getImageData(0, 0, c.width, c.height), C128); };
  const loop = async () => { if (!live) return; try { const code = await look(); if (code && (code !== last || Date.now() - at > 1500)) { last = code; at = Date.now(); const m = await onCode(code); $('p', d).textContent = m || code; if (navigator.vibrate) navigator.vibrate(60); } } catch (e) { /* the next frame */ } setTimeout(loop, 220); };
  loop();
}
// a scan box: a field for a hand scanner or typing, and the camera; onItem(item, qty in the item's own unit) says what happened
const scanBox = id => `<div class="row scanb" style="gap:8px;flex-wrap:wrap"><input id="${id}" dir="ltr" autocomplete="off" inputmode="text" placeholder="${esc(tr('امسح الباركود أو اكتب رمز الصنف ثم اضغط إدخال'))}" aria-label="${esc(tr('امسح الباركود أو اكتب رمز الصنف ثم اضغط إدخال'))}" style="max-width:420px;flex:1 1 220px"><button type="button" class="btn" id="${id}c">${esc(tr('الكاميرا'))}</button><span class="small" id="${id}m" role="status"></span></div>`;
function scanBind(root, id, find, onItem) {
  const el = $('#' + id, root), msg = $('#' + id + 'm', root); if (!el) return;
  const run = async raw => { const v = String(raw || '').trim(); if (!v) return ''; await scaleLoad(); const hit = await find(v); if (!hit) { msg.innerHTML = `<span class="bad">${esc(tr('الرمز غير معروف هنا'))}: <bdi dir="ltr">${esc(v)}</bdi></span>`; return tr('الرمز غير معروف هنا') + ': ' + v; }
    const t = await onItem(hit.item, hit.qty); msg.innerHTML = `<span class="ok">${esc(t || uN(hit.item.name))}</span>`; return t || hit.item.name; };
  el.addEventListener('keydown', e => { if (e.key !== 'Enter') return; e.preventDefault(); e.stopPropagation(); const v = el.value; el.value = ''; run(v); });
  $('#' + id + 'c', root).onclick = () => barCam(run);
}
// a barcode or a code among the items at hand; a carton's own barcode counts as its content
const scanFind = (items, units) => v => { const u = (units || []).find(x => x.barcode && x.barcode === v); const it = u ? items.find(i => i.id === (u.item_id || u.item)) : items.find(i => i.barcode === v || String(i.code || '').toLowerCase() === v.toLowerCase()); if (it) return { item: it, qty: u ? +u.factor : 1 };
  const sc = scaleHit(v, items); return sc && !sc.err ? { item: sc.it, qty: sc.qty } : null; };   // 0357: a shop scale's label counts by its weight
