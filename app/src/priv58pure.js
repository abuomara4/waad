'use strict';
/* ===== 0358 pure rules (node test: app/tests/priv58_test.js): which screens need a kind the owner hid, and the geometry of the layout of
   the body of invoices and letters (same rules as SQL doc_layout_clean) ===== */
// screens whose figures would be wrong or empty with that kind hidden: they say so instead. «reveal» counts as hidden: it shows one person at a time
const FP_ROUTES = { payroll: ['pay'], payslipmail: ['pay'], offcycle: ['pay'], retro: ['pay'], payhelp: ['pay'], payvar: ['pay'], eos: ['pay'], eosprov: ['pay'], eosliab: ['pay'], leaveprov: ['pay'], leaveadv: ['pay'], housingadv: ['pay'], inkind: ['pay'],
  dailypay: ['pay'], salaryreview: ['pay'], merit: ['pay'], paybudget: ['pay'], payequity: ['pay'], paymarket: ['pay'], profwage: ['pay'], empcost: ['pay'], abroad: ['pay'], offers: ['pay'], nitaqat: ['pay'], gosirecon: ['id', 'pay'] };
const fpRouteKinds = (key, fp) => !fp ? [] : (FP_ROUTES[String(key || '').replace(/^#\//, '')] || []).filter(k => fp[k]);
// screens that stay useful without pay: totals, forecasts and project costs leave it out
const FP_PART = ['hrdash', 'hranalytics', 'dash', 'mydash', 'analytics', 'report', 'predict', 'projects', 'portfolio', 'pmo', 'orgplan', 'positions', 'grouphr', 'kpiboard', 'wpsindex', 'rdreport', 'hadaf'];
const fpPartRoute = (key, fp) => !!(fp && fp.pay) && FP_PART.includes(String(key || '').replace(/^#\//, ''));
// a form that showed the mask: which fields must not be sent. Pay never; a number only when it is still the mask, empty, or the value just shown
const FP_FIELDS = { id: ['national_id', 'border_no'], iban: ['iban'], pay: ['basic', 'housing', 'transport', 'daily_rate'] };
function fpFormDrop(f, hidden, shown) {
  const drop = [], nm = v => String(v == null ? '' : v).replace(/\s/g, '').toUpperCase();
  (hidden || []).forEach(k => (FP_FIELDS[k] || []).forEach(n => { const v = f[n]; if (k === 'pay' || v == null || nm(v) === '' || String(v).includes('•') || (shown && shown[n] != null && nm(shown[n]) === nm(v))) drop.push(n); }));
  return drop;
}

/* ---------- the layout: millimetres inside the 12 mm page margins of an A4 sheet; x from the side reading starts on (right in Arabic, left in English) ---------- */
const DL_W = 186, DL_H = 273, DL_STEP = 5;
// must = always printed (a tax invoice without it is not one); min = the smallest size at which it stays readable
const DL_BLOCKS = {
  invoice: {
    logo: { t: 'الشعار', d: [0, 0, 30, 20], min: [15, 10] }, seller: { t: 'المنشأة (البائع) والرقم الضريبي', d: [30, 0, 85, 20], min: [60, 15], must: 1 }, title: { t: 'نوع المستند', d: [115, 0, 71, 20], min: [45, 10], must: 1 },
    info: { t: 'رقم الفاتورة وتاريخها', d: [0, 25, 90, 30], min: [60, 15], must: 1 }, buyer: { t: 'بيانات العميل', d: [95, 25, 91, 30], min: [60, 15], must: 1 },
    items: { t: 'جدول البنود', d: [0, 60, 186, 60], min: [140, 30], must: 1 },
    qr: { t: 'رمز الفاتورة الإلكترونية', d: [0, 125, 40, 40], min: [30, 35], must: 1 }, totals: { t: 'الإجماليات والضريبة', d: [75, 125, 111, 40], min: [75, 25], must: 1 },
    note: { t: 'ملاحظة الفاتورة', d: [0, 170, 186, 10], min: [30, 5] }, bank: { t: 'الآيبان للتحويل', d: [0, 185, 186, 10], min: [60, 5] },
    sign: { t: 'التوقيع', d: [0, 200, 60, 25], min: [30, 15], off: 1 }, stamp: { t: 'الختم', d: [126, 200, 60, 25], min: [25, 15], off: 1 },
    t1: { t: 'نص حر 1', d: [0, 230, 186, 10], min: [20, 5], off: 1, free: 1 }, t2: { t: 'نص حر 2', d: [0, 245, 90, 10], min: [20, 5], off: 1, free: 1 }, t3: { t: 'نص حر 3', d: [96, 245, 90, 10], min: [20, 5], off: 1, free: 1 } },
  letter: {
    logo: { t: 'الشعار', d: [0, 0, 40, 25], min: [15, 10] }, company: { t: 'المنشأة وأرقامها', d: [40, 0, 85, 25], min: [50, 10] }, meta: { t: 'رقم الخطاب وتاريخه', d: [130, 0, 56, 25], min: [45, 15], must: 1 },
    title: { t: 'عنوان الخطاب', d: [0, 35, 186, 15], min: [60, 10], must: 1 }, to: { t: 'الجهة المرسل إليها', d: [0, 55, 186, 10], min: [60, 5], must: 1 }, body: { t: 'نص الخطاب', d: [0, 70, 186, 120], min: [120, 40], must: 1 },
    sign: { t: 'التوقيع', d: [0, 200, 75, 30], min: [50, 20] }, qr: { t: 'رمز التحقق', d: [80, 200, 60, 35], min: [30, 30], must: 1 }, stamp: { t: 'ختم المنشأة', d: [145, 200, 41, 35], min: [25, 25] },
    foot: { t: 'التذييل', d: [0, 255, 186, 15], min: [60, 10] },
    t1: { t: 'نص حر 1', d: [0, 240, 186, 10], min: [20, 5], off: 1, free: 1 } } };
const DL_COLS = { code: false, total: true };   // of the items table: what a company may add or leave out; the other columns are what the tax invoice must show
const dlInt = (v, a, b, d) => { const n = Math.round(+v); return v === null || v === '' || v === undefined || !Number.isFinite(n) ? d : Math.min(b, Math.max(a, n)); };
// known parts once, inside the page, never under the smallest size, the required ones always on; anything unknown is dropped
function dlClean(kind, raw) {
  const def = DL_BLOCKS[kind]; if (!def) return null;
  const src = raw && typeof raw === 'object' && Array.isArray(raw.blocks) ? raw.blocks : [], seen = new Map();
  src.forEach(b => { if (b && typeof b === 'object' && def[b.k] && !seen.has(b.k)) seen.set(b.k, b); });
  const blocks = Object.entries(def).map(([k, d]) => { const b = seen.get(k) || {}, w = dlInt(b.w, d.min[0], DL_W, d.d[2]), h = dlInt(b.h, d.min[1], DL_H, d.d[3]);
    const o = { k, x: dlInt(b.x, 0, DL_W - w, Math.min(d.d[0], DL_W - w)), y: dlInt(b.y, 0, DL_H - h, Math.min(d.d[1], DL_H - h)), w, h, on: d.must ? true : typeof b.on === 'boolean' ? b.on : !d.off };
    if (d.free) { o.ar = String(b.ar || '').slice(0, 600); o.en = String(b.en || '').slice(0, 600); }
    return o; });
  const c = raw && raw.cols && typeof raw.cols === 'object' ? raw.cols : {}, out = { on: !!(raw && raw.on), blocks, size: [9, 10, 11].includes(raw && raw.size) ? raw.size : 10 };
  if (kind === 'invoice') out.cols = { code: c.code === true, total: c.total !== false };
  return out;
}
const dlDefault = kind => dlClean(kind, null);
const dlHit = (a, b) => a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;
// what stops a layout from being saved: two visible parts on one another, or a part beside the items table (which grows with the lines)
function dlIssues(kind, l) {
  const on = l.blocks.filter(b => b.on), out = [], tb = on.find(b => b.k === 'items');
  on.forEach((a, i) => on.slice(i + 1).forEach(b => { if (dlHit(a, b)) out.push({ t: 'over', a: a.k, b: b.k }); }));
  if (tb) on.forEach(b => { if (b !== tb && b.y < tb.y + tb.h && tb.y < b.y + b.h && !dlHit(b, tb)) out.push({ t: 'beside', a: b.k, b: 'items' }); });
  return out;
}
const dlSnap = (v, s) => Math.round(v / (s || 1)) * (s || 1);
// move or resize one part by millimetres, snapped to the grid, kept inside the page
function dlMove(kind, l, k, dx, dy, step) { return dlSet(kind, l, k, b => ({ x: dlSnap(b.x + dx, step), y: dlSnap(b.y + dy, step) })); }
function dlSize(kind, l, k, dw, dh, step) { return dlSet(kind, l, k, b => ({ w: Math.min(DL_W - b.x, dlSnap(b.w + dw, step)), h: Math.min(DL_H - b.y, dlSnap(b.h + dh, step)) })); }
function dlSet(kind, l, k, patch) { return dlClean(kind, Object.assign({}, l, { blocks: l.blocks.map(b => b.k === k ? Object.assign({}, b, typeof patch === 'function' ? patch(b) : patch) : b) })); }
// parts → a CSS grid: the tracks are the distinct edges, each at least as high as designed and higher when its text needs it, so what is
// below moves down and nothing is ever printed over something else
function dlGrid(parts) {
  if (!parts.length) return null;
  const top = Math.min(...parts.map(b => b.y)), xs = [...new Set([0, DL_W, ...parts.flatMap(b => [b.x, b.x + b.w])])].sort((a, b) => a - b), ys = [...new Set(parts.flatMap(b => [b.y, b.y + b.h]))].sort((a, b) => a - b);
  const d = a => a.slice(1).map((v, i) => v - a[i]);
  return { top, cols: d(xs), rows: d(ys), at: Object.fromEntries(parts.map(b => [b.k, [ys.indexOf(b.y) + 1, xs.indexOf(b.x) + 1, ys.indexOf(b.y + b.h) + 1, xs.indexOf(b.x + b.w) + 1]])) };
}
// the parts above the items table, the table, the parts under it (a letter has one zone)
function dlZones(l, has) {
  const on = l.blocks.filter(b => b.on && (!has || has(b.k))), tb = on.find(b => b.k === 'items'), rest = on.filter(b => b !== tb);
  return tb ? { head: rest.filter(b => b.y < tb.y), table: tb, foot: rest.filter(b => b.y >= tb.y) } : { head: rest, table: null, foot: [] };
}
if (typeof module !== 'undefined') module.exports = { FP_ROUTES, FP_PART, fpRouteKinds, fpPartRoute, fpFormDrop, DL_W, DL_H, DL_STEP, DL_BLOCKS, DL_COLS, dlClean, dlDefault, dlHit, dlIssues, dlSnap, dlMove, dlSize, dlSet, dlGrid, dlZones };
