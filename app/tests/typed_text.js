'use strict';
/* G32: what people typed (titles, resolutions, names, notes…) must not go through the translator, which rebuilt an Arabic sentence
   from the words it knows («الموافقة على فتح فرع الدمام» → «Approval For branch opened Dammam»). core.js has two marks for it:
     uT(v)  typed text: shown as written, or under the English name its owner gave it (learnName)
     uN(v)  a name or note that may also be one of Waad's own (a default account, «قيد تلقائي»): translated only when the
            dictionary knows the whole of it, never word by word
   This file reads every source file with the parser that ships inside Node (no package to install) and lists the places that put
   such a field on the screen without a mark:
     node --expose-internals app/tests/typed_text.js            the list, exit 1 when it is not empty (CI)
     node --expose-internals app/tests/typed_text.js --fix      writes the marks
     node --expose-internals app/tests/typed_text.js --all      every marked and unmarked place, for a review by eye
   A place that is not typed text (a label written in the code) gets the comment  nt-ok  on its line or an entry in OK below. */
const fs = require('fs'), path = require('path');
let acorn; try { acorn = require('internal/deps/acorn/acorn/dist/acorn'); if (typeof acorn.parse !== 'function') throw new Error('no parse'); } catch (e) {
  console.error('typed_text.js cannot check anything: the parser inside Node is not reachable in Node ' + process.version + '. Run it as «node --expose-internals app/tests/typed_text.js» with the Node version pinned in .github/workflows/deploy.yml (' + e.message.split('\n')[0] + ')'); process.exit(1); }
const SRC = path.join(__dirname, '..', 'src');
const HARD = new Set(('title subject resolution body description agenda minutes summary scope purpose terms comment comments reply response lesson details detail '
  + 'text desc about answer full_name party customer supplier employee emp item project person who by_name approved_by_name approved_name requester_name requested_name prepared_name decided_name '
  + 'decided_by_name created_by_name maker_name contact_name from_name to_name counterparty prospect contact driver landlord agent firm assignee decision action_plan root_cause impact evidence remedy').split(' '));
const SOFT = new Set('name label place location address area owner_name note notes reason memo job job_title dept department branch warehouse unit category cat account shift profession activity decide_note decision_note void_reason review_note done_note reject_note fail_reason'.split(' '));
const SKIP_FILE = /^(i18n_|assistant|ics\.|help_lib|guide_lib|forms_lib|laws|qr|jsqr|numpure|cpm|words|whatif|cvmatch|dpa_text|receipt_text)/;
// titles Waad itself writes in some tables (the violations list, a department's tasks for a new employee): the whole phrase is translated
const SEEDED = { 'penalties.js': ['title', 'description'], 'hrx.js': ['title'], 'onboarding.js': ['title'], 'hrt75.js': ['text'], 'supply8.js': ['text'], 'report.js': ['job'], 'predict.js': ['job', 'department'] };
const OK = {};   // file: ['x.title', '*.title'] shown through the translator on purpose
const SINK = { esc: [0], opt: [1], modal: [0], toast: [0], confirmBox: [0, 1], kpi: [0, 1], dlg: [0] };
const QUIET = new Set(['tr', 'uT', 'uN', 'fdate', 'saT', 'money', 'moneyN', 'moneyP', 'r2', 'n0', 'nums', 'encodeURIComponent', 'escN', 'xClean', 'trTo', 'xT', 'parseInt', 'Number', 'pairLbl']);
const CMP = new Set(['===', '!==', '==', '!=', '<', '>', '<=', '>=', 'in', 'instanceof']);
const TESTS = new Set(['length', 'includes', 'startsWith', 'endsWith', 'indexOf', 'match', 'test', 'search', 'localeCompare', 'some', 'every', 'find', 'filter', 'findIndex', 'has', 'sort']);

