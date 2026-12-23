'use strict';
/* ===== 0339 pure rules of platf3.js (node test: app/tests/platf3_test.js): the letterhead layout, webhook waits, password checks ===== */
// the letterhead's parts (print_prefs.layout, same rule as SQL print_layout_clean): known parts once, in the chosen order, missing ones added on
const PH_PARTS = ['label', 'logo', 'name', 'ids', 'address', 'title', 'date'];
function layoutClean(l) {
  if (!Array.isArray(l)) return PH_PARTS.map(k => ({ k, on: true }));
  const seen = new Map();
  l.forEach(x => { if (x && typeof x === 'object' && PH_PARTS.includes(x.k) && !seen.has(x.k) && (x.on === undefined || typeof x.on === 'boolean')) seen.set(x.k, x.on !== false);
    else if (x && seen.has(x.k) && x.on === false) seen.set(x.k, false); });
  return [...seen.entries()].map(([k, on]) => ({ k, on })).concat(PH_PARTS.filter(k => !seen.has(k)).map(k => ({ k, on: true })));
}
// move one part up (-1) or down (+1); drag and drop uses moveTo
function layoutMove(l, k, d) { const a = layoutClean(l), i = a.findIndex(x => x.k === k), j = i + d; if (i < 0 || j < 0 || j >= a.length) return a; [a[i], a[j]] = [a[j], a[i]]; return a; }
function layoutMoveTo(l, k, before) { const a = layoutClean(l), i = a.findIndex(x => x.k === k); if (i < 0 || k === before) return a; const [it] = a.splice(i, 1);
  const j = before ? a.findIndex(x => x.k === before) : -1; if (j < 0) a.push(it); else a.splice(j, 0, it); return a; }
// the two sides of a «split» letterhead: brand parts on the start side, title / date on the end side, each in the chosen order
function layoutSides(l) { const on = layoutClean(l).filter(x => x.on).map(x => x.k);
  return { top: on.filter(k => k === 'label'), brand: on.filter(k => ['logo', 'name', 'ids', 'address'].includes(k)), meta: on.filter(k => ['title', 'date'].includes(k)), all: on.filter(k => k !== 'label') }; }
// webhooks: the wait before the next try after n failures (same as SQL wh_backoff, 0340: 8 tries), in minutes
const whWait = n => [0, 1, 5, 30, 120, 360, 720][Math.max(0, n | 0)] ?? 1440;
if (typeof module !== 'undefined') module.exports = { PH_PARTS, layoutClean, layoutMove, layoutMoveTo, layoutSides, whWait };
