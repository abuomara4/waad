// 0368: a number as people here write it, in any box of the system and the website: Arabic (٠-٩) or Persian (۰-۹) digits,
// ٫ or . for the decimals, ٬ or , between the thousands. Used by the app, the admin site and the website's calculators (site/build.py).
// Plain old JavaScript: the website has no build step for it. node app/tests/num_test.js
var NUMX = (function () {
  var AR = /[\u0660-\u0669\u06F0-\u06F9]/g, SEP = /[\u066B\u066C\u060C,]/;
  function digits(s) { return String(s == null ? '' : s).replace(AR, function (d) { return String((d.charCodeAt(0) & 0xF) % 10); }); }
  // a whole number pasted or read from a file, as 1234.5; '' when there is no number in it.
  // One comma: three digits after it are thousands (1,250), anything else is the decimals (52,5). With both signs the last one is the decimals.
  function num(text) {
    var s = digits(text).replace(/[\u200E\u200F\u061C\u2066-\u2069\s\u00A0\u202F]/g, '').replace(/\u2212/g, '-').replace(/\u060C/g, ',').replace(/\u066C/g, ''), exact = s.indexOf('\u066B') >= 0;
    var m = s.match(/-?[\d.,\u066B]*\d[\d.,\u066B]*-?/); if (!m) return '';
    if (/\d/.test(s.replace(m[0], ''))) return '';                       // two numbers in one text: not a number
    s = m[0]; var neg = s.charAt(0) === '-' || /-$/.test(s) || /^\(.*\)$/.test(String(text).trim()); s = s.replace(/-/g, '').replace(/^[.,](?=\d{4})|[.,\u066B]$/, '');
    if (exact) { s = s.replace(/[.,]/g, ''); if (s.split('\u066B').length > 2) return ''; s = s.replace('\u066B', '.'); }
    else {
      var c = s.split(',').length - 1, p = s.split('.').length - 1;
      if (c && p) { if (s.lastIndexOf('.') > s.lastIndexOf(',')) s = s.replace(/,/g, ''); else s = s.replace(/\./g, '').replace(',', '.'); if ((c > 1 && p > 1) || s.split('.').length > 2 || s.indexOf(',') >= 0) return ''; }
      else if (c === 1) s = /^[1-9]\d{0,2},\d{3}$/.test(s) ? s.replace(',', '') : s.replace(',', '.');
      else if (c > 1) { if (!/^\d{1,3}(,\d{3})+$/.test(s)) return ''; s = s.replace(/,/g, ''); }
      else if (p > 1) { if (!/^\d{1,3}(\.\d{3})+$/.test(s)) return ''; s = s.replace(/\./g, ''); }
    }
    if (s.charAt(0) === '.') s = '0' + s;
    return (neg ? '-' : '') + s;
  }
  // one cell of an imported file: 1234.5 when the cell is nothing but a number, else the text as it came (its reader says what is wrong)
  function cell(v) { var t = digits(v).trim(); return /^[-\d.,\s\u00A0\u066B\u066C]+$/.test(t) ? num(t) || t : t; }
  // digits and separators inside a longer text (a cell of an imported file): «١٬٢٣٤٫٥» becomes 1234.5, the words stay
  function text(s) { return digits(String(s == null ? '' : s).replace(/([\d\u0660-\u0669\u06F0-\u06F9])\u066C(?=[\d\u0660-\u0669\u06F0-\u06F9]{3})/g, '$1').replace(/([\d\u0660-\u0669\u06F0-\u06F9])\u066B(?=[\d\u0660-\u0669\u06F0-\u06F9])/g, '$1.')); }
  // one typed piece: what goes into the box. A comma is taken as the decimals until three digits follow it (settle)
  function typed(d) { if (d.length > 1) return { put: num(d), comma: false }; if (d === '\u066B') return { put: '.', comma: false }; if (d === '\u066C') return { put: '', comma: false };
    if (d === ',' || d === '\u060C') return { put: '.', comma: true }; return { put: digits(d), comma: false }; }
  function settle(v) { return /^-?[1-9]\d*\.\d{3}$/.test(v) ? v.replace('.', '') : null; }
  function special(d, box) { return /[\u0660-\u0669\u06F0-\u06F9]/.test(d) || (box && (SEP.test(d) || (d.length > 1 && /\d/.test(d) && !/^-?\d*\.?\d*$/.test(d)))); }
  function bind(doc) {
    var comma = new WeakMap(), isIn = function (t) { return t && t.nodeType === 1 && (t.tagName === 'INPUT' || t.tagName === 'TEXTAREA') && !t.readOnly && !t.disabled; };
    var box = function (t) { return t.tagName === 'INPUT' && (t.type === 'number' || t.getAttribute('inputmode') === 'decimal'); };
    var noCaret = function (t) { return /^(number|email|date|time|datetime-local|month|week|range|color)$/.test(t.type); };
    var fire = function (t) { t.dispatchEvent(new Event('input', { bubbles: true })); };
    doc.addEventListener('beforeinput', function (e) {
      var t = e.target, d = e.data; if (!d || !e.cancelable || !isIn(t) || !special(d, box(t))) return;
      var p = box(t) ? typed(d) : { put: digits(d), comma: false };
      if (box(t) && d.length > 1 && !p.put) return;                      // no number in what was pasted: the browser decides
      e.preventDefault(); if (!p.put) return;
      if (p.comma && comma.get(t) !== 1 && t.value.indexOf('.') >= 0) return;   // 1.5, : a second sign changes nothing
      if (p.comma) comma.set(t, 1);
      // a number box does not tell where its caret is, nor give back an unfinished «52.»: the browser itself puts the text over the selection
      if (noCaret(t)) { var ok = false; try { ok = doc.execCommand('insertText', false, p.put); } catch (er) { /* below */ } if (!ok) { t.value = (t.value || '') + p.put; fire(t); } }
      else { t.setRangeText(p.put, t.selectionStart, t.selectionEnd, 'end'); fire(t); }
    }, true);
    doc.addEventListener('input', function (e) {
      var t = e.target; if (!isIn(t) || !t.value) return;
      if (comma.get(t) === 1) { var s = settle(t.value); if (s) { t.value = s; comma.delete(t); return; } }
      if (!/[\u0660-\u0669\u06F0-\u06F9]/.test(t.value)) return;         // autofill or a keyboard that skips beforeinput
      if (noCaret(t)) { t.value = digits(t.value); return; }
      var a = t.selectionStart, b = t.selectionEnd; t.value = digits(t.value); try { t.setSelectionRange(a, b); } catch (er) { /* not every input has a caret */ }
    }, true);
    doc.addEventListener('focusout', function (e) { comma.delete(e.target); }, true);
  }
  return { digits: digits, num: num, cell: cell, text: text, typed: typed, settle: settle, special: special, bind: bind };
})();
if (typeof module !== 'undefined') module.exports = NUMX;
NUMX.bind(document);