function scan(file, src) {
  const ast = acorn.parse(src, { ecmaVersion: 'latest', sourceType: 'script', allowReturnOutsideFunction: true }), out = [];
  // the HTML before an expression of a template: inside an attribute only title / placeholder / aria-label are read by the translator
  const ctxOf = (tpl, i) => { let h = ''; for (let k = 0; k <= i; k++) h += tpl.quasis[k].value.raw + (k < i ? '\u0001' : ''); const lt = h.lastIndexOf('<'), gt = h.lastIndexOf('>');
    if (lt > gt) { const at = h.slice(lt).match(/([\w:-]+)=(?:"[^"]*|'[^']*)$/); return at ? (/^(title|placeholder|aria-label)$/.test(at[1]) ? 'text' : 'skip') : 'skip'; }
    const tag = h.slice(lt, gt + 1); if (/^<(textarea|script|style)\b/.test(tag) || (/\bdata-nt\b/.test(tag) && !/^<\//.test(tag))) return 'skip'; return 'text'; };
  const soft = SEEDED[file] || [];
  const take = (n, w = n) => { const f = n.property.name, k = SOFT.has(f) || (HARD.has(f) && soft.includes(f)) ? 'uN' : HARD.has(f) ? 'uT' : null; if (k) out.push({ start: w.start, end: w.end, f, k, src: src.slice(w.start, w.end) }); };
  const prop = n => n.type === 'MemberExpression' && !n.computed && n.property.type === 'Identifier' ? n.property.name : null;
  // the values an expression can show
  const vals = n => { if (!n) return;
    switch (n.type) {
      case 'MemberExpression': if (prop(n)) take(n); return;
      case 'ChainExpression': if (n.expression.type === 'MemberExpression' && prop(n.expression)) take(n.expression); return;
      case 'LogicalExpression': if (n.operator !== '&&') vals(n.left); vals(n.right); return;
      case 'ConditionalExpression': vals(n.consequent); vals(n.alternate); return;
      case 'BinaryExpression': if (!CMP.has(n.operator)) { vals(n.left); vals(n.right); } return;
      case 'TemplateLiteral': n.expressions.forEach((e, i) => { if (ctxOf(n, i) !== 'skip') vals(e); }); return;
      case 'ArrayExpression': n.elements.forEach(vals); return;
      case 'ArrowFunctionExpression': if (n.body.type !== 'BlockStatement') vals(n.body); return;
      case 'CallExpression': { const c = n.callee;
        if (c.type === 'Identifier') { if (c.name === 'String' || c.name === 'dash') n.arguments.forEach(vals); return; }
        const m = prop(c); if (m && !TESTS.has(m)) { 
          if (/^(slice|trim|substring|replace)$/.test(m)) { let o = c.object;   // the mark goes round the shortened text, not inside it
            while (o) { if (o.type === 'CallExpression' && o.callee.name === 'String') o = o.arguments[0]; else if (o.type === 'LogicalExpression' && o.operator === '||') o = o.left; else if (o.type === 'CallExpression' && o.callee.type === 'MemberExpression' && /^(slice|trim|substring|replace)$/.test(prop(o.callee))) o = o.callee.object; else break; }
            if (o && prop(o)) take(o, n); else vals(c.object); }
          else if (/^(join|filter|reverse)$/.test(m)) vals(c.object); else if (m === 'map') n.arguments.forEach(vals); }
        return; }
      default: return; } };
  const walk = (n, ctx) => {
    if (!n || typeof n.type !== 'string') return;
    if (n.type === 'TemplateLiteral') { n.expressions.forEach((e, i) => { const c = ctxOf(n, i); walk(e, c === 'skip' ? 'skip' : ctx === 'skip' ? 'skip' : 'text'); }); return; }
    if (n.type === 'CallExpression' && n.callee.type === 'Identifier' && SINK[n.callee.name] && !(ctx === 'skip' && n.callee.name === 'esc')) for (const i of SINK[n.callee.name]) vals(n.arguments[i]);
    // the usual «the English name, else the Arabic one»: (LANG === 'en' && x.name_en) || x.name
    if (ctx !== 'skip' && n.type === 'LogicalExpression' && n.operator === '||' && n.left.type === 'LogicalExpression' && /LANG === 'en'/.test(src.slice(n.left.start, n.left.end))) vals(n.right);
    for (const k in n) { if (k === 'type' || k === 'start' || k === 'end') continue; const v = n[k]; if (Array.isArray(v)) v.forEach(x => x && x.type && walk(x, x.type.includes('Function') ? '' : ctx)); else if (v && v.type) walk(v, n.type.includes('Function') ? '' : ctx); }
  };
  walk(ast, '');
  const seen = new Set(); return out.filter(x => !seen.has(x.start) && seen.add(x.start)).map(x => Object.assign(x, { line: src.slice(0, x.start).split('\n').length })).sort((a, b) => a.start - b.start);
}
const okAt = (file, x, lines) => /\bnt-ok\b/.test(lines[x.line - 1]) || (OK[file] || []).some(p => p === x.src || p === '*.' + x.f);
if (require.main === module) {
  const fix = process.argv.includes('--fix'), all = process.argv.includes('--all'), only = process.argv.slice(2).filter(a => !a.startsWith('--')); let n = 0;
  for (const f of fs.readdirSync(SRC).filter(f => f.endsWith('.js') && !SKIP_FILE.test(f) && (!only.length || only.includes(f)))) {
    const p = path.join(SRC, f); let s = fs.readFileSync(p, 'utf8'); const lines = s.split('\n'), hits = scan(f, s).filter(x => !okAt(f, x, lines)); if (!hits.length) continue;
    n += hits.length;
    if (all) for (const x of hits) console.log(`${f}:${x.line}\t${x.k}\t${x.src}`);
    else if (fix) { for (const x of hits.slice().reverse()) s = s.slice(0, x.start) + x.k + '(' + s.slice(x.start, x.end) + ')' + s.slice(x.end); fs.writeFileSync(p, s); }
    else if (n <= 60) hits.slice(0, 5).forEach(x => console.log(`${f}:${x.line} ${x.src}  → ${x.k}(${x.src})`)); }
  if (fix || all) console.error(n + (fix ? ' marked' : ' places'));
  else { console.log(n ? `typed text without a mark: ${n} places (node --expose-internals app/tests/typed_text.js --fix)` : 'typed text: every place that shows it is marked'); process.exit(n ? 1 : 0); }
}
module.exports = { scan };
