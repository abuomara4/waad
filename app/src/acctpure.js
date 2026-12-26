'use strict';
/* 0380: the rules of the auditor's appointment, as pure functions (test: app/tests/acctpure_test.js). Sources, read in full on 26 Dec 2026:
   Companies Law (laws.boe.gov.sa, a8376aea-1bc3-49d4-9027-aed900b555af) art. 17 to 20; its executive regulation (uqn.gov.sa/details?p=21325)
   art. 5 to 9. An answer names its article and is never a legal opinion: the page says «للتحقق مع مستشارك». */
const ACP = {
  LIM: { revenue: 10000000, assets: 10000000, staff: 49 },   // art. 7/1 of the regulation: micro or small = two of the three
  small(f) { if (!f || [f.revenue, f.assets, f.staff].some(v => v == null || v === '' || isNaN(+v))) return null;
    const met = [+f.revenue <= ACP.LIM.revenue, +f.assets <= ACP.LIM.assets, +f.staff <= ACP.LIM.staff]; return { met: met.filter(Boolean).length, each: met, ok: met.filter(Boolean).length >= 2 }; },
  /* a: { form: 'company' | 'partnership' | 'sole', legalPartners, articles, listed, debt, otherLaw, foreign, related, relatedSmall, first, now:{}, prev:{}, ten }
     → { r: 'yes' | 'no' | 'vote' | 'out' | 'more', why: [[article, reason]] } */
  need(a) {
    if (a.form === 'sole') return { r: 'out', why: [['18', 'sole']] };
    if (a.form === 'partnership') {
      const w = []; if (a.legalPartners) w.push(['19', 'legalPartners']); if (a.articles) w.push(['19', 'articles']);
      return w.length ? { r: 'yes', why: w } : { r: 'no', why: [['19', 'partnership']] };
    }
    const w = [];
    if (a.articles) w.push(['19/1', 'articles']); if (a.listed) w.push(['19/1', 'listed']); if (a.debt) w.push(['19/1', 'debt']); if (a.otherLaw) w.push(['19/1', 'otherLaw']);
    if (a.foreign) w.push(['19/1', 'foreign']); if (a.related && !a.relatedSmall) w.push(['19/1', 'related']);
    if (w.length) return { r: 'yes', why: w };
    const n = ACP.small(a.now), p = a.first ? null : ACP.small(a.prev);
    if (!n || (!a.first && n.ok && !p)) return { r: 'more', why: [] };
    if (!n.ok) return { r: 'yes', why: [['19/1', 'big']] };
    if (!a.first && !p.ok) return { r: 'yes', why: [['19/2', 'oneYear']] };
    if (a.ten) return { r: 'vote', why: [['19/3', 'ten']] };
    return { r: 'no', why: [['19/2', a.first ? 'smallFirst' : 'smallTwo']] };
  },
  // six months after the end of the year (art. 17/2): the same day, or the month's last when it has no such day
  addMonths(d, n) { const [y, m, x] = String(d).split('-').map(Number), t = new Date(Date.UTC(y, m - 1 + n, 1)), last = new Date(Date.UTC(t.getUTCFullYear(), t.getUTCMonth() + 1, 0)).getUTCDate();
    return `${t.getUTCFullYear()}-${String(t.getUTCMonth() + 1).padStart(2, '0')}-${String(Math.min(x, last)).padStart(2, '0')}`; },
  deposit(yearEnd) { return ACP.addMonths(yearEnd, 6); },
  // the last day a partner of 10% may ask in writing: 30 days before the year's end (art. 8 of the regulation)
  askBy(yearEnd) { const t = new Date(yearEnd + 'T00:00:00Z'); t.setUTCDate(t.getUTCDate() - 30); return t.toISOString().slice(0, 10); },
  // years in a row (art. 6): a stop shorter than two financial years does not start the count again. years = audited years, prior = years before the first
  run(years, prior = 0) { const ys = [...new Set(years.map(Number))].sort((a, b) => a - b); if (!ys.length) return 0;
    let n = 1 + (+prior || 0); for (let i = 1; i < ys.length; i++) n = ys[i] - ys[i - 1] > 2 ? 1 : n + 1; return n; },
  // kind: 'individual' (ten at most) | 'firm' (ten, to twenty with a recommendation or other offers) | 'partner' (ten)
  tenure(years, prior, kind) { const n = ACP.run(years, prior), max = kind === 'firm' ? 20 : 10;
    return { n, max, left: Math.max(0, max - n), s: n > max ? 'over' : kind === 'firm' && n > 10 ? 'renew' : n >= 9 && n <= 10 ? 'warn' : kind === 'firm' && n >= 19 ? 'warn' : 'ok' }; },
  // one office never keeps and audits the same year (art. 20/3); the server refuses it too
  clash(list, role, from, to) { return list.some(e => e.role !== role && (['owner_wait', 'sent', 'active'].includes(e.status) || e.accepted_at) && e.fy_from <= to && from <= e.fy_to); },
  balance(lines) { const d = Math.round(lines.reduce((s, l) => s + Math.round((+l.d || 0) * 100), 0)), c = Math.round(lines.reduce((s, l) => s + Math.round((+l.c || 0) * 100), 0)); return { d: d / 100, c: c / 100, ok: d === c && d > 0 }; }
};
if (typeof module !== 'undefined') module.exports = ACP;
