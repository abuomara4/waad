'use strict';
/* A form inside a form (I7, trial round 3): modal() is itself a form, so the browser drops a <form> written in its body: the button closed the
   window and nothing was saved, nothing was said. The same for a <button> without a type in a window: it submits the window, which closes.
   This reads every source file with the parser inside Node (as typed_text.js) and lists, for every window and every function that opens one with
   the text it is given: a <form> or a button without type in its body, also when the text comes from a constant, from a function that returns
   it, or is written into the window after it opened.
     node --expose-internals app/tests/form_nest.js        exit 1 when the list is not empty (CI)
   And a window that closes before its saving is done: in onOk (or the function given to an opener that awaits it) a db.rpc / ins / upd / del that is
   neither awaited nor returned: a refusal would never be shown.
   A button meant to send the window's own form says so with type="submit". */
const fs = require('fs'), path = require('path');
let acorn; try { acorn = require('internal/deps/acorn/acorn/dist/acorn'); if (typeof acorn.parse !== 'function') throw 0; } catch (e) { console.error('form_nest.js: run it as «node --expose-internals app/tests/form_nest.js» with the Node version of the workflow'); process.exit(2); }
const SKIP = /^(i18n_|assistant_|help_lib|guide_lib|forms_lib|qr|numpure|words)/;
const kids = n => { const o = []; for (const k in n) { if (k === 'parent') continue; const v = n[k]; if (Array.isArray(v)) v.forEach(x => x && x.type && o.push(x)); else if (v && v.type) o.push(v); } return o; };
const isFn = n => /Function/.test(n.type);
function bad(html) {   // html with \u0001 where a value goes
  const o = []; if (/<form\b/i.test(html)) o.push('<form>');
  for (const m of html.matchAll(/<button\b[^>]*>?/gi)) if (!/\btype=/.test(m[0]) && !/\u0001/.test(m[0].replace(/"[^"]*"/g, ''))) o.push(m[0].slice(0, 60));
  return o;
}
function scan(files) {   // { name: source } → [{ file, line, what }]
  const asts = {}, fns = {}, out = [], opens = { modal: new Set([1]) };
  for (const [f, src] of Object.entries(files)) { const a = acorn.parse(src, { ecmaVersion: 'latest', allowReturnOutsideFunction: true }); asts[f] = a;
    (function w(n, p) { n.parent = p; if (n.type === 'FunctionDeclaration' && n.id) (fns[n.id.name] = fns[n.id.name] || []).push(n); if (n.type === 'VariableDeclarator' && n.init && isFn(n.init) && n.id.type === 'Identifier') (fns[n.id.name] = fns[n.id.name] || []).push(n.init); kids(n).forEach(c => w(c, n)); })(a, null); }
  const pnames = fn => fn.params.map(p => p.type === 'AssignmentPattern' ? p.left.name : p.name);
  // the nearest declaration of a name above a place: a value, a function or a parameter
  const find = (n, name) => { for (let s = n.parent; s; s = s.parent) {
    if (isFn(s)) { const i = pnames(s).indexOf(name); if (i >= 0) return { param: i, fn: s }; }
    if (s.type === 'BlockStatement' || s.type === 'Program') for (const st of s.body) { const ds = st.type === 'VariableDeclaration' ? st.declarations : []; const d = ds.find(x => x.id.type === 'Identifier' && x.id.name === name); if (d) return { init: d.init, decl: d };
      if (st.type === 'FunctionDeclaration' && st.id.name === name) return { fnd: st }; } } return null; };
  // what a piece of code writes on the page; params it takes from its own caller are reported through onParam
  const texts = (n, onParam, depth = 0, seen = new Set()) => { const o = []; if (!n || depth > 7 || seen.has(n)) return o; seen.add(n); const go = x => o.push(...texts(x, onParam, depth, seen));
    switch (n.type) {
      case 'TemplateLiteral': o.push(n.quasis.map(q => q.value.cooked).join('\u0001')); n.expressions.forEach(go); return o;
      case 'Literal': if (typeof n.value === 'string') o.push(n.value); return o;
      case 'ConditionalExpression': go(n.consequent); go(n.alternate); return o;
      case 'BinaryExpression': if (n.operator === '+') { go(n.left); go(n.right); } return o;
      case 'LogicalExpression': go(n.left); go(n.right); return o;
      case 'AwaitExpression': go(n.argument); return o;
      case 'Identifier': { const d = find(n, n.name); if (!d) return o; if (d.param != null) { onParam && onParam(d.fn, d.param); return o; } if (d.init && !isFn(d.init)) o.push(...texts(d.init, onParam, depth + 1, seen)); return o; }
      case 'ArrowFunctionExpression': case 'FunctionExpression': case 'FunctionDeclaration': { if (n.body.type !== 'BlockStatement') { go(n.body); return o; }
        (function r(x) { if (x.type === 'ReturnStatement') { go(x.argument); return; } if (x !== n.body && isFn(x)) return; kids(x).forEach(r); })(n.body); return o; }
      case 'CallExpression': { const c = n.callee;
        if (c.type === 'Identifier') { if (['esc', 'tr', 'inp', 'opt', 'money', 'fdate'].includes(c.name)) return o; const d = find(n, c.name), t = d ? (d.fnd ? [d.fnd] : d.init && isFn(d.init) ? [d.init] : []) : fns[c.name] || [];
          n.arguments.forEach(a => a.type !== 'Identifier' && go(a)); if (!opens[c.name]) t.forEach(f => o.push(...texts(f, null, depth + 1, seen))); return o; }
        if (c.type === 'MemberExpression') { if (/^(map|join|concat|filter|slice|flatMap)$/.test(c.property.name)) { go(c.object); n.arguments.forEach(a => (isFn(a) || c.property.name === 'concat') && go(a)); } else if (c.object.type !== 'Identifier') go(c.object); } return o; }
      case 'ArrayExpression': n.elements.forEach(e => e && go(e)); return o;
      default: return o; } };
  const nameOf = fn => fn.id ? fn.id.name : fn.parent.type === 'VariableDeclarator' && fn.parent.id.type === 'Identifier' ? fn.parent.id.name : null;
  const openerOf = (n) => { if (n.type !== 'CallExpression' || n.callee.type !== 'Identifier') return null; return opens[n.callee.name] || null; };
  const all = cb => { for (const [f, a] of Object.entries(asts)) (function w(n) { cb(n, f); kids(n).forEach(w); })(a); };
  // functions that hand a parameter on to a window become openers themselves
  for (let grew = true, k = 0; grew && k < 6; k++) { grew = false; all(n => { const at = openerOf(n); if (!at) return; for (const i of at) if (n.arguments[i]) texts(n.arguments[i], (fn, p) => { const nm = nameOf(fn); if (!nm || !fns[nm]) return; if (!opens[nm]) opens[nm] = new Set(); if (!opens[nm].has(p)) { opens[nm].add(p); grew = true; } }); }); }
  const add = (n, f, arg, how) => { const bs = [...new Set(texts(arg, null).flatMap(bad))]; if (bs.length) out.push({ file: f, line: files[f].slice(0, n.start).split('\n').length, what: how + bs.join(' , ') }); };
  const isWin = n => { let r = false; (function w(x) { if (r) return; if (x.type === 'Identifier') { const d = find(x, x.name), i = d && d.init; if (i && (openerOf(i) || (i.type === 'AwaitExpression' && openerOf(i.argument)))) r = true; } if (!isFn(x)) kids(x).forEach(w); })(n); return r; };
  all((n, f) => { const at = openerOf(n); if (at) for (const i of at) if (n.arguments[i]) add(n, f, n.arguments[i], '');
    if (n.type === 'AssignmentExpression' && n.left.type === 'MemberExpression' && n.left.property.name === 'innerHTML' && isWin(n.left.object)) add(n, f, n.right, 'later: ');
    if (n.type === 'CallExpression' && n.callee.type === 'MemberExpression' && n.callee.property.name === 'insertAdjacentHTML' && isWin(n.callee.object)) add(n, f, n.arguments[1], 'later: '); });
  const SAVES = /^(rpc|ins|upd|del)$/;
  all((n, f) => { if (n.type !== 'Property' || n.key.name !== 'onOk' && !(n.key.name || '').startsWith('onOk') || !isFn(n.value)) return; lost(n.value, f); });
  all((n, f) => { if (openerOf(n)) n.arguments.forEach(a => isFn(a) && a.params.length <= 2 && lost(a, f)); });
  function lost(fn, f) { (function w(x) { if (x !== fn && isFn(x)) return;
    if (x.type === 'ExpressionStatement') { let e = x.expression, done = false; while (e && (e.type === 'CallExpression' || e.type === 'MemberExpression' || e.type === 'LogicalExpression')) {
        if (e.type === 'LogicalExpression') { e = e.right; continue; }
        if (e.type === 'CallExpression' && e.callee.type === 'MemberExpression') { if (e.callee.property.name === 'catch') done = true; if (e.callee.object.name === 'db' && SAVES.test(e.callee.property.name)) { if (!done) out.push({ file: f, line: files[f].slice(0, x.start).split('\n').length, what: 'not awaited: ' + files[f].slice(x.start, x.start + 80) }); return; } }
        e = e.type === 'CallExpression' ? e.callee : e.object; } }
    kids(x).forEach(w); })(fn); }
  const seen = new Set(); return out.filter(x => !seen.has(x.file + x.line + x.what) && seen.add(x.file + x.line + x.what));
}
// it finds what it is for, and leaves a right window alone
const T = s => scan({ 'a.js': s }).length, ok = [
  T("function modal(t, b) {} function x() { modal('a', `<form id=\"f\"></form>`); }") === 1, T("function modal(t, b) {} const w = (a, b) => modal(a, b); w('a', '<button class=\"btn\">x</button>');") === 1,
  T("function modal(t, b) {} const h = () => `<form></form>`; modal('a', `<div>${h()}</div>`);") === 1, T("function modal(t, b) {} function x() { const d = modal('a', ''); $('#q', d).innerHTML = `<form></form>`; }") === 1,
  T("function modal(t, b) {} modal('a', `<button type=\"button\" class=\"btn\">x</button>`); page.innerHTML = `<form></form>`;") === 0,
  T("function modal(t, b, o) {} modal('a', '', { onOk: async f => { db.rpc('x', f); } });") === 1, T("function modal(t, b, o) {} modal('a', '', { onOk: async f => { await db.rpc('x', f); db.rpc('y').catch(() => {}); } });") === 0];
if (ok.includes(false)) { console.error('form_nest.js does not see what it should: ' + ok); process.exit(2); }
const SRC = path.join(__dirname, '..', 'src'), files = {}; for (const f of fs.readdirSync(SRC).filter(f => f.endsWith('.js') && !SKIP.test(f))) files[f] = fs.readFileSync(path.join(SRC, f), 'utf8');
const r = scan(files); r.slice(0, 60).forEach(x => console.log(`${x.file}:${x.line}  ${x.what}`));
console.log(r.length ? `windows that may lose what is saved: ${r.length} places` : 'windows: no form inside another, every button has its type, every saving is waited for'); process.exit(r.length ? 1 : 0);
