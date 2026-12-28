/* ===== «مساعد وعد» on the website (site/build.py appends this to the engine as site/assistant.js; loaded only when a
   visitor opens it). Answers from the site's own texts (window.AKB: FAQ, pages, knowledge centre); prices are the engine's
   PLANS (keep in sync with migration 0242 and the pricing page). Nothing is sent anywhere. ===== */
(function () {
  var EQ = false, lastE = false;   // a question typed in English is answered in English on the Arabic page too
  var en = function () { return EQ || document.documentElement.lang !== 'ar'; };   // the five more languages have no texts here: English, not Arabic
  // the page may sit one folder down (/en/, /ur/ …): the system and the knowledge articles (Arabic + English only) are not beside it
  var ROOT = window.WAAD_ROOT || '', APP = window.WAAD_APP || 'app/', XL = !/^(ar|en)$/.test(document.documentElement.lang);
  var url = function (u) { return /^https?:/.test(u) ? u : u.indexOf('app/') === 0 ? APP + u.slice(4) : XL && /^[a-z0-9-]+\.html/.test(u) && !/^(index|contact|pricing|request)\.html/.test(u) ? ROOT + 'en/' + u : /^[a-z]+\//.test(u) ? ROOT + u : u; };
  var W = function (ar, e) { return en() ? e : ar; };
  var T = function (p) { return Array.isArray(p) ? (en() ? p[1] || p[0] : p[0] || p[1]) : (p || ''); };
  // the official Saudi riyal sign left of the number, as on the pricing page
  var SAR = function (n) { return '\u2066\u20C1 ' + Number(n).toLocaleString('en') + '\u2069'; };
  var esc = function (s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); };
  var docs = (window.AKB || []).map(function (d) { var x = AE.docText(d); return Object.assign({}, d, { tt: d.t, xx: x, t: d.t[0] + ' ' + d.t[1], k: d.k || '', x: x[0] + ' ' + x[1] }); });
  var M = window.AKM;
  var ix = AE.index(docs), log = [];
  // the engine's helpers in this page's language: W a pair, T a text, F a sentence with figures, M an amount
  var E = { W: W, T: T, SAR: SAR, day: new Date(Date.now() + 3 * 3600e3).toISOString().slice(0, 10), M: function (v) { return Number(v).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 }); },
    F: function (ar, e) { var v = [].slice.call(arguments, 2); return AE.cnt((en() ? e : ar).replace(/\{(\d)\}/g, function (_, i) { return v[+i]; }), en()); } };
  var C = {};   // the thread of the talk: a follow-up question is completed from the one before
  // a topic by its name (kb/rasheed.py): from a button of «which one do you mean?», or when the second reader is sure
  var TOPIC = {}; docs.forEach(function (d) { if (d.c === 'k') TOPIC['fact:' + d.i] = d; });
  // a button shows the topic's real title: the heading, with its guide's name when the heading alone says little
  function title(id) { if (M.a && M.a[id]) return T(M.a[id]); var d = TOPIC[id]; if (!d) return id === 'price:all' ? W('أسعار وعد وباقاته', 'Waad\'s prices and plans') : (M.q[id] || ''); var t = T(d.tt).split(' · '); return t.length < 2 ? t[0] : t[0].split(':')[0] + ': ' + t[1]; }
  function byTopic(id) { if (M.a && M.a[id]) { C = { q: title(id), n: AE.norm(title(id)), fam: '', slots: {} }; return AE.lawTopic(docs, M, id, E); } var d = TOPIC[id]; if (d) { C = { q: title(id), n: AE.norm(title(id)), fam: AE.norm(d.f || ''), id: d.i, slots: {} }; return done(AE.factCard(docs, d, E)); } return M.q[id] ? answer1(M.q[id]) : null; }
  function done(b) { if (b.link === 'app/?start=signup') { b.link = 'request.html?t=trial'; b.linkLabel = W('اطلب تجربة', 'Request a trial'); } return b; }
  function out(near) { var o = AE.outCard(E, near); o.link = 'contact.html#contact'; o.linkLabel = W('تواصل معنا', 'Contact us'); return o; }
  // the patterns answer; the second reader agrees, doubts (then the person chooses) or finds the topic the patterns missed
  // a law answer, a figure or a price says what he understood, and offers the next nearest topics (engine `frame`)
  function answer(q0, id) {
    EQ = document.documentElement.lang === 'ar' && (id ? lastE : AE.english(docs, q0)); lastE = EQ;
    try { var a = answer0(q0, id); if (EQ) a.en = true; return a; } finally { EQ = false; }
  }
  function answer0(q0, id) {
    if (id && (TOPIC[id] || M.q[id] || (M.a && M.a[id]))) return byTopic(id);
    q0 = AE.arz(docs, AE.say(q0)); var a = answer2(q0);
    if (!a) return out();
    return (a.calc || a.price || a.id) ? AE.frame(docs, M, q0, a, AE.topics(M, q0), E, title) : a;
  }
  function answer2(q0) {
    var n0 = AE.norm(q0), a = answer1(q0), x, b, h, k;
    if (AE.isOut(n0)) return out();
    if (!a && (x = AE.arz(docs, q0)) !== q0) { q0 = x; a = answer1(x); }   // Arabic in Latin letters
    if (!a && (x = AE.fix(docs, q0)) !== q0) a = answer1(x);
    if (a && (a.turn || !a.id)) return a;   // a sum, a price, an article by its number, a follow-up
    h = AE.topics(M, q0); k = AE.decide(M, a ? 'fact:' + a.id : '', h, q0);
    if (k && k.id) return a && k.id === 'fact:' + a.id ? a : byTopic(k.id) || a;
    if (k && k.ask.length > 1) return { ask: 'which', text: W('تقصد أي واحد؟', 'Which one do you mean?'), opts: k.ask.map(function (i) { return { t: title(i), id: i }; }) };
    if (k && k.ask.length === 1) return a || byTopic(k.ask[0]);
    return (a ? null : found(q0)) || AE.near(M, n0, h, title, E) || out(h.filter(function (y) { return !/^out/.test(y.id) && y.s > 0.1; }).slice(0, 3).map(function (y) { return title(y.id); }));
  }
  function answer1(q0) {
    var n0 = AE.norm(q0);
    if (/^(السلام|سلام|مرحب|هلا|اهلا|صباح|مساء|hi|hello|hey)( |$)/.test(n0) && n0.split(' ').length <= 4) return { text: W('أهلا بك. اسألني عن وعد وأسعاره ومزاياه، أو عن نظام العمل، أو اطلب التجربة المجانية.', 'Hello. Ask me about Waad, its prices and features, the Labor Law, or request a trial.') };
    if (/(شكرا|يعطيك|مشكور|جزاك|thanks|thank you)/.test(n0) && n0.split(' ').length <= 6) return { text: W('العفو، في الخدمة دائما.', 'You are welcome.') };
    var ld = !AE.sumKind(n0, AE.slots(q0)) && AE.lead(M, n0), lc = ld && AE.say(M.q[ld] || '') !== q0 ? /^ask:/.test(ld) ? { ask: 'which', text: W('تقصد أي واحد؟', 'Which one do you mean?'), opts: ld.slice(4).split(',').filter(title).map(function (i) { return { t: title(i), id: i }; }) } : byTopic(ld) : null; if (lc) { lc.turn = true; return lc; }
    var f = AE.follow(docs, q0, C, E), q = f.q, n = AE.norm(q);
    // «how long is the trial» on the website is either of two: one short question, then the answer
    if (/^(كم )?(مده )?(ال)?تجربه( كم( مدتها| يوم)?)?$/.test(n)) return { ask: 'which', text: W('أي تجربة تقصد؟', 'Which one do you mean?'), opts: [W('التجربة المجانية لوعد', 'Waad free trial'), W('فترة تجربة الموظف في نظام العمل', 'Probation period in the Labor Law')] };
    var b = AE.brain(docs, q, E, C, f);
    if (!b) (f.alt || []).some(function (a) { b = AE.brain(docs, a, E, C, null); if (b && b.out) b = null; return b; });
    if (b && b.out) return null;
    if (b) { b.turn = q !== q0 || !!f.calc; return done(b); }
    return null;
  }
  // the site's other texts (guides, policies, glossary, pages), only when most of the question is in one of them
  function found(q) {
    var n = AE.norm(q);
    var lawq = /(نظام العمل|ماده|يحق|استحق|مده|حق العامل|قانون|law|article|entitled|legal)/.test(n), nq = AE.tokens(q).length;
    var h = AE.search(ix, q, 10).map(function (x) { return { d: x.d, cov: x.cov, s: x.s * (x.d.c === 'l' ? (lawq ? 1.7 : 0.9) : x.d.c === 'k' ? 1.15 : 1) }; }).sort(function (a, b) { return b.s - a.s; }).slice(0, 6);
    if (!h.length || h[0].s < 1.2 || h[0].cov < AE.SURE(nq)) return null;
    C.fam = ''; C.calc = null; C.q = q;
    var d = h[0].d, rel = h.slice(1).filter(function (x) { return x.s > h[0].s * 0.45 && T(x.d.tt) !== T(d.tt); }).slice(0, 3).map(function (x) { return T(x.d.tt); });
    if (d.c === 'l') { var c = AE.lawCard(d, W); if (!c.rel) c.rel = rel; return c; }
    if (d.c === 'k') { var k = AE.factCard(docs, d, E); k.rel = rel; return k; }
    return { title: d.tt, text: T(d.xx), ref: d.r || '', lawx: AE.lawCited(docs, d), link: d.u, linkLabel: d.c === 's' ? W('افتح الصفحة', 'Open the page') : d.c === 'p' ? W('افتح السياسة', 'Open the policy') : W('اقرأ المزيد', 'Read more'), rel: rel };
  }
  // one answer that cannot be drawn never takes the talk down with it
  function msg(m) { EQ = !!(m.a && m.a.en); try { return msg1(m); } catch (e) { return '<div class="asrow"><div class="asm bot"><p>' + esc(W('تعذر عرض هذا الجواب. اكتب سؤالك مرة أخرى.', 'This answer could not be shown. Please ask again.')) + '</p></div></div>'; } finally { EQ = false; } }
  // no open demo on the website (the owner, 28 Dec 2026): who asks for it is shown the request form
  function shown(a) {
    if (a.link !== 'demo/') return a;
    var o = {}; for (var k in a) o[k] = a[k]; o.link = 'request.html'; o.linkLabel = W('اطلب عرضا توضيحيا', 'Request a demo');
    if (/دون تسجيل|no sign-up/.test(a.text || '')) { o.title = o.linkLabel; o.text = W('يعرض لك فريق وعد النظام مباشرة على ما تحتاجه منشأتك. أرسل طلبك من النموذج، ونتواصل معك خلال يوم عمل.', 'The Waad team shows you the system live for what your company needs. Send the form and we contact you within one business day.'); }
    return o;
  }
  function msg1(m) {
    if (m.me) return '<div class="asm me" dir="auto">' + esc(m.q) + '</div>';
    var a = shown(m.a);
    return '<div class="asrow"><span class="asav" aria-hidden="true">' + (en() ? 'R' : 'ر') + '</span><div class="asm bot"' + (a.en ? ' dir="ltr"' : '') + '>' + (a.und ? AE.headHtml(a, E, esc) : a.title ? '<b>' + esc(T(a.title)) + '</b>' : '') + (a.note ? '<div class="asref">' + esc(a.note) + '</div>' : '') + (a.text ? '<p' + (a.law ? ' class="aslaw" dir="rtl" lang="ar"' : '') + '>' + esc(a.text) + '</p>' : '') +
      (a.list ? '<ul' + (a.law ? ' class="aslaw" dir="rtl" lang="ar"' : '') + '>' + a.list.map(function (x) { return '<li>' + esc(x) + '</li>'; }).join('') + '</ul>' : '') +
      (a.ref ? '<div class="asref">' + esc(W('المرجع: ', 'Source: ') + a.ref) + '</div>' : '') +
      AE.lawHtml(a.lawx, E, esc) +
      (a.link ? '<div class="asb"><a class="btn gold" href="' + esc(url(a.link)) + '">' + esc(a.linkLabel) + '</a></div>' : '') +
      (a.opts && a.opts.length ? '<div class="asr">' + a.opts.map(function (r) { return '<button type="button" class="chip" data-q="' + esc(r.t || r) + '"' + (r.id ? ' data-t="' + esc(r.id) + '"' : '') + '>' + esc(r.t || r) + '</button>'; }).join('') + '</div>' : '') +
      (a.rel && a.rel.length ? '<div class="asr">' + esc(W('مواضيع قريبة:', 'Related:')) + ' ' + a.rel.map(function (r) { return '<button type="button" class="chip" data-q="' + esc(r) + '">' + esc(r) + '</button>'; }).join('') + '</div>' : '') + AE.tailHtml(a, E, esc) + '</div></div>';
  }
  window.__asAnswer = answer; window.__asPatterns = answer1; window.__asReset = function () { C = {}; };   // the tests ask here (app/tests/rasheed_test.js)
  window.waadAssistant = function () {
    var p = document.getElementById('aspanel');
    if (!p) {
      p = document.createElement('div'); p.id = 'aspanel'; p.className = 'aspanel'; p.setAttribute('role', 'dialog'); p.setAttribute('aria-label', W('رشيد · مساعد وعد', 'Rasheed · Waad assistant'));
      document.body.appendChild(p);
      p.addEventListener('click', function (e) { var c = e.target.closest('[data-q]'); if (c) { e.preventDefault(); ask(c.dataset.q, c.dataset.t); } if (e.target.closest('#asx')) close(); });
      document.addEventListener('keydown', function (e) { if (e.key === 'Escape' && p.classList.contains('on')) close(); });
    }
    var sug = [W('كم السعر؟', 'How much is it?'), W('عندي 40 موظف، كم أدفع؟', 'I have 40 employees, what do I pay?'), W('اطلب تجربة', 'Request a trial'), W('هل يرسل وعد الملفات إلى مدد؟', 'Does Waad send files to Mudad?'), W('مدة الإجازة السنوية', 'Annual leave length'), W('أين تُخزن بياناتي؟', 'Where is my data stored?')];
    if (!log.length) log.push({ a: { text: W('أهلا، أنا رشيد مساعد وعد. اسألني عن النظام وأسعاره ومزاياه، أو عن نظام العمل السعودي.', 'Hi, I am Rasheed, the Waad assistant. Ask me about the system, its prices and features, or the Saudi Labor Law.') } });
    p.innerHTML = '<div class="ash"><b><span class="asav" aria-hidden="true">' + (en() ? 'R' : 'ر') + '</span> ' + esc(W('رشيد · مساعد وعد', 'Rasheed · Waad assistant')) + '</b><button type="button" id="asx" aria-label="' + esc(W('إغلاق', 'Close')) + '">×</button></div>' +
      '<div class="aslog" id="aslog" aria-live="polite"></div><div class="aschips">' + sug.map(function (s) { return '<button type="button" class="chip" data-q="' + esc(s) + '">' + esc(s) + '</button>'; }).join('') + '</div>' +
      '<form class="asin" id="asf"><input id="asq" type="text" autocomplete="off" enterkeyhint="send" aria-label="' + esc(W('اكتب سؤالك', 'Type your question')) + '" placeholder="' + esc(W('اكتب سؤالك…', 'Type your question…')) + '"><button type="submit" class="btn gold">' + esc(W('إرسال', 'Send')) + '</button></form>' +
      '<div class="asnote">' + esc(W('يجيب من محتوى موقع وعد فقط، ولا يرسل ما تكتبه إلى أي جهة.', 'Answers from Waad\'s own site content; what you type is not sent anywhere.')) + '</div>';
    var lg = p.querySelector('#aslog'), q = p.querySelector('#asq');
    var draw = function () { lg.innerHTML = log.map(msg).join(''); var l = lg.lastElementChild; lg.scrollTop = lg.scrollHeight; if (l && l.offsetHeight > lg.clientHeight) lg.scrollTop += l.getBoundingClientRect().top - lg.getBoundingClientRect().top - 6; };
    window.__asAsk = ask;
    function ask(t, id) { t = String(t || '').trim(); if (!t) return; log.push({ me: 1, q: t }); log.push({ a: answer(t, id) }); if (log.length > 40) log = log.slice(-40); draw(); }
    p.querySelector('#asf').onsubmit = function (e) { e.preventDefault(); var v = q.value; q.value = ''; ask(v); };
    function close() { p.classList.remove('on'); var b = document.getElementById('asbtn'); if (b) { b.setAttribute('aria-expanded', 'false'); b.focus(); } }
    draw(); p.classList.add('on'); var b = document.getElementById('asbtn'); if (b) b.setAttribute('aria-expanded', 'true');
    if (!matchMedia('(pointer:coarse)').matches) q.focus();
  };
})();
