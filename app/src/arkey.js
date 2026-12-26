'use strict';
/* ===== 0369: one way to compare Arabic text in every search box (node test: app/tests/fix69_test.js; the database's twin is ar_key, 0369).
   People type a plain alef for one with hamza, ha for ta marbuta, ya for alef maqsura, Abd al-Rahman in one word or two, with or without vowel
   marks, in any digits. Letters are written as codes here so this file holds no text to translate. ===== */
const AR_MAP = {}; [['\u0627', '\u0623\u0625\u0622\u0671'], ['\u064A', '\u0649\u0626\u06CC\u06D0'], ['\u0648', '\u0624'], ['\u0647', '\u0629\u06C3\u06C1\u06BE\u06D5'], ['\u0643', '\u06A9']].forEach(([to, l]) => { for (const c of l) AR_MAP[c] = to; });
const AR_ABD = [/\u0639\u0628\u062F \u0627\u0644/g, '\u0639\u0628\u062F\u0627\u0644'];
const arKey = s => String(s == null ? '' : s).toLowerCase().replace(/[\u064B-\u065F\u0670\u0640\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069]/g, '')
  .replace(/[\u0622-\u0626\u0629\u0649\u0671\u06A9\u06BE-\u06D5]/g, c => AR_MAP[c] || c).replace(/[\u0660-\u0669\u06F0-\u06F9]/g, c => String(c.charCodeAt(0) & 15)).replace(AR_ABD[0], AR_ABD[1]);
const arWords = q => arKey(q).split(/\s+/).filter(Boolean);
// every word of the search, in any order; `key` is arKey(text) when a list keeps it ready
const arHas = (key, words) => words.every(w => key.includes(w));
const arHit = (text, q) => arHas(arKey(Array.isArray(text) ? text.filter(x => x != null).join(' ') : text), Array.isArray(q) ? q : arWords(q));
if (typeof module !== 'undefined' && module.exports) module.exports = { arKey, arWords, arHas, arHit };
