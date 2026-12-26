'use strict';
/* 0382: the rules due up to the end of January 2027 — what is counted and how, no screen (node app/tests/law82_test.js).
   units:   the guide of decision 3568 (hrsd.gov.sa/sites/default/files/2023-08/19082023.pdf, instruction 3): the time of one training unit by kind; the database holds the same (0382 train_units)
   sheet:   the yearly disclosure in the guide's order; what Waad does not hold is named, never filled by a guess
   bid:     the papers of Art. 15(1) of the regulation of the government tenders law (uqn.gov.sa/decisions-and-regulations/4002573) from the company's own documents
   wave:    e-invoicing wave 25 (zatca.gov.sa Wave25-E-invoicing): above 187,500 in any of 2022 to 2025; what is held here never proves the opposite */
const LAW82 = (() => {
  const n = v => v == null || v === '' ? null : +v, r2 = v => Math.round((v + Number.EPSILON) * 100) / 100;
  const KINDS = { course: 'دورة تدريبية', workshop: 'ورشة عمل', lecture: 'محاضرة أو ندوة', elearning: 'تدريب إلكتروني', study: 'دراسة يتحمل صاحب العمل تكاليفها', mentoring: 'برنامج إرشاد مهني', ojt: 'تدريب على رأس العمل', rotation: 'دوران أو تدوير وظيفي' };
  const BY_MEASURE = new Set(['study', 'ojt', 'rotation']);   // credit hours for a study, working days for the other two
  const units = (kind, hours, measure) => { const h = n(hours), m = n(measure);
    if (['course', 'workshop', 'lecture', 'mentoring'].includes(kind)) return h == null ? null : h / 2;
    if (kind === 'elearning') return h == null ? null : h / 4;
    if (kind === 'study') return m == null ? null : m * 2;
    return kind === 'ojt' || kind === 'rotation' ? (m == null ? null : m / 2.5) : null; };
  const MIN_UNITS = 8;

  // the sheet: d = the database's figures (train_disclosure), f = what the user filled in
  const sheet = (d, f = {}) => {
    const g = d.gaps || [], cnt = k => g.filter(x => x[k]).length, miss = [], need = (v, name) => { if (v == null) miss.push(name); return v; };
    const noHours = cnt('hours'), wagesAll = n(f.wages) != null ? n(f.wages) : d.pay && !(d.wage_gaps || []).length && +d.wages > 0 ? +d.wages : null;
    const p = d.plan || {}, budget = n(f.n_budget) != null ? n(f.n_budget) : p.n && !p.no_budget ? n(p.budget) : null, nw = n(f.n_wages), pct = (a, b) => a == null || !b ? null : r2(a * 100 / b);
    const now = {
      workers: [d.saudi, d.other], students: [need(n(f.st_s), 'st_s'), need(n(f.st_o), 'st_o')], graduates: [need(n(f.gr_s), 'gr_s'), need(n(f.gr_o), 'gr_o')],
      hours: +d.avg > 0 ? r2(+d.hours / +d.avg) : null, cost: n(d.cost), wages: need(wagesAll, 'wages'), pct: pct(n(d.cost), wagesAll) };
    const next = {
      workers: [need(n(f.n_wk_s), 'n_wk_s'), need(n(f.n_wk_o), 'n_wk_o')], students: [need(n(f.n_st_s), 'n_st_s'), need(n(f.n_st_o), 'n_st_o')], graduates: [need(n(f.n_gr_s), 'n_gr_s'), need(n(f.n_gr_o), 'n_gr_o')],
      budget: need(budget, 'n_budget'), wages: need(nw, 'n_wages'), pct: pct(budget, nw), kinds: need((f.n_kinds || '').trim() || (p.titles || []).map(x => x.t).join('، ') || null, 'n_kinds') };
    const fix = [noHours && ['hours', noHours], cnt('kind') && ['kind', cnt('kind')], cnt('measure') && ['measure', cnt('measure')], cnt('cost') && ['cost', cnt('cost')], g.filter(x => +x.open > 0).length && ['open', g.filter(x => +x.open > 0).length]].filter(Boolean);
    return { now, next, miss, fix }; };

  // Art. 15(1): [item, paper, when it is asked for (null = of everybody the law obliges)]
  const PAPERS = [[0, 'cr', null], [0, 'activity_licence', 'licence'], [1, 'zakat', null], [2, 'gosi', null], [3, 'chamber', null], [4, 'classification', 'classification'], [5, 'contractors', 'build'],
    [6, 'engineers', 'eng'], [7, 'sme', 'sme'], [8, 'saudization', null], [9, 'local_content', 'local'], [10, 'wage_cert', null]];
  const letter = (i, en) => en ? 'abcdefghijk'[i] : '\u0623\u0628\u062C\u062F\u0647\u0648\u0632\u062D\u0637\u064A\u0643'[i];   // the article's own lettering
  // a paper is good on its last day; the latest one of the whole company counts, a branch's own paper is only pointed at
  const bid = (docs, on, day) => PAPERS.filter(p => !p[2] || on[p[2]]).map(([l, k]) => {
    const mine = (docs || []).filter(d => d.doc_type === k), co = mine.filter(d => !d.branch_id).sort((a, b) => String(b.confirm_due || b.expiry_date || '').localeCompare(String(a.confirm_due || a.expiry_date || ''))), d = co[0];
    // the register: no end date under the law M/83 (Art. 11); the date of its next yearly confirmation comes first, then a date typed under the old law
    const st = d && k === 'cr' && (d.confirm_due || !d.expiry_date) ? (!d.confirm_due ? 'ask' : d.confirm_due < day ? 'confirm' : 'ok') : !d ? (mine.length ? 'branch' : 'missing') : !d.expiry_date ? 'nodate' : d.expiry_date < day ? 'expired' : 'ok';
    return { l, k, st, doc: d || null }; });
  const bidBad = rows => rows.filter(r => r.st !== 'ok' && r.st !== 'ask').length, bidReady = rows => rows.every(r => r.st === 'ok');   // «ask» is neither ready nor missing

  const W25 = { limit: 187500, start: '2027-02-01' };
  // over = the standard-rated sales alone pass the limit in a year; maybe = only with zero-rated ones; ask = nothing here settles it
  const wave = years => { const y = years || [], over = y.filter(x => +x.std > W25.limit).map(x => x.year), m = y.filter(x => +x.std + +(x.zero || 0) > W25.limit).map(x => x.year);
    return over.length ? { st: 'over', years: over } : m.length ? { st: 'maybe', years: m } : { st: 'ask', years: [] }; };
  return { KINDS, BY_MEASURE, MIN_UNITS, units, sheet, PAPERS, letter, bid, bidBad, bidReady, W25, wave };
})();
if (typeof module !== 'undefined') module.exports = LAW82;
