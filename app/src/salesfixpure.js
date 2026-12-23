'use strict';
/* ===== 0341: the plain logic of the sales and supply fixes, without the page (node tests: app/tests/salesfix_test.js).
   offMerge keeps the offline queue whole when the device's two copies differ; findMatch filters a long list as the user types;
   snParse reads serial numbers typed or pasted; ibanNorm checks a Saudi IBAN (ISO 13616 check digits). ===== */
const SFX = (() => {
  // the offline queue: the union of two copies by id, oldest first (a sale already sent is dropped by the server's client id)
  const offMerge = (a, b) => {
    const m = new Map();
    [...(Array.isArray(a) ? a : []), ...(Array.isArray(b) ? b : [])].forEach(x => { if (x && x.id && !m.has(x.id)) m.set(x.id, x); });
    return [...m.values()].sort((x, y) => String(x.at || '').localeCompare(String(y.at || '')));
  };
  // Arabic letters that are typed in more than one way are compared as one; digits in either script
  const fold = s => String(s == null ? '' : s).toLowerCase().replace(/[\u064B-\u0652\u0640]/g, '').replace(/[\u0623\u0625\u0622\u0671]/g, '\u0627').replace(/\u0629/g, '\u0647').replace(/\u0649/g, '\u064A')
    .replace(/[٠-٩]/g, d => String('٠١٢٣٤٥٦٧٨٩'.indexOf(d))).replace(/\s+/g, ' ').trim();
  // rows [{v, t}] whose text holds every word typed; the empty query keeps all
  const findMatch = (rows, q) => {
    const ws = fold(q).split(' ').filter(Boolean);
    if (!ws.length) return rows.slice();
    return rows.filter(r => { const t = fold(r.t); return ws.every(w => t.includes(w)); });
  };
  // serial numbers typed one a line or separated by commas (Arabic comma too); each once, in the order typed
  const snParse = s => [...new Set(String(s || '').split(/[\n\r,،;\t]+/).map(x => x.trim()).filter(Boolean))];
  // a Saudi IBAN: SA + 22 digits, spaces dropped, and its two check digits right (mod 97 = 1)
  const ibanNorm = s => {
    const v = String(s || '').replace(/\s+/g, '').toUpperCase().replace(/[٠-٩]/g, d => String('٠١٢٣٤٥٦٧٨٩'.indexOf(d)));
    if (!/^SA\d{22}$/.test(v)) return null;
    const r = (v.slice(4) + v.slice(0, 4)).replace(/[A-Z]/g, c => String(c.charCodeAt(0) - 55));
    let m = 0; for (const ch of r) m = (m * 10 + +ch) % 97;
    return m === 1 ? v : null;
  };
  return { offMerge, fold, findMatch, snParse, ibanNorm };
})();
if (typeof module !== 'undefined') module.exports = SFX;
