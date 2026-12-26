/* ===== «مساعد وعد» on the website (site/build.py appends this to the engine as site/assistant.js; loaded only when a
   visitor opens it). Answers from the site's own texts (window.AKB: FAQ, pages, knowledge centre); prices are the published
   ones on pricing.html (keep in sync with migration 0242 and the pricing page). Nothing is sent anywhere. ===== */
(function () {
  var en = function () { return document.documentElement.lang !== 'ar'; };   // the five more languages have no texts here: English, not Arabic
  // the page may sit one folder down (/en/, /ur/ …): the system and the knowledge articles (Arabic + English only) are not beside it
  var ROOT = window.WAAD_ROOT || '', APP = window.WAAD_APP || 'app/', XL = !/^(ar|en)$/.test(document.documentElement.lang);
  var url = function (u) { return u.indexOf('app/') === 0 ? APP + u.slice(4) : XL && /^[a-z0-9-]+\.html/.test(u) && !/^(index|contact|pricing)\.html/.test(u) ? ROOT + 'en/' + u : /^[a-z]+\//.test(u) ? ROOT + u : u; };
  var W = function (ar, e) { return en() ? e : ar; };
  var T = function (p) { return Array.isArray(p) ? (en() ? p[1] || p[0] : p[0] || p[1]) : (p || ''); };
  // the official Saudi riyal sign left of the number, as on the pricing page
  var SAR = function (n) { return '\u2066\u20C1 ' + Number(n).toLocaleString('en') + '\u2069'; };
  var esc = function (s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); };
  // the published plans (pricing.html): monthly price incl. VAT, employees included, price of each extra employee, the most
  var PLANS = [{ n: ['أساس', 'Asas'], p: 699, inc: 20, x: 15, max: 50, m: ['الموارد البشرية والرواتب، والمالية والمحاسبة، ومكاتب المحاماة الشريكة', 'HR and payroll, finance and accounting, partner law firms'] },
    { n: ['نمو', 'Numow'], p: 1299, inc: 50, x: 12, max: 150, m: ['أساس + المبيعات والفوترة الإلكترونية ونقاط البيع، والمشتريات، والمخزون، وتقنية المعلومات', 'Asas + sales, e-invoicing and POS, purchasing, inventory and IT'] },
    { n: ['ريادة', 'Riyada'], p: 2499, inc: 150, x: 10, max: 500, m: ['نمو + المشاريع والشؤون القانونية ومسارات الاعتماد المتقدمة ومجلس الإدارة، مع التقارير والتوقعات والفروع', 'Numow + projects, legal affairs, advanced approvals and the board, with reports, forecasts and branches'] },
    { n: ['مؤسسات', 'Enterprise'], p: 4999, inc: 500, x: 8, max: 1e9, m: ['ريادة + جدول الصلاحيات والخطة الاستراتيجية ومكافآت المجلس ومجموعات الشركات واتفاقية مستوى خدمة', 'Riyada + the authority matrix, the strategic plan, board remuneration, groups of companies and an SLA'] }];
  var ENT_FROM = PLANS[2].inc + Math.floor((PLANS[3].p - PLANS[2].p) / PLANS[2].x) + 1;   // 401: from here «ريادة» costs more than «مؤسسات»
  var docs = (window.AKB || []).map(function (d) { var x = AE.docText(d); return Object.assign({}, d, { tt: d.t, xx: x, t: d.t[0] + ' ' + d.t[1], k: d.k || '', x: x[0] + ' ' + x[1] }); });
  var ix = AE.index(docs), log = [];
  function quote(n) {
    var ok = PLANS.filter(function (p) { return n <= p.max; }).map(function (p) { return { p: p, m: p.p + Math.max(0, n - p.inc) * p.x }; });
    if (!ok.length) return { text: W('نجهز لك عرض «مؤسسات» حسب احتياجك.', 'We prepare an Enterprise offer for you.'), link: 'contact.html#contact', linkLabel: W('تواصل معنا', 'Contact us') };
    return { title: W('سعر الاشتراك السنوي لـ ' + n + ' موظفا', 'Yearly subscription price for ' + n + ' employees'), list: ok.map(function (o) { return T(o.p.n) + ': ' + SAR(o.m * 10) + W(' مرة واحدة للسنة، أو ', ' once for the year, or ') + SAR(o.m) + W(' شهريا لمدة 12 شهرا', ' a month for 12 months') + ' (' + T(o.p.m) + ')'; }),
      text: W('الأسعار شاملة الضريبة. كل اشتراك سنوي: تدفعه مرة واحدة بسعر 10 أشهر (وفّر شهرين) أو شهريا لمدة 12 شهرا، وكل الباقات تبدأ بتجربة مجانية 14 يوما لا تنتهي قبل أول مسير رواتب معتمد (حتى 21 يوما إضافية)، ثم 7 أيام لتقرر. وإذا رُفض ملف حماية الأجور بسبب خطأ من وعد فالشهر التالي مجاني.', 'Prices include VAT. Every subscription is yearly: pay once at the price of 10 months (save 2 months) or monthly for 12 months, and every plan starts with a free 14-day trial that does not end before your first approved payroll (up to 21 more days), then 7 days to decide. If a wage protection file is rejected because of an error by Waad, the next month is free.'), link: 'pricing.html', linkLabel: W('صفحة الأسعار', 'Pricing page') };
  }
  function answer(q) {
    var n = AE.norm(q), num = (n.match(/\d+/) || [])[0];
    if (/^(السلام|سلام|مرحب|هلا|اهلا|hi|hello|hey)/.test(n) && n.split(' ').length <= 4) return { text: W('أهلا بك. اسألني عن وعد وأسعاره ومزاياه، أو عن نظام العمل، أو اطلب التجربة المجانية.', 'Hello. Ask me about Waad, its prices and features, the Labor Law, or request a trial.') };
    var lf = AE.lawFind(docs, q); if (lf) return AE.lawCard(lf, W);   // an article named by number or name
    var la = AE.lawAnswer(ix, q);   // a common Labor Law question: Waad's guide paragraph + the article's text
    if (la) return la.guide ? { title: la.guide.tt, text: T(la.guide.xx), ref: la.guide.r || '', lawx: la.law, link: la.guide.u, linkLabel: W('اقرأ المزيد', 'Read more') } : AE.lawCard(la.law, W);
    if (num && /(موظف|عامل|employee|staff)/.test(n)) return quote(+num);
    // subscription terms (legal.js «الدفع والإلغاء»): late instalments, cancelling, refunds
    var subq = /(اشتراك|اشترك|باقه|قسط|اقساط|دفع|سداد|المبلغ|subscri|plan|instal|payment|pay)/.test(n);
    if (subq && /(تاخر|متاخر|اتاخر|ما دفعت|late|overdue|miss)/.test(n)) return { text: W('نرسل تذكيرا، ولك مهلة 15 يوما من تاريخ الاستحقاق. إذا انتهت دون سداد يُعلَّق الاشتراك فتقفل الأقسام وتبقى بياناتك محفوظة، وتبقى أقساط باقي السنة مستحقة في مواعيدها، ويعود الاشتراك بمجرد سداد المتأخر.', 'We send a reminder, and you have 15 days from the due date. If they pass without payment the subscription is suspended: the modules close and your data stays kept, the instalments for the rest of the year stay due on their dates, and the subscription reopens once you pay what is overdue.'), link: 'app/#/terms', linkLabel: W('الشروط والأحكام', 'Terms of use') };
    if (subq && /(الغاء|الغي|استرداد|استرجاع|ارجاع|يرجع|ترجع|refund|cancel|money back)/.test(n)) return { text: W('كل اشتراك التزام لمدة 12 شهرا. إذا ألغيت باختيارك فلا يُسترد ما دُفع (الدفع السنوي فيه خصم شهرين مقابل الالتزام)، ويبقى الاشتراك فعالا حتى نهاية المدة المدفوعة. وإذا كان الإلغاء بسبب إخلال جوهري منا، كإخلال جسيم بالخدمة أو توقفنا عن تقديمها، نرد ما يقابل الأشهر المتبقية بالتناسب.', 'Every subscription is a 12-month commitment. If you cancel by your own choice, what you paid is not refunded (the yearly payment carries a two-month discount for the commitment), and the subscription stays active to the end of the paid period. If the cancellation is because of a material failure on our side, such as a serious breach of the service or our stopping it, we refund the share of the remaining months, pro rata.'), link: 'app/#/terms', linkLabel: W('الشروط والأحكام', 'Terms of use') };
    if (/(سعر|اسعار|تكلف|كم الاشتراك|باقه|باقات|price|pricing|cost|plan)/.test(n)) return { title: W('الباقات والأسعار', 'Plans and prices'), list: PLANS.map(function (p) { return T(p.n) + ': ' + SAR(p.p) + W(' شهريا لمدة 12 شهرا، تشمل ', ' a month for 12 months, includes ') + p.inc + W(' موظفين، وكل موظف إضافي ', ' employees, each extra one ') + SAR(p.x) + ' ('  + (p.max >= 1e9 ? W('بلا حد', 'no limit') : W('حتى ', 'up to ') + p.max) + ')'; }).concat([W('من ' + ENT_FROM + ' موظفا «مؤسسات» أقل سعرا من «ريادة» وفيها إدارات أكثر', 'From ' + ENT_FROM + ' employees Enterprise costs less than Riyada and has more departments')]),
      text: W('شاملة الضريبة. كل اشتراك سنوي: ادفعه مرة واحدة بسعر 10 أشهر (وفّر شهرين) أو شهريا لمدة 12 شهرا. اكتب عدد موظفيك (مثل: 40 موظف) وأحسب لك السعر.', 'VAT included. Every subscription is yearly: pay once at the price of 10 months (save 2 months) or monthly for 12 months. Type your headcount (e.g. 40 employees) and I will work out the price.'), link: 'pricing.html', linkLabel: W('صفحة الأسعار', 'Pricing page') };
    if (/(جرب|تجربه|اشترك|ابدا|حساب جديد|سجلني|try|trial|sign up|start)/.test(n) && !/(فتره التجربه|مده التجربه|تحت التجربه|نظام العمل|ماده|probation)/.test(n)) return { text: W('التجربة مجانية 14 يوما بكل المزايا ودون بطاقة دفع، ولا تنتهي قبل أن تعتمد أول مسير رواتب (حتى 21 يوما إضافية)، ثم 7 أيام لتقرر. أرسل طلب التجربة، ونراجع طلبك ونتواصل خلال يوم عمل، ثم تبدأ ببيانات منشأتك.', 'The trial is free for 14 days with every feature and no card, and does not end before you approve your first payroll (up to 21 more days), then 7 days to decide. Send a trial request; we review your request and contact you within one business day, then you start with your company data.'), link: 'app/?start=signup', linkLabel: W('اطلب تجربة', 'Request a trial') };
    if (/(دخول|سجل دخول|login|sign in)/.test(n)) return { text: W('الدخول للمشتركين من صفحة النظام: برمز المنشأة والرقم الوظيفي للموظفين، أو بالبريد للإدارة.', 'Subscribers sign in on the system page: company code and employee number for staff, or e-mail for management.'), link: 'app/', linkLabel: W('دخول النظام', 'Sign in') };
    if (/(تواصل|اتصل|رقم|واتساب|ايميل|بريد|عرض توضيحي|ديمو|contact|whatsapp|email|demo|call)/.test(n)) return { text: W('يسعدنا تواصلك بالواتساب أو الإيميل من صفحة التواصل.', 'Reach us by WhatsApp or e-mail from the contact page.'), link: 'contact.html#contact', linkLabel: W('تواصل معنا', 'Contact us') };
    var lawq = /(نظام العمل|ماده|يحق|استحق|مده|حق العامل|قانون|law|article|entitled|legal)/.test(n);
    var h = AE.search(ix, q, 10).map(function (x) { return { d: x.d, s: x.s * (x.d.c === 'l' ? (lawq ? 1.7 : 0.9) : 1) }; }).sort(function (a, b) { return b.s - a.s; }).slice(0, 6);
    if (!h.length || h[0].s < 1.2) return { text: W('لم أجد إجابة دقيقة. جرب كلمات أخرى، أو تواصل معنا وسنجيبك.', 'I could not find a clear answer. Try other words, or contact us and we will answer.'), link: 'contact.html#contact', linkLabel: W('تواصل معنا', 'Contact us') };
    var d = h[0].d, rel = h.slice(1).filter(function (x) { return x.s > h[0].s * 0.45 && T(x.d.tt) !== T(d.tt); }).slice(0, 3).map(function (x) { return T(x.d.tt); });
    if (d.c === 'l') { var c = AE.lawCard(d, W); if (!c.rel) c.rel = rel; return c; }
    return { title: d.tt, text: T(d.xx), ref: d.r || '', lawx: AE.lawCited(docs, d), link: d.u, linkLabel: d.c === 's' ? W('افتح الصفحة', 'Open the page') : d.c === 'p' ? W('افتح السياسة', 'Open the policy') : W('اقرأ المزيد', 'Read more'), rel: rel };
  }
  function msg(m) {
    if (m.me) return '<div class="asm me" dir="auto">' + esc(m.q) + '</div>';
    var a = m.a;
    return '<div class="asrow"><span class="asav" aria-hidden="true">' + (en() ? 'R' : 'ر') + '</span><div class="asm bot">' + (a.title ? '<b>' + esc(T(a.title)) + '</b>' : '') + (a.note ? '<div class="asref">' + esc(a.note) + '</div>' : '') + (a.text ? '<p' + (a.law ? ' class="aslaw" dir="rtl" lang="ar"' : '') + '>' + esc(a.text) + '</p>' : '') +
      (a.list ? '<ul' + (a.law ? ' class="aslaw" dir="rtl" lang="ar"' : '') + '>' + a.list.map(function (x) { return '<li>' + esc(x) + '</li>'; }).join('') + '</ul>' : '') +
      (a.ref ? '<div class="asref">' + esc(W('المرجع: ', 'Source: ') + a.ref) + '</div>' : '') +
      (a.lawx ? '<details class="aslawx"><summary>' + esc(W('نص ' + a.lawx.tt[0] + ' من نظام العمل', 'Labor Law, Article ' + a.lawx.n + ' (official text, Arabic)')) + '</summary><p class="aslaw" dir="rtl" lang="ar">' + esc(a.lawx.tx) + '</p></details>' : '') +
      (a.link ? '<div class="asb"><a class="btn gold" href="' + esc(url(a.link)) + '">' + esc(a.linkLabel) + '</a></div>' : '') +
      (a.rel && a.rel.length ? '<div class="asr">' + esc(W('مواضيع قريبة:', 'Related:')) + ' ' + a.rel.map(function (r) { return '<button type="button" class="chip" data-q="' + esc(r) + '">' + esc(r) + '</button>'; }).join('') + '</div>' : '') + '</div></div>';
  }
  window.waadAssistant = function () {
    var p = document.getElementById('aspanel');
    if (!p) {
      p = document.createElement('div'); p.id = 'aspanel'; p.className = 'aspanel'; p.setAttribute('role', 'dialog'); p.setAttribute('aria-label', W('رشيد · مساعد وعد', 'Rasheed · Waad assistant'));
      document.body.appendChild(p);
      p.addEventListener('click', function (e) { var c = e.target.closest('[data-q]'); if (c) { e.preventDefault(); ask(c.dataset.q); } if (e.target.closest('#asx')) close(); });
      document.addEventListener('keydown', function (e) { if (e.key === 'Escape' && p.classList.contains('on')) close(); });
    }
    var sug = [W('كم السعر؟', 'How much is it?'), W('عندي 40 موظف، كم أدفع؟', 'I have 40 employees, what do I pay?'), W('اطلب تجربة', 'Request a trial'), W('هل يرسل وعد الملفات إلى مدد؟', 'Does Waad send files to Mudad?'), W('مدة الإجازة السنوية', 'Annual leave length'), W('أين تُخزن بياناتي؟', 'Where is my data stored?')];
    if (!log.length) log.push({ a: { text: W('أهلا، أنا رشيد مساعد وعد. اسألني عن النظام وأسعاره ومزاياه، أو عن نظام العمل السعودي.', 'Hi, I am Rasheed, the Waad assistant. Ask me about the system, its prices and features, or the Saudi Labor Law.') } });
    p.innerHTML = '<div class="ash"><b><span class="asav" aria-hidden="true">' + (en() ? 'R' : 'ر') + '</span> ' + esc(W('رشيد · مساعد وعد', 'Rasheed · Waad assistant')) + '</b><button type="button" id="asx" aria-label="' + esc(W('إغلاق', 'Close')) + '">×</button></div>' +
      '<div class="aslog" id="aslog" aria-live="polite"></div><div class="aschips">' + sug.map(function (s) { return '<button type="button" class="chip" data-q="' + esc(s) + '">' + esc(s) + '</button>'; }).join('') + '</div>' +
      '<form class="asin" id="asf"><input id="asq" type="text" autocomplete="off" enterkeyhint="send" aria-label="' + esc(W('اكتب سؤالك', 'Type your question')) + '" placeholder="' + esc(W('اكتب سؤالك…', 'Type your question…')) + '"><button type="submit" class="btn gold">' + esc(W('إرسال', 'Send')) + '</button></form>' +
      '<div class="asnote">' + esc(W('يجيب من محتوى موقع وعد فقط، ولا يرسل ما تكتبه إلى أي جهة.', 'Answers from Waad\'s own site content; what you type is not sent anywhere.')) + '</div>';
    var lg = p.querySelector('#aslog'), q = p.querySelector('#asq');
    var draw = function () { lg.innerHTML = log.map(msg).join(''); lg.scrollTop = lg.scrollHeight; };
    window.__asAsk = ask;
    function ask(t) { t = String(t || '').trim(); if (!t) return; log.push({ me: 1, q: t }); log.push({ a: answer(t) }); if (log.length > 40) log = log.slice(-40); draw(); }
    p.querySelector('#asf').onsubmit = function (e) { e.preventDefault(); var v = q.value; q.value = ''; ask(v); };
    function close() { p.classList.remove('on'); var b = document.getElementById('asbtn'); if (b) { b.setAttribute('aria-expanded', 'false'); b.focus(); } }
    draw(); p.classList.add('on'); var b = document.getElementById('asbtn'); if (b) b.setAttribute('aria-expanded', 'true');
    if (!matchMedia('(pointer:coarse)').matches) q.focus();
  };
})();
