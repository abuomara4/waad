'use strict';
/* ===== 0360: the periods of the Consumer Protection Law (CPL, uqn 4002491) and the Commercial Transactions Law (CTL, uqn 4002380), without the page
   (node tests: app/tests/consumer60_test.js). Dates are Riyadh calendar days written YYYY-MM-DD. The same rules are in SQL (0360); the test compares the two.
   Entry into force: each law says «after 180 days have passed from its publication» (CPL art. 76/2, published 2026-11-27; CTL art. 271, published 2026-11-13).
   The day of publication is not counted: day 180 is 2027-05-26 and 2027-05-12, and the law applies from the next day. ===== */
const CP6 = (() => {
  const CPL = '2027-05-27', CTL = '2027-05-13';
  const D = { rescind: 7, giveBack: 7, refund: 14, deliver: 15, recall: 7, report: 60, notice: 15, suit: 90, excess: 60, cheque: 180, warranty: 2, warrantyUsed: 1, warrantyService: 1 };
  const add = (d, n) => { const t = new Date(d + 'T12:00:00Z'); t.setUTCDate(t.getUTCDate() + n); return t.toISOString().slice(0, 10); };
  // the same day n years on; 29 February becomes the 28th, as Postgres does
  const years = (d, n) => { const y = +d.slice(0, 4) + n, leap = (y % 4 === 0 && y % 100 !== 0) || y % 400 === 0; return String(y).padStart(4, '0') + (d.slice(5) === '02-29' && !leap ? '-02-28' : d.slice(4)); };
  const days = (a, b) => Math.round((Date.parse(b + 'T12:00:00Z') - Date.parse(a + 'T12:00:00Z')) / 864e5);
  // the calendar day in Riyadh of a moment (UTC+3, no summer time)
  const riyadh = at => new Date(new Date(at).getTime() + 3 * 36e5).toISOString().slice(0, 10);
  const from = (law, early) => { const f = law === 'ctl' ? CTL : CPL; return early && early < f ? early : f; };
  const on = (law, day, early) => !!day && day >= from(law, early);
  // art. 1: the company's own choice, else a VAT number is a hint of a trader
  const buyer = p => !p ? 'consumer' : p.buyer_type || (String(p.vat_no || '').trim() ? 'business' : 'consumer');
  const warrantyEnd = (delivered, service, usedYear) => years(delivered, service || usedYear ? 1 : 2);
  // arts. 37 and 13 of the E-Commerce Law: the last day to rescind; null = goods not received yet, the right is open
  const rescindEnd = (kind, contract, received) => kind === 'service' ? add(contract, D.rescind) : received ? add(received, D.rescind) : null;
  // a rescission on a day: what is due next. The seller may hold the money until the goods or the proof of sending arrive (art. 39/2)
  const rsc = (r, today) => {
    if (r.status !== 'open') return { s: r.status };
    if (!r.refund_due) return { s: 'nodate' };
    const waits = !!r.goods_due && !r.goods_back_on && !r.goods_proof_on, left = days(today, r.refund_due);
    if (waits) return today > r.goods_due ? { s: 'goods_late', left } : { s: 'goods', left: days(today, r.goods_due) };
    return left < 0 ? { s: 'late', left } : left <= 5 ? { s: 'soon', left } : { s: 'ok', left };
  };
  // the day an order must be delivered: what was agreed, else 15 days from the contract
  const deliverBy = (contract, agreed) => agreed || add(contract, D.deliver);
  const recall = (found, told, today) => { const due = add(found, D.recall); return { due, late: told ? told > due : today > due, left: days(today, due), told: !!told }; };
  // the last day to notify and the last day the claim is heard, between traders (CTL 58, 59); t = what was agreed otherwise
  const trade = (kind, delivered, t) => { t = t || {}; if (t.waived) return { notify: null, suit: null };
    return { notify: kind === 'hidden' ? null : add(delivered, +t.notice_days || D.notice),
      suit: kind === 'hidden' ? (t.hidden_days ? add(delivered, +t.hidden_days) : years(delivered, 1)) : add(delivered, +t.suit_days || (kind === 'excess' ? D.excess : D.suit)) }; };
  const claim = (c, today) => {
    if (c.status !== 'open') return { s: c.status };
    if (!c.notify_by && !c.suit_by) return { s: 'nodate' };
    if (!c.notified_on && c.notify_by) { const l = days(today, c.notify_by); return l < 0 ? { s: 'missed', left: l } : { s: 'notify', left: l }; }
    if (c.notified_on && c.notify_by && c.notified_on > c.notify_by) return { s: 'told_late', left: days(today, c.suit_by) };
    const l = days(today, c.suit_by); return l < 0 ? { s: 'expired', left: l } : { s: 'suit', left: l };
  };
  // CTL 243: 180 days from the date written on the cheque; only cheques dated from the law's day
  const chequeBy = (date, early) => on('ctl', date, early) ? add(date, D.cheque) : null;
  const EX_CPL = ['done_service', 'custom', 'press', 'digital', 'opened_media', 'dated_service'], EX_ECL = ['perishable', 'health', 'mixed', 'ecl_travel', 'auction', 'volatile'];
  const exempt = (k, cpl) => !!k && (cpl ? EX_CPL.includes(k) : k !== 'done_service' && (EX_CPL.includes(k) || EX_ECL.includes(k)));
  return { CPL, CTL, D, add, years, days, riyadh, from, on, buyer, warrantyEnd, rescindEnd, rsc, deliverBy, recall, trade, claim, chequeBy, EX_CPL, EX_ECL, exempt };
})();
if (typeof module !== 'undefined') module.exports = CP6;
