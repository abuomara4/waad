'use strict';
/* ===== 0386, pure: the choice «who gets which department's report and when». Tests: node app/tests/comms96_test.js.
   A plan = {section: [periods]}, as report_to_save takes it. ===== */
const C96 = (() => {
  const KS = ['day', 'week', 'month', 'quarter', 'half', 'year'];
  const UNDER = { purch: 'fin', stock: 'fin', recruit: 'hr', train: 'hr' };   // they stand under another department: its report carries them (0345, 0348)
  // the ready sets: the owner's own example first (the finance manager: finance, sales, purchasing, inventory)
  const SETS = [['fin', 'المدير المالي', ['fin', 'sales', 'purch', 'stock']], ['hr', 'مدير الموارد البشرية', ['hr', 'recruit', 'train']], ['sales', 'مدير المبيعات', ['sales', 'cs']], ['supply', 'مدير المشتريات والمخزون', ['purch', 'stock']],
    ['ops', 'مدير العمليات', ['mfg', 'proj', 'stock']], ['it', 'مدير تقنية المعلومات', ['it']], ['all', 'الكل', ['exec']]];
  const setFor = roles => { const r = roles || []; return r.some(x => ['admin'].includes(x)) ? 'all' : r.some(x => ['finance', 'accountant'].includes(x)) ? 'fin' : r.includes('hr') ? 'hr' : r.includes('sales') ? 'sales' : r.some(x => ['purch', 'storekeeper'].includes(x)) ? 'supply' : r.includes('itadmin') ? 'it' : ''; };
  const order = ks => KS.filter(k => (ks || []).includes(k));
  const same = (a, b) => order(a).join() === order(b).join();
  const mixed = plan => { const v = Object.values(plan || {}); return v.some(k => !same(k, v[0])); };
  // what the table says: the departments that share the same periods on one line, the most frequent first
  const groups = plan => { const g = new Map(); Object.entries(plan || {}).forEach(([s, ks]) => { const o = order(ks), k = o.join(); if (!g.has(k)) g.set(k, { kinds: o, secs: [] }); g.get(k).secs.push(s); });
    return [...g.values()].sort((a, b) => KS.indexOf(a.kinds[0]) - KS.indexOf(b.kinds[0]) || a.kinds.length - b.kinds.length); };
  // the departments his work does not show him: what the owner is told before saving. «Everything» is one line, not sixteen.
  const outside = (plan, usual) => { const u = new Set(usual || []), ss = Object.keys(plan || {}); if (u.has('exec')) return []; return ss.includes('exec') ? ['exec'] : ss.filter(s => !u.has(s)); };
  // asked again only for what was not agreed to before
  const toAgree = (plan, usual, saved) => outside(plan, usual).filter(s => !(saved || {})[s]);
  // a department under another goes with it in the same letter unless it has times of its own
  const carried = (plan, s) => !!UNDER[s] && !!plan[UNDER[s]] && (!plan[s] || same(plan[s], plan[UNDER[s]]));
  const bad = plan => { const e = Object.entries(plan || {}); return !e.length ? 'none' : e.some(([, k]) => !order(k).length) ? 'when' : ''; };
  const allKinds = plan => order(Object.values(plan || {}).flat());
  // the messages of a room and what was changed in its members, in one line of time
  const timeline = (posts, log) => { const out = [], l = [...(log || [])]; (posts || []).forEach(p => { while (l.length && new Date(l[0].at) <= new Date(p.at)) out.push({ log: l.shift() }); out.push({ post: p }); }); l.forEach(x => out.push({ log: x })); return out; };
  // before the oldest message on the screen nothing is known of the older ones: their events would stand there alone
  const logFrom = (posts, log, whole) => whole || !(posts || []).length ? log || [] : (log || []).filter(x => new Date(x.at) >= new Date(posts[0].at));
  return { KS, UNDER, SETS, setFor, order, mixed, groups, outside, toAgree, carried, bad, allKinds, timeline, logFrom };
})();
if (typeof module !== 'undefined' && module.exports) module.exports = C96;
