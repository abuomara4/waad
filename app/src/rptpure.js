'use strict';
/* ===== 0304 report helpers, pure (tested in app/tests/reports_test.js, no browser needed): fiscal-year periods, the comparison period,
   Rasheed's reading of a management question (a period, «compared with», a customer or branch by name), grouping and totals for the
   custom report builder, gross margin, and the Power Query script for Power BI / Excel. Excluded from i18n/extract.py: the Arabic
   here is patterns to recognise, not text shown. ===== */
const RPX = (() => {
  const p2 = n => String(n).padStart(2, '0');
  const iso = (y, m, d) => `${y}-${p2(m)}-${p2(d)}`;
  const eom = (y, m) => { const d = new Date(Date.UTC(y, m, 0)); return iso(d.getUTCFullYear(), d.getUTCMonth() + 1, d.getUTCDate()); };   // m 1..12, may overflow
  const addM = (y, m, k) => { const t = y * 12 + (m - 1) + k; return [Math.floor(t / 12), t % 12 + 1]; };
  const addD = (d, k) => { const x = new Date(d + 'T00:00:00Z'); x.setUTCDate(x.getUTCDate() + k); return x.toISOString().slice(0, 10); };
  const ymd = d => [+d.slice(0, 4), +d.slice(5, 7), +d.slice(8, 10)];
  const fyEndOk = e => (e >= 1 && e <= 12 ? e : 12);

  // the fiscal year holding date d, for a year ending in month fyEnd (the server's fy_bounds, 0286)
  function fyBounds(d, fyEnd) {
    const e = fyEndOk(+fyEnd || 12), [y, m] = ymd(d), ye = y + (m > e ? 1 : 0);
    const [sy, sm] = addM(ye, e, -11);
    return [iso(sy, sm, 1), eom(ye, e)];
  }
  // the period of a kind holding date d: week (Sunday–Saturday) and month by the calendar; quarter, half and year by the fiscal year
  function period(kind, d, fyEnd) {
    const [y, m] = ymd(d);
    if (kind === 'day') return [d, d];
    if (kind === 'week') { const dow = new Date(d + 'T00:00:00Z').getUTCDay(), a = addD(d, -dow); return [a, addD(a, 6)]; }
    if (kind === 'month') return [iso(y, m, 1), eom(y, m)];
    const [fs] = fyBounds(d, fyEnd), [fy, fm] = ymd(fs), len = kind === 'quarter' ? 3 : kind === 'half' ? 6 : 12;
    const k = Math.floor(((y * 12 + m) - (fy * 12 + fm)) / len) * len, [sy, sm] = addM(fy, fm, k), [ey, em] = addM(sy, sm, len - 1);
    return [iso(sy, sm, 1), eom(ey, em)];
  }
  // the comparison period: the same period last year ('ly'), or the one just before of the same length; whole months compare with whole months
  function prevRange(from, to, cmp) {
    const [fy, fm, fd] = ymd(from), [ty, tm, td] = ymd(to);
    if (cmp === 'ly') return [iso(fy - 1, fm, Math.min(fd, +eom(fy - 1, fm).slice(8))), iso(ty - 1, tm, Math.min(td, +eom(ty - 1, tm).slice(8)))];
    if (fd === 1 && to === eom(ty, tm)) { const n = (ty * 12 + tm) - (fy * 12 + fm) + 1, [a, b] = addM(fy, fm, -n), [c, e] = addM(fy, fm, -1); return [iso(a, b, 1), eom(c, e)]; }
    const len = Math.round((Date.parse(to) - Date.parse(from)) / 864e5) + 1;
    return [addD(from, -len), addD(from, -1)];
  }
  const chg = (c, p) => (p == null || +p === 0 ? null : Math.round((+c - +p) / Math.abs(+p) * 1000) / 10);
  const margin = (rev, cost) => (+rev > 0 ? Math.round((+rev - +cost) / +rev * 1000) / 10 : null);

  // ---------- Rasheed: a management question → { from, to, label, cmp, explicit } (the text already normalised by AE.norm) ----------
  const MONTHS = [['يناير', 'جنوري', 'january', 'jan'], ['فبراير', 'فبرير', 'february', 'feb'], ['مارس', 'march', 'mar'], ['ابريل', 'april', 'apr'], ['مايو', 'may'],
    ['يونيو', 'يونيه', 'june', 'jun'], ['يوليو', 'يوليه', 'july', 'jul'], ['اغسطس', 'august', 'aug'], ['سبتمبر', 'september', 'sep', 'sept'], ['اكتوبر', 'october', 'oct'],
    ['نوفمبر', 'november', 'nov'], ['ديسمبر', 'december', 'dec']];
  const CMP = /(مقارنه|بالمقارنه|قارن|قارنها|مقابل|عن نفس|compared?|versus|vs)/;
  function askPeriod(n, today, fyEnd) {
    const s = ' ' + String(n || '') + ' ', cut = s.search(CMP), main = cut >= 0 ? s.slice(0, cut) : s, rest = cut >= 0 ? s.slice(cut) : '';
    const cmp = cut < 0 ? null : /(سنه|عام|year|السنه الماضيه|العام الماضي)/.test(rest) ? 'ly' : 'prev';
    const [y, m] = ymd(today), out = (from, to, label) => ({ from, to: to > today ? today : to, label, cmp, explicit: true });
    let x;
    // two dates (the normalised text has spaces where the dashes were)
    if ((x = main.match(/(\d{4})[- /](\d{1,2})[- /](\d{1,2})\D+(\d{4})[- /](\d{1,2})[- /](\d{1,2})/))) { const d1 = iso(+x[1], +x[2], +x[3]), d2 = iso(+x[4], +x[5], +x[6]); return out(d1 < d2 ? d1 : d2, d1 < d2 ? d2 : d1, 'range'); }
    if ((x = main.match(/(اخر|last|past) (\d{1,3}) ?(يوم|ايام|day|days)/))) return out(addD(today, 1 - +x[2]), today, 'lastDays:' + x[2]);
    if ((x = main.match(/(اخر|last|past) (\d{1,2}) ?(شهر|اشهر|شهور|month|months)/))) { const [a, b] = addM(y, m, 1 - +x[2]); return out(iso(a, b, 1), today, 'lastMonths:' + x[2]); }
    if (/ (اليوم|today) /.test(main)) return out(today, today, 'today');
    if (/ (امس|البارحه|yesterday) /.test(main)) { const d = addD(today, -1); return out(d, d, 'yesterday'); }
    if (/(الاسبوع الماضي|الاسبوع اللي فات|الاسبوع السابق|last week)/.test(main)) { const [a, b] = period('week', addD(today, -7), fyEnd); return out(a, b, 'lastWeek'); }
    if (/(هذا الاسبوع|الاسبوع هذا|this week)/.test(main)) { const [a] = period('week', today, fyEnd); return out(a, today, 'thisWeek'); }
    if (/(الشهر الماضي|الشهر اللي فات|الشهر السابق|last month)/.test(main)) { const [a, b] = addM(y, m, -1); return out(iso(a, b, 1), eom(a, b), 'lastMonth'); }
    if (/(الربع الماضي|الربع السابق|last quarter)/.test(main)) { const [a] = period('quarter', today, fyEnd), [p, q] = period('quarter', addD(a, -1), fyEnd); return out(p, q, 'lastQuarter'); }
    if (/(هذا الربع|الربع الحالي|this quarter)/.test(main)) { const [a] = period('quarter', today, fyEnd); return out(a, today, 'thisQuarter'); }
    if (/(السنه الماضيه|العام الماضي|السنه اللي فاتت|last year)/.test(main)) { const [a] = fyBounds(today, fyEnd), [p, q] = fyBounds(addD(a, -1), fyEnd); return out(p, q, 'lastYear'); }
    if (/(هذه السنه|هذي السنه|السنه هذي|هذا العام|العام الحالي|السنه الحاليه|من بدايه السنه|this year|year to date|ytd)/.test(main)) { const [a] = fyBounds(today, fyEnd); return out(a, today, 'thisYear'); }
    for (let i = 0; i < 12; i++) {
      const re = new RegExp('(^| )(' + MONTHS[i].join('|') + ')( (\\d{4}))?( |$)'); const mm = main.match(re);
      if (mm) { const yy = mm[4] ? +mm[4] : (i + 1 > m ? y - 1 : y); return out(iso(yy, i + 1, 1), eom(yy, i + 1), 'month:' + yy + '-' + p2(i + 1)); }
    }
    if ((x = main.match(/(سنه|عام|year) (\d{4})/))) { const yy = +x[2], e = fyEndOk(+fyEnd || 12), [a] = fyBounds(iso(yy, e, 1), fyEnd); return out(a, eom(yy, e), 'year:' + yy); }
    if (/(هذا الشهر|الشهر هذا|الشهر الحالي|this month)/.test(main)) return out(iso(y, m, 1), today, 'thisMonth');
    return { from: iso(y, m, 1), to: today, label: 'thisMonth', cmp, explicit: false };
  }
  // the record whose name appears in the question (the longest match wins; names under 3 letters are ignored)
  function findNamed(n, list, norm) {
    const s = ' ' + String(n || '') + ' '; let best = null, bl = 0;
    for (const x of list || []) for (const nm of [x.name, x.name_en, x.code]) {
      const k = norm(nm || ''); if (k.length < 3) continue;
      if (s.includes(' ' + k + ' ') && k.length > bl) { best = x; bl = k.length; }
    }
    return best;
  }

  // ---------- custom report builder: group by a column, sum the money columns, sort ----------
  function groupRows(rows, by, sums, label) {
    const m = new Map();
    for (const r of rows) { const k = label ? label(by, r[by]) : r[by] == null ? '' : String(r[by]);
      if (!m.has(k)) m.set(k, Object.assign({ _key: k, _n: 0 }, ...sums.map(s => ({ [s]: 0 }))));
      const g = m.get(k); g._n++; for (const s of sums) g[s] = Math.round((g[s] + (+r[s] || 0)) * 100) / 100; }
    return [...m.values()];
  }
  function sortRows(rows, key, dir) {
    if (!key) return rows.slice();
    const sg = dir === 'desc' ? -1 : 1;
    return rows.slice().sort((a, b) => { const x = a[key], y = b[key];
      if (x == null && y == null) return 0; if (x == null) return 1; if (y == null) return -1;
      const nx = typeof x === 'number' || (/^-?\d+(\.\d+)?$/.test(String(x)) && /^-?\d+(\.\d+)?$/.test(String(y)));
      return sg * (nx ? (+x - +y) : String(x).localeCompare(String(y), 'ar')); });
  }
  const totals = (rows, sums) => Object.fromEntries(sums.map(s => [s, Math.round(rows.reduce((a, r) => a + (+r[s] || 0), 0) * 100) / 100]));

  // ---------- Power Query (M) for Power BI and Excel: reads one resource of Waad's read API page by page ----------
  function pqScript(url, anon, resource) {
    const q = s => '"' + String(s).replace(/"/g, '""') + '"';
    return [
      '// Waad → Power BI / Excel (Power Query). Paste your key (waad_…) below; the key is read-only and limited to the scopes you chose.',
      'let',
      '    Key = "waad_PASTE_YOUR_KEY",',
      '    Resource = ' + q(resource) + ',',
      '    Page = (offset as number) => Json.Document(Web.Contents(' + q(url) + ', [RelativePath = "rest/v1/rpc/api_get",',
      '        Headers = [apikey = ' + q(anon) + ', #"Content-Type" = "application/json"],',
      '        Content = Json.FromValue([p_key = Key, p_resource = Resource, p_since = null, p_limit = 500, p_offset = offset])])),',
      '    Pages = List.Generate(() => Page(0), each _ <> null and List.Count(_[data]) > 0,',
      '        each if _[next_offset] = null then null else Page(_[next_offset]), each _[data]),',
      '    Rows = List.Combine(Pages),',
      '    Table = Table.FromRecords(Rows)',
      'in',
      '    Table'].join('\n');
  }
  return { fyBounds, period, prevRange, chg, margin, askPeriod, findNamed, groupRows, sortRows, totals, pqScript, addD };
})();
if (typeof module !== 'undefined') module.exports = RPX;
