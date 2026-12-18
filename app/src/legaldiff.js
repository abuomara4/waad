/* ===== contract text comparison (0291) — pure, no screen code (tests: node app/tests/legaldiff_test.js) =====
   diff(a, b): the word-level difference between two texts as runs [['=', text], ['-', removed], ['+', added]].
   Words and spaces are tokens; a run of spaces counts as one space (a new line stays a new line), so re-wrapping a paragraph is
   not a change. The common start and end are cut first; the middle is a longest-common-subsequence table. A middle too large for
   the browser (over 4 million cells) is shown as one removal and one addition instead of freezing the page.
   stats(runs): words removed / added. html(runs, esc): <del> / <ins> marks for the screen and print. */
const LegalDiff = (() => {
  const MAX = 4e6;
  const tok = s => (String(s == null ? '' : s).replace(/\r\n?/g, '\n').match(/\s+|[^\s]+/g) || []).map(t => /^\s+$/.test(t) ? (t.includes('\n') ? '\n' : ' ') : t);
  function push(out, t, s) { const l = out[out.length - 1]; if (l && l[0] === t) l[1] += s; else out.push([t, s]); }
  function diff(a, b) {
    const A0 = tok(a), B0 = tok(b), out = [];
    let p = 0; while (p < A0.length && p < B0.length && A0[p] === B0[p]) p++;
    let ea = A0.length, eb = B0.length; while (ea > p && eb > p && A0[ea - 1] === B0[eb - 1]) { ea--; eb--; }
    if (p) push(out, '=', A0.slice(0, p).join(''));
    const A = A0.slice(p, ea), B = B0.slice(p, eb), n = A.length, m = B.length;
    if (n * m > MAX) { if (n) push(out, '-', A.join('')); if (m) push(out, '+', B.join('')); }
    else if (n || m) {
      const W = m + 1, L = new Uint32Array((n + 1) * W);
      for (let i = n - 1; i >= 0; i--) for (let j = m - 1; j >= 0; j--) L[i * W + j] = A[i] === B[j] ? L[(i + 1) * W + j + 1] + 1 : Math.max(L[(i + 1) * W + j], L[i * W + j + 1]);
      let i = 0, j = 0;
      while (i < n && j < m) {
        if (A[i] === B[j]) { push(out, '=', A[i]); i++; j++; }
        else if (L[(i + 1) * W + j] >= L[i * W + j + 1]) push(out, '-', A[i++]);
        else push(out, '+', B[j++]);
      }
      while (i < n) push(out, '-', A[i++]);
      while (j < m) push(out, '+', B[j++]);
    }
    if (ea < A0.length) push(out, '=', A0.slice(ea).join(''));
    return out;
  }
  const words = s => (s.match(/[^\s]+/g) || []).length;
  function stats(runs) { let removed = 0, added = 0; runs.forEach(([t, s]) => { if (t === '-') removed += words(s); if (t === '+') added += words(s); }); return { removed, added, same: !runs.some(([t]) => t !== '=') }; }
  function html(runs, esc) {
    return runs.map(([t, s]) => t === '=' ? esc(s) : t === '-' ? `<del style="background:rgba(220,38,38,.16);text-decoration:line-through">${esc(s)}</del>`
      : `<ins style="background:rgba(22,163,74,.18);text-decoration:none;border-bottom:2px solid rgba(22,163,74,.6)">${esc(s)}</ins>`).join('');
  }
  return { diff, stats, html, tok };
})();
if (typeof module !== 'undefined') module.exports = LegalDiff;
