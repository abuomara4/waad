'use strict';
/* Accessibility of a page as it stands, run inside the browser by app/tests/a11y_scan.py (WCAG 2.1 A and AA, the checks a machine can make).
   Returns [{ rule, n, ex }]. Hidden elements are left out; contrast is measured on the real colours behind the text. */
window.a11yScan = root => {
  root = root || document;
  const out = {}, add = (rule, el, x) => { const o = out[rule] = out[rule] || { rule, n: 0, ex: [] }; o.n++; if (o.ex.length < 4) o.ex.push((el.id ? '#' + el.id : el.tagName.toLowerCase() + (typeof el.className === 'string' && el.className ? '.' + el.className.trim().split(/\s+/).slice(0, 2).join('.') : '')) + ' ' + (x || (el.textContent || '').trim().slice(0, 40))); };
  const shown = e => { if (!e.isConnected) return false; if (e.checkVisibility) { if (!e.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true })) return false; } const r = e.getBoundingClientRect(); return r.width > 0 && r.height > 0 && !e.closest('[aria-hidden=true],[inert]'); };
  const $ = s => [...root.querySelectorAll(s)].filter(shown);
  const text = id => id.split(/\s+/).map(i => (document.getElementById(i) || {}).textContent || '').join(' ');
  const inner = e => { let s = ''; e.childNodes.forEach(n => { if (n.nodeType === 3) s += n.nodeValue; else if (n.nodeType === 1 && n.getAttribute('aria-hidden') !== 'true') s += n.tagName === 'IMG' ? n.alt || '' : n.tagName === 'svg' ? (n.getAttribute('aria-label') || (n.querySelector('title') || {}).textContent || '') : n.getAttribute('aria-label') || inner(n); }); return s; };
  const name = e => (e.getAttribute('aria-labelledby') ? text(e.getAttribute('aria-labelledby')) : '') || e.getAttribute('aria-label') || (e.labels && [...e.labels].map(l => l.textContent).join(' ')) || (/^(INPUT|SELECT|TEXTAREA)$/.test(e.tagName) ? (/^(submit|button|reset)$/.test(e.type) ? e.value : '') : inner(e)) || e.title || e.placeholder || '';
  // 4.1.2, 2.4.4: every control has a name
  $('button,[role=button],summary').forEach(e => { if (!name(e).trim()) add('button-name', e); });
  $('a[href]').forEach(e => { if (!name(e).trim()) add('link-name', e, e.getAttribute('href')); });
  $('input:not([type=hidden]),select,textarea').forEach(e => { if (!name(e).trim()) add('field-name', e, e.name || e.type); });
  $('img').forEach(e => { if (!e.hasAttribute('alt')) add('image-alt', e, e.src.slice(-40)); });
  $('iframe').forEach(e => { if (!e.title) add('frame-title', e); });
  $('table').forEach(e => { if (e.rows.length > 1 && !e.querySelector('th') && e.getAttribute('role') !== 'presentation') add('table-header', e); });
  // 2.1.1: what answers a click answers a key
  $('[onclick],tr[data-row],[data-href]').forEach(e => { if (!/^(A|BUTTON|INPUT|SELECT|SUMMARY|LABEL|TEXTAREA)$/.test(e.tagName) && e.tabIndex < 0 && !e.querySelector('a[href],button')) add('click-no-key', e); });
  $('[tabindex]').forEach(e => { if (e.tabIndex > 0) add('tabindex-positive', e); });
  // roles and states
  $('[role=dialog],dialog[open]').forEach(e => { if (!name2(e)) add('dialog-name', e); }); function name2(e) { return (e.getAttribute('aria-label') || (e.getAttribute('aria-labelledby') && text(e.getAttribute('aria-labelledby'))) || '').trim(); }
  const ids = {}; root.querySelectorAll('[id]').forEach(e => { ids[e.id] = (ids[e.id] || 0) + 1; }); Object.entries(ids).forEach(([k, n]) => { if (n > 1 && root.querySelector(`[for="${CSS.escape(k)}"],[aria-labelledby~="${CSS.escape(k)}"]`)) add('duplicate-id', document.getElementById(k), k); });
  root.querySelectorAll('[aria-labelledby],[aria-describedby],[aria-controls]').forEach(e => { if (shown(e)) ['aria-labelledby', 'aria-describedby'].forEach(a => { const v = e.getAttribute(a); if (v && v.split(/\s+/).some(i => !document.getElementById(i))) add('aria-missing-id', e, a + '=' + v); }); });
  // the page: language, title, one main, headings in order
  if (root === document) { if (!document.documentElement.lang) add('html-lang', document.documentElement); if (!document.title.trim()) add('title', document.documentElement); if (!$('main,[role=main]').length) add('landmark-main', document.body, 'no main');
    const h = $('h1,h2,h3,h4,h5,h6'); if (!h.some(e => e.tagName === 'H1' || e.getAttribute('aria-level') === '1')) add('heading-h1', document.body, 'no h1'); h.reduce((p, e) => { const l = +e.tagName[1]; if (p && l > p + 1) add('heading-order', e, 'h' + p + ' → h' + l + ' ' + e.textContent.trim().slice(0, 30)); return l; }, 0);
    const v = document.querySelector('meta[name=viewport]'); if (v && /user-scalable\s*=\s*no|maximum-scale\s*=\s*1(\D|$)/.test(v.content)) add('zoom-blocked', v, v.content); }
  // 1.4.3: contrast
  const rgb = s => { const m = (s || '').match(/rgba?\(([^)]+)\)/); if (!m) return null; const p = m[1].split(/[\s,/]+/).map(Number); return [p[0], p[1], p[2], p.length > 3 ? p[3] : 1]; };
  const over = (a, b) => [0, 1, 2].map(i => a[i] * a[3] + b[i] * (1 - a[3])).concat(1), lum = c => { const f = c.slice(0, 3).map(v => { v /= 255; return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4; }); return 0.2126 * f[0] + 0.7152 * f[1] + 0.0722 * f[2]; };
  const back = e => { const st = []; for (let x = e; x; x = x.parentElement) { const c = getComputedStyle(x); if (c.backgroundImage !== 'none') return null; const b = rgb(c.backgroundColor); if (b && b[3] > 0) { st.push(b); if (b[3] === 1) break; } } let r = [255, 255, 255, 1]; if (st.length && st[st.length - 1][3] === 1) r = st.pop(); while (st.length) r = over(st.pop(), r); return r; };
  const seen = new Set(), w = document.createTreeWalker(root === document ? document.body : root, NodeFilter.SHOW_TEXT); let t;
  while ((t = w.nextNode())) { const e = t.parentElement; if (!/[\p{L}\p{N}]/u.test(t.nodeValue) || seen.has(e) || !e || /^(SCRIPT|STYLE|OPTION|NOSCRIPT)$/.test(e.tagName)) continue; seen.add(e); if (!shown(e) || e.closest('[disabled],[aria-disabled=true]')) continue;
    const c = getComputedStyle(e), f = rgb(c.color), b = back(e); if (!f || !b || f[3] === 0) continue; const a = lum(over(f, b)), d = lum(b), k = (Math.max(a, d) + 0.05) / (Math.min(a, d) + 0.05), px = parseFloat(c.fontSize), big = px >= 24 || (px >= 18.66 && +c.fontWeight >= 700);
    if (k < (big ? 3 : 4.5) - 0.01) add('contrast', e, k.toFixed(2) + ' ' + t.nodeValue.trim().slice(0, 30)); }
  return Object.values(out).sort((a, b) => b.n - a.n);
};
