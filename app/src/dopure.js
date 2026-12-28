'use strict';
/* ===== 0396 «المساعد»: the rules and the arithmetic behind the helpers. Pure: no screen, no database, no outside service.
   app/tests/dopure_test.js checks it.
   1. DOP.read: what a person asked for in one sentence (Arabic with its dialects, or English) → the request's kind, dates, hours, amount,
      destination and reason, what is missing, and what is not clear. It never picks between two readings: it says so (ask) and the person
      chooses. A question stays a question (null).
   2. DOP.cmd: the commands of HR and finance: sort the applicants, arrange the interviews, review the payroll.
   3. DOP.group: a candidate's place by the opening's requirements only (hirehelp.js).
   4. DOP.slots: the free interview times of several people at once (hirehelp.js).
   Excluded from i18n/extract.py: the words here are read, not shown. ===== */
const DOP = (() => {
  const DAY = 864e5, iso = t => new Date(t).toISOString().slice(0, 10), at = d => Date.parse(d + 'T00:00:00Z');
  const add = (d, n) => iso(at(d) + n * DAY), dow = d => new Date(at(d)).getUTCDay(), diff = (a, b) => Math.round((at(b) - at(a)) / DAY);
  const real = (y, m, d) => { const t = Date.UTC(y, m - 1, d), x = new Date(t); return m >= 1 && m <= 12 && x.getUTCMonth() === m - 1 && x.getUTCDate() === d ? iso(t) : ''; };
  // one letter in, one letter out (or none): map keeps where each letter came from, so a place or a reason is shown as it was typed
  function norm(s) {
    s = String(s == null ? '' : s); let t = '', map = [];
    for (let i = 0; i < s.length; i++) {
      let c = s[i].toLowerCase(); if (/[\u064B-\u065F\u0670\u0640\u200e\u200f]/.test(c)) continue;
      if (/[إأآٱ]/.test(c)) c = 'ا'; else if (/[ىئ]/.test(c)) c = 'ي'; else if (c === 'ة') c = 'ه'; else if (c === 'ؤ') c = 'و';
      else if (/[٠-٩]/.test(c)) c = String(c.charCodeAt(0) - 0x660); else if (/[۰-۹]/.test(c)) c = String(c.charCodeAt(0) - 0x6F0);
      else if (c === '٫') c = '.'; else if ((c === ',' || c === '٬') && /\d$/.test(t) && /^[\d٠-٩]{3}(?![\d٠-٩])/.test(s.slice(i + 1))) continue;
      else if (/[–—]/.test(c)) c = '-';
      if (!/[\p{L}\p{N}/:.\-٪%]/u.test(c) || (c === '.' && !/^[\d٠-٩]/.test(s.slice(i + 1)))) c = ' ';
      if (c === ' ' && (t === '' || t.endsWith(' '))) continue;
      t += c; map.push(i);
    }
    return { t: t.replace(/ $/, ''), map, s };
  }
  // the typed words behind a stretch of the normalised text
  const typed = (N, a, b) => (b > a ? N.s.slice(N.map[a], (N.map[b - 1] || 0) + 1).trim() : '');

  // ---- numbers in words ----
  const NUM = { واحد: 1, واحده: 1, one: 1, a: 1, an: 1, اثنين: 2, ثنتين: 2, اثنان: 2, two: 2, ثلاث: 3, ثلاثه: 3, three: 3, اربع: 4, اربعه: 4, four: 4, خمس: 5, خمسه: 5, five: 5, ست: 6, سته: 6, six: 6, سبع: 7, سبعه: 7, seven: 7, ثمان: 8, ثمانيه: 8, ثماني: 8, eight: 8, تسع: 9, تسعه: 9, nine: 9, عشر: 10, عشره: 10, ten: 10,
    'اثنا عشر': 12, 'اثني عشر': 12, twelve: 12, 'خمسه عشر': 15, 'خمسطعش': 15, fifteen: 15, عشرين: 20, twenty: 20, ثلاثين: 30, thirty: 30 };
  const NW = Object.keys(NUM).sort((a, b) => b.length - a.length).join('|'), num = s => (/^\d/.test(s) ? +s : NUM[s]);
  const N1 = '(\\d+(?:\\.\\d+)?|' + NW + ')', B = '(?:(?<![\\p{L}\\p{N}/:.-])|(?<=(?:^| )و))', E = '(?![\\p{L}\\p{N}/:-])';
  const rx = (s, f = 'u') => new RegExp(B + '(?:' + s + ')' + E, f);

  // ---- days ----
  const WD = [['الاحد', 'sunday|sun'], ['الاثنين|الاتنين|الثنين|الاثنيين', 'monday|mon'], ['الثلاثاء|الثلاثا|الثلوث|التلات', 'tuesday|tue|tues'], ['الاربعاء|الاربعا|الربوع|الاربع', 'wednesday|wed'], ['الخميس', 'thursday|thu|thurs'], ['الجمعه', 'friday|fri'], ['السبت', 'saturday|sat']];
  const WDX = WD.map(([a, e]) => a + '|' + e).join('|'), wdOf = w => WD.findIndex(([a, e]) => (a + '|' + e).split('|').includes(w));
  const MON = ['يناير|كانون الثاني|january|jan', 'فبراير|شباط|february|feb', 'مارس|اذار|march|mar', 'ابريل|نيسان|april|apr', 'مايو|ايار|may', 'يونيو|يونيه|حزيران|june|jun', 'يوليو|يوليه|تموز|july|jul', 'اغسطس|اب|august|aug', 'سبتمبر|ايلول|september|sept|sep', 'اكتوبر|تشرين الاول|october|oct', 'نوفمبر|تشرين الثاني|november|nov', 'ديسمبر|كانون الاول|december|dec'];
  const HMON = ['محرم', 'صفر', 'ربيع الاول', 'ربيع الثاني|ربيع الاخر', 'جمادي الاولي|جمادي الاول', 'جمادي الاخره|جمادي الثانيه|جمادي الثاني', 'رجب', 'شعبان', 'رمضان', 'شوال', 'ذو القعده|ذي القعده|القعده', 'ذو الحجه|ذي الحجه|الحجه'];
  const longest = l => l.join('|').split('|').sort((a, b) => b.length - a.length).join('|'), MONX = longest(MON), HMONX = longest(HMON), moOf = (l, w) => l.findIndex(x => x.split('|').includes(w)) + 1;
  const NEXT = '(?: (?:القادم|القادمه|الجاي|الجايه|المقبل|المقبله|اللي جاي|اللي جايه|اللي يجي))', AFTER = '(?: (?:بعد القادم|بعد الجاي|اللي بعده|اللي بعدها|بعد المقبل))', LAST = '(?: (?:الماضي|الماضيه|اللي فات|اللي فاتت|اللي راح|الفايت))';
  // every day the sentence names, in order: { i, e, d } · alt = the other day it may mean · past = a day gone by
  function days(t, o) {
    const T = o.today, out = [], hit = (m, x) => { const i = m.index, e = i + m[0].length; if (!out.some(y => i < y.e && e > y.i)) out.push(Object.assign({ i, e, w: m[0] }, x)); };
    const all = (s, f) => { for (const m of t.matchAll(rx(s, 'gu'))) { const x = f(m); if (x) hit(m, x); } };
    // a day of a month without its year: this year, or the next when it went by long ago; one that just went by stays past (the person is asked)
    const yr = (mo, d) => { const y = +T.slice(0, 4), a = real(y, mo, d) || real(y + 1, mo, d); if (!a) return { bad: 1 }; return { d: a < T && diff(a, T) > 60 ? real(y + 1, mo, d) || a : a }; };
    const hyr = (mo, d, y) => { if (!o.hijri) return { bad: 1 }; const y0 = y || hijriYear(T), a = o.hijri(y0, mo, d); if (!a) return { bad: 1 }; return { d: !y && a < T && diff(a, T) > 60 ? o.hijri(y0 + 1, mo, d) || a : a }; };
    const DM = '(\\d{1,2})', Y = '(?: (?:عام |سنه )?(\\d{4})(?: ?(?:م|هـ|ه))?)?';
    all('(\\d{4})[/-](\\d{1,2})[/-](\\d{1,2})', m => { const y = +m[1]; if (y >= 1400 && y < 1500) return hyr(+m[2], +m[3], y); const d = real(y, +m[2], +m[3]); return d ? { d } : { bad: 1 }; });
    // 5/1 = the day first, as dates are written here; in an English sentence it may be the month first, so the person is asked
    all('(\\d{1,2})[/-](\\d{1,2})(?:[/-](\\d{4}|\\d{2}))?', m => { const a = +m[1], b = +m[2], y = m[3] ? +m[3] + (m[3].length === 2 ? 2000 : 0) : 0; if (y >= 1400 && y < 1500) return hyr(b, a, y);
      const f = (d, mo) => (mo > 12 ? null : y ? { d: real(y, mo, d) } : yr(mo, d)), p = f(a, b), q = f(b, a), en = !/[ء-ي]/.test(t);
      if (!p || !p.d) return q && q.d ? q : { bad: 1 }; return en && a !== b && q && q.d ? { d: p.d, alt: q.d } : p; });
    all(DM + ' (?:من )?(?:شهر )?(' + MONX + ')' + Y, m => (m[3] ? (real(+m[3], moOf(MON, m[2]), +m[1]) ? { d: real(+m[3], moOf(MON, m[2]), +m[1]), mo: 1 } : { bad: 1 }) : Object.assign({ mo: 1 }, yr(moOf(MON, m[2]), +m[1]))));
    all('(' + MONX + ') ' + DM + '(?:st|nd|rd|th)?', m => yr(moOf(MON, m[1]), +m[2]));
    all(DM + '(?:st|nd|rd|th) (?:of )?(' + MONX + ')', m => yr(moOf(MON, m[2]), +m[1]));
    all(DM + ' (?:من )?(?:شهر )?(' + HMONX + ')' + Y, m => hyr(moOf(HMON, m[2]), +m[1], m[3] ? +m[3] : 0));
    all('(?<!عن )بعد (?:بكره|بكرا|باكر|غد)|day after tomorrow', () => ({ d: add(T, 2) }));
    all('(?:يوم )?(?:بكره|بكرا|باكر|غدا|الغد|غد|tomorrow)', () => ({ d: add(T, 1) }));
    all('اول (?:امس|البارح|البارحه)|day before yesterday', () => ({ d: add(T, -2) }));
    all('(?:يوم )?(?:امس|البارح|البارحه|yesterday)', () => ({ d: add(T, -1) }));
    all('اليوم|هاليوم|today', () => ({ d: T }));
    all('(?:last (' + WDX + '))|(?:يوم )?(' + WDX + ')' + LAST, m => { const k = (dow(T) - wdOf(m[1] || m[2]) + 7) % 7 || 7; return { d: add(T, -k) }; });
    all('(?:يوم )?(' + WDX + ')' + AFTER, m => ({ d: add(T, ((wdOf(m[1]) - dow(T) + 7) % 7 || 7) + 7), wd: 1 }));
    all('(?:next |this |on )?(?:يوم )?(' + WDX + ')(' + NEXT + ')?', m => { if (/^(sun|mon|sat|wed|may|mar)$/.test(m[0]) && /[ء-ي]/.test(t)) return null; const k = (wdOf(m[1]) - dow(T) + 7) % 7;
      return k ? { d: add(T, k), wd: 1 } : m[2] || /^next /.test(m[0]) ? { d: add(T, 7), wd: 1 } : { d: T, alt: add(T, 7), wd: 1 }; });   // its own name on the same day: today or a week later?
    all('يوم ' + DM + '(?: (?:ب|في )?(?:الشهر|شهر الجاي|الشهر الجاي|الشهر القادم))?', m => dom(+m[1], T, /الجاي|القادم/.test(m[0])));
    return out.sort((a, b) => a.i - b.i);
  }
  // «يوم 15»: the next 15th
  const dom = (n, T, nx) => { if (n < 1 || n > 31) return null; let y = +T.slice(0, 4), m = +T.slice(5, 7); if (nx || n < +T.slice(8)) { m++; if (m > 12) { m = 1; y++; } } const d = real(y, m, n); return d ? { d } : { bad: 1 }; };
  function hijriYear(T) { try { return parseInt(new Intl.DateTimeFormat('en-u-ca-islamic-umalqura-nu-latn', { year: 'numeric', timeZone: 'UTC' }).format(new Date(at(T))).replace(/\D+/g, ' ').trim(), 10); } catch (e) { return 0; } }

  // ---- how long, in days ----
  function lasting(t) {
    const f = [['يومين|يومان|two days', 2], ['اسبوعين|two weeks|a fortnight', 14], ['يوم واحد|one day|a day|يوم كامل', 1]];
    for (const [s, n] of f) { const m = rx('(?:لمده |مدتها |مده |for )?(?:' + s + ')').exec(t); if (m) return { n, i: m.index, e: m.index + m[0].length }; }
    let m = rx('(?:لمده |مدتها |مده |for )?' + N1 + ' (?:يوم|يوما|ايام|days?)').exec(t); if (m && num(m[1]) >= 1 && num(m[1]) % 1 === 0) return { n: num(m[1]), i: m.index, e: m.index + m[0].length };
    m = rx('(?:لمده |مدتها |مده |for )?(?:' + N1 + ' )?(?:اسابيع|weeks?|اسبوع)(?! *(?:الجاي|القادم|المقبل|هذا))').exec(t); if (m && !rx('(?:next|this) week').test(t)) return { n: (m[1] ? num(m[1]) : 1) * 7, i: m.index, e: m.index + m[0].length };
    m = rx('(?:لمده |مدتها |مده |for )(?:شهر|a month|one month)').exec(t); if (m) return { month: 1, i: m.index, e: m.index + m[0].length };
    return null;
  }
  const plusMonth = d => { let y = +d.slice(0, 4), m = +d.slice(5, 7) + 1; if (m > 12) { m = 1; y++; } return add(real(y, m, +d.slice(8)) || iso(Date.UTC(y, m, 1)), -1); };

  // ---- hours of a day ----
  const AMX = 'ص|صباحا|الصبح|الصباح|am|a\\.m|in the morning', PMX = 'م|مساء|العصر|الظهر|المغرب|العشاء|الليل|بالليل|pm|p\\.m|in the (?:afternoon|evening)';
  const clock = (h, mi, ap) => { h = +h; mi = +(mi || 0); if (h > 24 || mi > 59 || (ap && h > 12)) return null; if (ap && new RegExp('^(' + PMX + ')$').test(ap) && h < 12) h += 12; if (ap && new RegExp('^(' + AMX + ')$').test(ap) && h === 12) h = 0; return h * 60 + mi; };
  const hm = v => String(Math.floor(v / 60) % 24).padStart(2, '0') + ':' + String(v % 60).padStart(2, '0');
  function hours(t) {
    // «بعد ساعتين» is when, not how long
    const S = '(?<!بعد )(?<!in )(?:لمده |for |ب)?', fix = [['نص ساعه|نصف ساعه|half an hour', 0.5], ['ربع ساعه', 0.5], ['ساعه (?:ونص|ونصف|و نص)|an hour and a half', 1.5], ['ساعتين (?:ونص|ونصف|و نص)', 2.5], ['ساعتين|two hours', 2]];
    for (const [s, n] of fix) { const m = rx(S + '(?:' + s + ')').exec(t); if (m) return { n, i: m.index, e: m.index + m[0].length }; }
    let m = rx(S + N1 + ' (?:ساعات|ساعه|hours?|hrs?)( ونص| ونصف)?').exec(t); if (m) return { n: num(m[1]) + (m[2] ? 0.5 : 0), i: m.index, e: m.index + m[0].length };
    m = rx(S + '(?:ساعه|an hour)(?: واحده)?(?! *\\d)').exec(t); return m ? { n: 1, i: m.index, e: m.index + m[0].length } : null;
  }
  // «من 10 إلى 12»، «من الساعة 2 العصر الى 4»
  function span(t) {
    const C = '(?:الساعه |at )?(\\d{1,2})(?::(\\d{2}))?(?: ?(' + AMX + '|' + PMX + '))?', m = rx('(?:من |from |بين |between )' + C + '(?: ?(?:الي|لين|حتي|ل|و|to|till|until|and|-) ?)' + C).exec(t); if (!m) return null;
    let a = clock(m[1], m[2], m[3] || (+m[1] <= +m[4] || !m[6] ? m[3] : '')), b = clock(m[4], m[5], m[6]); if (a == null || b == null) return null;
    if (m[6] && !m[3] && clock(m[1], m[2], m[6]) < b) a = clock(m[1], m[2], m[6]);   // «من 2 إلى 4 العصر»: both in the afternoon
    if (b <= a && b + 720 > a && !m[6]) b += 720;
    // hours written without morning or evening and before seven are the afternoon of a working day
    if (!m[3] && !m[6] && a < 420 && b < 720) { a += 720; b += 720; }
    return b > a ? { a, b, i: m.index, e: m.index + m[0].length } : null;
  }
  function one(t) { const m = rx('(?:الساعه|at) (\\d{1,2})(?::(\\d{2}))?(?: ?(' + AMX + '|' + PMX + '))?').exec(t) || rx('(\\d{1,2}):(\\d{2})(?: ?(' + AMX + '|' + PMX + '))?').exec(t) || rx('(\\d{1,2})() (' + AMX.replace('ص|', '') + '|' + PMX.replace('م|', '') + ')').exec(t);
    if (!m) return null; const v = clock(m[1], m[2], m[3]); return v == null ? null : { v, sure: !!m[3] || +m[1] > 12, i: m.index, e: m.index + m[0].length }; }

  // ---- places ----
  const HOME = 'الرياض|جده|مكه|مكه المكرمه|المدينه|المدينه المنوره|الدمام|الخبر|الظهران|الاحساء|القطيف|الجبيل|الطايف|تبوك|بريده|القصيم|عنيزه|حايل|ابها|خميس مشيط|جازان|جيزان|نجران|الباحه|سكاكا|الجوف|عرعر|ينبع|حفر الباطن|نيوم|العلا|riyadh|jeddah|makkah|mecca|madinah|medina|dammam|khobar|al khobar|dhahran|jubail|taif|tabuk|abha|jazan|najran|yanbu|hail|neom|alula';
  const FAR = 'دبي|ابوظبي|ابو ظبي|الشارقه|الامارات|البحرين|المنامه|قطر|الدوحه|الكويت|عمان|مسقط|مصر|القاهره|الاردن|لبنان|بيروت|تركيا|اسطنبول|لندن|بريطانيا|باريس|فرنسا|المانيا|ايطاليا|اسبانيا|امريكا|الهند|باكستان|بنغلاديش|بنقلاديش|الفلبين|اندونيسيا|ماليزيا|الصين|المغرب|تونس|اليمن|السودان|سوريا|العراق|نيبال|سريلانكا|dubai|abu dhabi|uae|bahrain|qatar|doha|kuwait|oman|muscat|egypt|cairo|jordan|amman|turkey|istanbul|london|uk|paris|france|germany|usa|india|pakistan|bangladesh|philippines|manila|china|nepal|sri lanka';
  const FARS = new Set(FAR.split('|')), bare = w => w.replace(/^ال/, '');
  function place(N) {
    const t = N.t, cut = (i, e, k) => ({ v: k || typed(N, i, e), i, e }), P = HOME + '|' + FAR, L = P.split('|').sort((a, b) => b.length - a.length);
    // «لجدة», «للرياض»: the preposition is part of the word
    for (const w of L) { const isAr = /[ء-ي]/.test(w), al = /^ال/.test(w); const m = isAr && (rx(al ? 'لل' + w.slice(2) : 'ل' + w).exec(t) || rx('(?:الي |في |ل |مدينه |زياره )' + w).exec(t)) || (!isAr && rx('(?:to |in |visit )' + w).exec(t)) || rx(w).exec(t);
      if (m && !(w === 'المغرب' && /(?:الساعه|\d|بعد|قبل|صلاه) ?المغرب/.test(t))) { const e = m.index + m[0].length, i0 = e - (al && m[0].startsWith('لل') ? w.length - 2 : w.length); return Object.assign(cut(i0, e, al && m[0].startsWith('لل') ? 'ال' + typed(N, i0, e) : ''), { i: m.index, far: FARS.has(w) }); } }
    // «إلى <مكان>» that is not a day, a number or a word of time
    const m = /(?:^| )(?:الي(?: مدينه| فرع)?|to(?: the)?) ((?!(?:يوم|بكره|بعد|نهايه|اخر|the end|do|take|request|get)(?: |$))[\p{L}]{3,}(?: (?!(?:من|الي|يوم|بكره|بعد|على|علي|عشان|علشان|بسبب|لمده|في|from|on|for|because|next|tomorrow)(?: |$))[\p{L}]{3,})?)/u.exec(t);
    if (m && !new RegExp('^(?:' + WDX + '|' + MONX + '|اليوم)(?: |$)').test(m[1])) { const i = m.index + m[0].length - m[1].length; return Object.assign(cut(i, i + m[1].length), { i: m.index }); }
    return null;
  }

  // ---- money ----
  function money(t, used) {
    const out = [], K = '(?: ?(الاف|الف|k|thousand))?(?: ?(?:ريال|ريالات|رس|ر س|sar|sr|riyals?))?';
    for (const m of t.matchAll(rx('(?:ب)?' + N1 + K + '(?! ?(?:%|٪))', 'gu'))) { if (used.some(u => m.index < u.e && m.index + m[0].length > u.i)) continue; const n = num(m[1]), said = /(ريال|رس|ر س|sar|sr|riyal)/.test(m[0]) || !!m[2]; if (!(n > 0) || (!/^\d/.test(m[1]) && !said)) continue; out.push({ v: n * (m[2] ? 1000 : 1), said, i: m.index, e: m.index + m[0].length }); }
    for (const [s, v] of [['الفين', 2000], ['ميتين|مييتين', 200], ['الف', 1000], ['ميه|مييه', 100], ['خمسمايه|خمسميه', 500]]) { const m = rx('(?:ب)?(?:' + s + ')(?: ?ريال)?').exec(t); if (m && !out.some(x => m.index < x.e && m.index + m[0].length > x.i) && !used.some(u => m.index < u.e && m.index + m[0].length > u.i)) out.push({ v, said: true, i: m.index, e: m.index + m[0].length }); }
    const s = out.filter(x => x.said || (out.some(y => y.said) && x.v >= 10)), z = (s.length ? s : out).sort((a, b) => a.i - b.i); z.all = out.length; return z;
  }
  function parts(t) {
    let m = rx('(?:علي |ب |في |over |in )?(?:' + N1 + ' )(?:اقساط|قسط|دفعات|دفعه|اشهر|شهور|شهر|months?|installments?|instalments?)').exec(t); if (m) return { n: num(m[1]), i: m.index, e: m.index + m[0].length };
    for (const [s, n] of [['شهرين|قسطين|دفعتين', 2], ['سنه|a year', 12], ['نص سنه|سته شهور', 6], ['شهر|شهر واحد|قسط واحد|دفعه وحده|دفعه واحده|مره وحده', 1]]) { m = rx('(?:علي |over |ب|in )' + (s.startsWith('شهر|') ? '' : '?') + '(?:' + s + ')').exec(t); if (m) return { n, i: m.index, e: m.index + m[0].length }; }
    return null;
  }

  // ---- which request ----
  const KINDS = [['punch', 'نسيت (?:ال)?(?:بصمه|ابصم|بصمتي)|نسيت (?:اسجل|تسجيل) (?:ال)?(?:حضور|انصراف|دخول|خروج|حضوري|انصرافي)|نسيان (?:ال)?بصمه|بصمه منسيه|forgot to (?:clock|punch)(?: in| out)?|(?:missed|forgotten) punch'],
    ['overtime', '(?:عمل|شغل|دوام|ساعات) (?:ال)?اضافي(?:ه)?|اوفر ?تايم|overtime'], ['remote', '(?:عمل|دوام|اعمل|اداوم|اشتغل|شغل) (?:عن بعد|عن بعيد|من البيت|من المنزل)|عن بعد|work(?:ing)? from home|remote(?:ly)?(?: work)?|wfh'],
    ['trip', 'انتداب|رحله عمل|مهمه عمل|سفره عمل|مهمه رسميه|business trip|work trip'], ['visa', '(?:ال)?تاشيره (?:ال)?(?:خروج|سفر)(?: و(?:ال)?عوده)?|خروج و(?:ال)?عوده|تاشيره|exit (?:and )?re ?-?entry(?: visa)?|exit visa'],
    ['advance', 'سلفه|سلفيه|سلفتين|salary advance|advance|loan'], ['expense', 'مصروف|مصاريف|مطالبه مصروفات|مطالبه|من جيبي|من حسابي|expenses?(?: claim)?|reimburse(?:ment)?|out of (?:my )?pocket'],
    ['permit', 'استيذان|استاذان|استاذن|اذن|(?:اطلع|اخرج|امشي) (?:بدري|مبكر|قبل|بكير)|(?:اتاخر|بتاخر)|permission|leave early|come (?:in )?late'], ['leave', 'اجازه|اجازتي|leave|vacation|day off|days off|time off']];
  const SUBS = [['annual', 'سنويه|السنويه|annual'], ['sick', 'مرضيه|مرضي|مريض|مريضه|تعبان|sick'], ['marriage', '(?:اجاز(?:ه|تي) (?:ال)?)زواج|زواجي|عرسي|marriage|my wedding'], ['birth', 'مولود|مولودي|زوجتي ولدت|paternity'], ['maternity', 'وضع|الوضع|امومه|ولاده|maternity'], ['hajj', 'حج|الحج|hajj'], ['exam', 'اختبار|اختبارات|امتحان|امتحانات|exams?'],
    ['unpaid', 'بدون راتب|بلا راتب|من غير راتب|بدون اجر|unpaid'], ['comp', 'تعويضيه|compensatory'], ['death2', 'وفاه (?:اخوي|اخي|اختي|اخو|اخت)'], ['death', 'وفاه|عزاء|bereavement']];
  const WANT = '(?:ابي|ابغي|ابغا|ابا|بغيت|ودي|بدي|عايز|عاوز|محتاج|احتاج|نفسي|اريد|ارغب|اطلب|نطلب|قدم|اقدم|ارفع|ارفعلي|جهز|جهزلي|سو|سوي|سولي|اسوي|عطني|اعطني|ممكن|طلب|تكفي|i want|i need|i would like|i d like|please|request|apply for|book me|submit|can i (?:have|get|take)|could i (?:have|get|take)|i forgot|give me)';
  // a question, somebody else's request, a request already made, or something to do with one that exists: none of them is a new request
  const NOT = 'كم|كيف|كيفيه|طريقه|وش|ايش|شو|شنو|ماذا|ما هي|ما هو|متي|هل|ليش|ليه|لماذا|مين|منو|من اللي|وين|اين|فين|منين|شروط|شرط|نظام|بالنظام|نظاما|ماده|الماده|قانون|يحق|يجوز|استحق|مسموح|سياسه|احسب|حساب|تنحسب|تحسب|ينخصم|يخصم|يخصمون|اعرف|افهم|اشرح|الفرق|رصيد|رصيدي|باقي|لو|اذا|حد|اقصي|اكثر|اقل|انواع|نوع'
    + '|الغي|الغاء|الغ|احذف|اعدل|عدل|تعديل|اشوف|اعرض|ورني|اطبع|اعتمد|اعتماد|اوافق|ارفض|رفض|رفضو|رفضوا|رفضت|وافق|وافقو|وافقوا|انرفض|انرفضت|اراجع|تاخر طلب|وصل|وصلت|صرفو|صرفوا|نزلت|اسجل قيد|قيد|سجلت|طلبت|قدمت|رفعت|اخذت|خذيت|كنت|راحت|موظف|الموظف|موظفه|موظفين|الموظفين|موظفيني|عامل|العامل|عمال|زميلي|زميل|فريقي|القسم|يبي|يبغي|يبغا|تبي|طلب مني|له|لهم|تقويم|رسميه|العيد|اليوم الوطني|اضيف|اضافه|انشي|اسوي نوع|اعداد|اعدادات'
    + '|اجر|اجره|الاداره|الفروع|يتوزع|توزيع|وزع|اغير|غير|تغيير|عندنا'
    + '|how|what|when|why|who|whose|which|where|does|do i|is|are|am i|if|policy|rules?|entitled|law|article|balance|left|cancel|delete|edit|approve|reject|employee|employees|staff|his|her|their|calculate|remaining|allowed|max|maximum|calendar|status|refused|rejected|approved';
  const isQ = t => /^من (?:في|عنده|عندها|اللي|هو|هي|غايب|مجاز)(?: |$)/.test(t) || rx(NOT).test(t.replace(/(?:^| )(?:رسميه|(?:بدون|من غير|بلا) اجر)(?= |$)/g, ' '));
  const WHY = /(?:^| )(بسبب|لظروف|لظرف|عشان|علشان|عشاني|لان|لاني|لأجل|لاجل|والسبب|السبب|لغرض|بغرض|لحضور|لزياره|because of|because|due to|reason)(?: |:)/;
  // words that may stand before the detail when a sentence opens with the request itself («إجازة سنوية من الأحد»); a person's name does not
  const FILL = new RegExp('^(?:' + SUBS.map(x => x[1]).join('|') + '|من|الي|حتي|لين|يوم|يومي|في|علي|لمده|مده|و|عن|بعد|ل|ب|خارج|المملكه|داخل|السعوديه|خارجيه|عمل|اضافيه?|لي|واحد|واحده|كامل|كامله|ابتداء|بدايه|بدايتها|تبدا|تبدي|بتاريخ|تاريخ|شهر|قادم|القادم|الجاي|الشهر|الساعه|ونص|ريال|رس|بمبلغ|مبلغ|قيمته|قيمه|بقيمه|مبكر|بدري|مفرده|متعدده|for|on|from|to|until|till|of|starting|in|over|the|and|at|next|this|sar|riyals?|visa|work|claim)$');

  function kindOf(t) { for (const [k, s] of KINDS) { const m = rx('(?:ال)?(?:' + s + ')').exec(t); if (m) return { k, i: m.index, e: m.index + m[0].length }; } return null; }

  // the parts of a request in the text, whatever the kind
  function pick(N, k, o) {
    const r = { ask: [] }, wm = WHY.exec(N.t); let t = N.t, used = [];
    if (wm) { const s = /^ل(?:حضور|زياره)$/.test(wm[1]) ? wm.index + wm[0].indexOf(wm[1]) + 1 : wm.index + wm[0].length, stop = rx(WANT + ' .*').exec(N.t.slice(s)), e = stop ? s + stop.index : N.t.length;
      r.why = typed(N, s, e).replace(/^[\s:،,]+|[\s.،,؟?]+$/g, ''); t = N.t.slice(0, wm.index) + ' '.repeat(e - wm.index) + N.t.slice(e); }
    // a bare number takes the month said after the other end: «من 5 الى 8 يناير»، «5 و 6 يناير»
    const DD = k !== 'permit' && k !== 'punch' && k !== 'overtime', dated = s => days(s, o).filter(x => !used.some(u => x.i < u.e && x.e > u.i));
    let rng = null; const J = '(?: ?(?:الي|لين|حتي|ل|و|to|till|until|and|-) ?)';
    if (DD) { const m = rx('(?:من |from |يومي |يوم |بين )?(\\d{1,2})' + J + '(\\d{1,2}) (?:من )?(?:شهر )?(' + MONX + '|' + HMONX + ')').exec(t);
      if (m) { const h = !moOf(MON, m[3]), a = days(m[1] + ' ' + m[3], o)[0], b = days(m[2] + ' ' + m[3], o)[0]; if (a && b) rng = { a, b, i: m.index, e: m.index + m[0].length, h }; }
      else if (k !== 'advance' && k !== 'expense') { const x = rx('(?:من |from |يومي )(?:يوم )?(\\d{1,2})' + J + '(?:يوم )?(\\d{1,2})(?: ?(?:الشهر|شهر الجاي|الشهر الجاي|الشهر القادم))?(?! ?(?:ساع|ايام|يوم|م |ص |:))').exec(t); if (x) { const nx = /الجاي|القادم/.test(x[0]), a = dom(+x[1], o.today, nx); let b = a && a.d ? dom(+x[2], +x[2] >= +x[1] ? a.d : o.today, false) : null; if (a && b) rng = { a, b, i: x.index, e: x.index + x[0].length }; } } }
    let ds = dated(t); if (rng) { ds = ds.filter(x => x.e <= rng.i || x.i >= rng.e); }
    if (ds.some(x => x.bad) || (rng && (rng.a.bad || rng.b.bad))) r.ask.push({ c: 'bad' });
    ds = ds.filter(x => x.d);
    // «الأحد 3 يناير»: one day said twice; when the two do not agree the person says which
    for (let i = 0; i + 1 < ds.length; i++) { const a = ds[i], b = ds[i + 1]; if (a.wd && !b.wd && /^(?:الموافق|بتاريخ|يوم|the)?$/.test(t.slice(a.e, b.i).trim())) { if (dow(a.d) !== dow(b.d)) r.ask.push({ c: 'which', a: a.d, b: b.d }); ds.splice(i, 2, Object.assign({}, b, { i: a.i })); } }
    if (k === 'leave' && rx('(?:نص|نصف) يوم|half (?:a )?day').test(t)) r.ask.push({ c: 'half' });
    // a second day is counted from the first: «من الخميس إلى الأحد» is the Sunday after that Thursday
    const link = (a, b) => rx('(?:الي|لين|حتي|ل|و|to|till|until|and|-)(?: يوم| نهايه| اخر)?').test(t.slice(a.e, b.i).trim()) && t.slice(a.e, b.i).trim().split(' ').length <= 2;
    const upto = (a, b) => /^(?:الي|لين|حتي|ل|to|till|until|-)/.test(t.slice(a.e, b.i).trim());
    let from = '', to = '', open = false;
    if (rng) { from = rng.a.d; to = rng.b.d; used.push(rng); }
    else if (ds.length) {
      const a = ds[0]; let b = ds[1]; used.push(...ds);
      if (b && b.wd && a.d && b.d < a.d) b = Object.assign({}, b, { d: add(b.d, 7), alt: null });
      if (b && b.wd && a.alt && link(a, b)) b = Object.assign({}, b, { alt: null });
      if (a.alt) r.ask.push({ c: 'two', a: a.d, b: a.alt, w: a.w, i: a.i, e: a.e }); if (b && b.alt) r.ask.push({ c: 'two', a: b.d, b: b.alt, w: b.w, i: b.i, e: b.e });
      if (b && !link(a, b) && b.d !== a.d) r.ask.push({ c: 'which', a: a.d, b: b.d });
      else if (b && ds.length > 2) r.ask.push({ c: 'which', a: a.d, b: b.d });
      else if (b && !upto(a, b) && Math.abs(diff(a.d, b.d)) !== 1) r.ask.push({ c: 'apart', a: a.d, b: b.d });   // «الأحد والأربعاء»: two days, or all between them?
      r.wd = !!a.wd; from = a.d; to = b ? b.d : ''; open = !b && rx('(?:من|ابتداء من|بدايه من|بدايتها|تبدا|from|starting(?: from)?|starting on)(?: يوم| تاريخ)?$').test(t.slice(0, a.i).trim());
      if (!b && /(?:^| )(?:الي|لين|حتي|until|till)(?: يوم)?$/.test(t.slice(0, a.i).trim())) { to = a.d; from = ''; }
    }
    if (rx('(?:ال)?اسبوع (?:الجاي|القادم|المقبل)|(?:ال)?شهر (?:الجاي|القادم|المقبل)|next (?:week|month)').test(t) && !from) r.ask.push({ c: 'week' });
    const du = DD && k !== 'expense' && k !== 'advance' ? lasting(blank(t, used)) : null;
    if (du) { used.push(du); if (from && !to) { to = du.month ? plusMonth(from) : add(from, du.n - 1); open = false; } else if (from && to) { if (!du.month && diff(from, to) + 1 !== du.n) r.ask.push({ c: 'count', n: du.n, m: diff(from, to) + 1 }); } else if (to) from = add(to, 1 - (du.n || 30)); else r.n = du.month ? 30 : du.n; }
    Object.assign(r, { from, to, open });
    const past = k === 'punch' ? '' : k === 'expense' || k === 'advance' ? '' : k === 'overtime' ? add(o.today, -7) : o.today;
    if (past && ((from && from < past) || (to && to < past))) r.ask.push({ c: 'past', a: from && from < past ? from : to });
    if (k === 'punch' && from > o.today) r.ask.push({ c: 'future', a: from });
    if (from && to && to < from) r.ask.push({ c: 'order', a: from, b: to });
    if (['permit', 'overtime', 'punch'].includes(k)) {
      const u = blank(t, used), sp = span(u), h = hours(sp ? blank(u, [sp]) : u); if (sp) { used.push(sp); r.t1 = hm(sp.a); r.t2 = hm(sp.b); r.h = (sp.b - sp.a) / 60; }
      if (h) { used.push(h); if (r.h && r.h !== h.n) r.ask.push({ c: 'hours', n: h.n, m: r.h }); r.h = h.n; }
      const p = sp ? null : one(blank(t, used)); if (p) { used.push(p); r.at = hm(p.v); r.sure = p.sure; r.v = p.v; }
      const pt = rx('(' + ['الصبح', 'الصباح', 'صباحا', 'الظهر', 'العصر', 'المغرب', 'العشاء', 'الليل', 'مساء', 'اول الدوام', 'اخر الدوام', 'نهايه الدوام', 'بدايه الدوام', 'in the morning', 'in the afternoon', 'morning', 'afternoon'].join('|') + ')').exec(blank(t, sp || p ? used : used)); if (pt) { r.part = typed(N, pt.index, pt.index + pt[0].length); used.push({ i: pt.index, e: pt.index + pt[0].length }); }
    }
    if (k === 'advance') { const mm = rx('(?:' + N1 + ' ?(?:ريال )?(?:كل شهر|شهريا|بالشهر|a month|per month|monthly)|(?:كل شهر|شهريا) ' + N1 + ')').exec(t); if (mm) { r.each = num(mm[1] || mm[2]); used.push({ i: mm.index, e: mm.index + mm[0].length }); }
      const q = parts(blank(t, used)); if (q) { r.inst = q.n; used.push(q); } }
    if (k === 'advance' || k === 'expense') { const ms = money(blank(t, used), used); if (ms.length) { r.amount = ms[0].v; used.push(ms[0]); r.sums = ms.all; if (ms.length > 1) r.ask.push({ c: 'sum', a: ms[0].v, b: ms[1].v }); } if (r.each && r.amount && !r.inst) r.inst = Math.ceil(r.amount / r.each); }
    if (k === 'trip' || k === 'leave') { const N2 = Object.assign({}, N, { t: blank(t, used) }), p = place(N2); if (p && (k === 'trip' || p.far)) { r.dest = p.v; r.far = !!p.far; used.push(p); } if (rx('خارج (?:المملكه|السعوديه|البلد)|خارجيه|abroad|outside (?:the kingdom|saudi)').test(t)) r.far = true; }
    r.rest = { t, used }; return r;
  }
  const blank = (t, us) => us.reduce((x, u) => x.slice(0, u.i) + '|'.repeat(u.e - u.i) + x.slice(u.e), t);
  // what is left of an expense after the amount and the opening words: what it was for
  function leftOver(N, r, k) {
    let s = blank(r.rest.t, r.rest.used.concat([k])); for (const m of s.matchAll(rx(WANT + '|دفعت|صرفت|سجل|سجلي|ارفع|علي|عن|حق|قيمه|بقيمه|بمبلغ|مبلغ|من|في|لي|for|paid|of|spent|i|my|an?|the|ريال|طلب|مطالبه|مصاريف|مصروف|من جيبي|من حسابي|out of pocket', 'gu'))) s = s.slice(0, m.index) + '|'.repeat(m[0].length) + s.slice(m.index + m[0].length);
    const w = [...s.matchAll(/[\p{L}][\p{L}\p{N}]*(?: [\p{L}][\p{L}\p{N}]*)*/gu)].map(m => typed(N, m.index, m.index + m[0].length)).filter(x => x.length > 1); return w.join(' ').slice(0, 120);
  }

  // the request in a sentence, or null when it is not one. o = { today, hijri(y, m, d) → a date }
  function read(text, o, prev) {
    const N = norm(text), t = N.t; if (!t || t.length > 300) return null;
    if (prev) return answer(N, o, prev);
    const wm = WHY.exec(t), head = wm ? t.slice(0, wm.index) + ' ' + (rx(WANT + ' .*').exec(t.slice(wm.index)) || [''])[0] : t;   // «عشان كم موعد» in the reason is no question
    const K = kindOf(head); if (!K || isQ(head)) return null;
    const K0 = kindOf(t), want = rx(WANT).test(head) || /^نسيت|^i forgot/.test(head) || (K.k === 'expense' && rx('دفعت|صرفت|paid|spent').test(head));
    const r = pick(N, K.k, o), has = r.from || r.to || r.h || r.amount || r.at || r.n || r.dest || r.ask.length;
    if (!want) {   // it opens with the request itself: only the words of a request may follow, with a real detail among them
      if (t.slice(0, K.i).trim().split(' ').some(w => w && !FILL.test(w)) || !(K.k === 'leave' || K.k === 'trip' || K.k === 'remote' ? r.from || r.to || r.ask.length : K.k === 'permit' || K.k === 'overtime' ? r.h || r.from : r.amount || r.from)) return null;
      const rest = blank(r.rest.t, r.rest.used.concat([K0])).replace(/[|\-]+/g, ' ').trim().split(/ +/).filter(Boolean);
      if (K.k !== 'expense' && rest.some(w => !FILL.test(w))) return null;
    }
    if (r.sums > 2) return null;   // a sum over several figures is not one expense
    return done(N, K.k, r, K0, o, !!has);
  }
  // the answer to «what is missing»: read with the kind already known, and put over what was understood before
  function answer(N, o, prev) {
    if (N.t.split(' ').length > 8 || isQ(N.t) || kindOf(N.t)) return null;
    const r = pick(N, prev.k, o), p = prev.r;
    if (prev.k === 'advance' && r.amount && p.amount && !r.inst && r.amount <= 24 && !p.inst) { r.inst = r.amount; r.amount = p.amount; }
    if (r.wd && !r.to && p.from && !p.to && p.open) while (r.from < p.from) r.from = add(r.from, 7);
    if (r.from && !r.to && p.from && !p.to && p.open && r.from >= p.from) { r.to = r.from; r.from = p.from; }
    if (!(r.from || r.to || r.h || r.amount || r.inst || r.at || r.n || r.dest || r.why)) return null;
    const m = {}; for (const x of ['from', 'to', 'n', 'h', 't1', 't2', 'at', 'v', 'sure', 'part', 'amount', 'inst', 'dest', 'far', 'why']) m[x] = r[x] || p[x];
    if (r.from && !r.to) m.to = p.n || (p.from && p.to) ? add(r.from, (p.n || diff(p.from, p.to) + 1) - 1) : '';
    if (!r.from && r.n && p.from) m.to = add(p.from, r.n - 1);
    m.ask = r.ask.slice(); if (m.from && m.to && m.to < m.from && !m.ask.some(x => x.c === 'order')) m.ask.push({ c: 'order', a: m.from, b: m.to });
    m.open = !!(m.from && !m.to && (r.from ? r.open : p.open)); m.rest = { t: '', used: [] };
    return done(N, prev.k, m, null, o, true, prev);
  }
  function done(N, k, r, K, o, has, prev) {
    const t = N.t, f = {}, got = [], miss = [], put = (n, v) => { if (v !== '' && v != null) f[n] = v; }, see = (c, v) => got.push([c, v]);
    let sub = prev ? prev.sub : '';
    const span2 = (a, b, solo) => { if (r.from) { put(a, r.from); see('from', r.from); } else miss.push('from'); const to = r.to || (r.from && !r.open && solo ? r.from : ''); if (to) { put(b, to); if (to !== r.from) see('to', to); if (r.from && to >= r.from) see('days', diff(r.from, to) + 1); } else { if (r.from) miss.push('to'); if (r.n) see('days', r.n); } };
    if (k === 'leave') {
      if (!prev) { const s = SUBS.find(([, x]) => rx(x).test(t)); sub = s ? s[0] : ''; }
      if (r.far && (!sub || sub === 'annual')) sub = 'annual_out'; if (sub) { put('sub', sub); see('sub', sub); } else miss.push('sub');
      span2('from', 'to', true); if (sub === 'annual_out') { if (r.dest) { put('dest', r.dest); see('dest', r.dest); } else miss.push('dest'); } if (r.why) { put('note', r.why); see('why', r.why); }
    } else if (k === 'permit') {
      const d = r.from; if (d) { put('from', d); see('day', d); } else miss.push('day');
      if (r.h) { if (r.h > 4 || r.h < 0.5) r.ask.push({ c: 'permit', n: r.h }); else { put('hours', r.h); see('hours', r.h); } } else miss.push('hours');
      const tm = r.t1 ? [r.t1, r.t2] : r.at ? [r.at] : null; if (tm) see('time', tm); else if (r.part) see('part', r.part);
      f.when = tm || (r.part ? [r.part] : null); if (r.why) { put('note', r.why); see('why', r.why); }
    } else if (k === 'punch') {
      const d = r.from; if (d) { put('pday', d); see('day', d); } else miss.push('day');
      const out = rx('(?:ال)?(?:انصراف|انصرافي|خروج|خروجي|طلعه)|out').test(t) || (prev && prev.out), inn = rx('(?:ال)?(?:دخول|حضور|حضوري|دخولي)|in').test(t); r.out = !!out;
      if (r.at && (r.sure || (!out && r.v >= 300 && r.v < 720))) { put(out ? 'pout' : 'pin', r.at); see(out ? 'pout' : 'pin', r.at); } else miss.push(out && !inn ? 'pout' : inn && !out ? 'pin' : 'ptime'); if (r.why) { put('note', r.why); see('why', r.why); }
    } else if (k === 'advance') {
      if (r.amount) { put('amount', r.amount); see('amount', r.amount); } else miss.push('amount');
      if (r.inst) { if (r.inst > 24 || r.inst < 1 || r.inst % 1) r.ask.push({ c: 'inst', n: r.inst }); else { put('inst', r.inst); see('inst', r.inst); } } else miss.push('inst'); if (r.why) { put('note', r.why); see('why', r.why); }
    } else if (k === 'expense') {
      if (r.amount) { put('amount', r.amount); see('amount', r.amount); } else miss.push('amount'); const lo = K ? leftOver(N, r, K) : (prev && prev.f.note) || '', y = /^(?:تنصرف|ترجع|تصرف|يرجع|تتعوض)/.test(norm(r.why).t) ? '' : r.why, w = lo && (lo.split(' ').length <= 5 || !y) ? lo.split(' ').slice(0, 8).join(' ') : y || ''; if (w) { put('note', w); see('what', w); f.cat = w; } else miss.push('what');
    } else if (k === 'trip') {
      if (r.dest) { put('tdest', r.dest); see('dest', r.dest); } else miss.push('dest'); if (r.far) f.tabroad = true; span2('trfrom', 'trto', true); if (r.why) { put('tpurp', r.why); see('aim', r.why); } else miss.push('aim');
    } else if (k === 'overtime') {
      if (r.from) { put('otday', r.from); see('day', r.from); } else miss.push('day'); if (r.h) { if (r.h > 12) r.ask.push({ c: 'ot', n: r.h }); else { put('othours', r.h); see('hours', r.h); } } else miss.push('hours'); if (r.why) { put('otwhy', r.why); see('why', r.why); } else miss.push('why');
    } else if (k === 'remote') {
      span2('rmfrom', 'rmto', true); if (rx('من (?:البيت|المنزل)|from home').test(t)) f.home = true; if (r.why) { put('rmwhy', r.why); see('why', r.why); } else miss.push('why');
    } else if (k === 'visa') {
      if (r.from) { put('tfrom', r.from); see('from', r.from); } else miss.push('from'); if (r.to) { put('tto', r.to); see('to', r.to); } else miss.push('to'); if (rx('متعدده|multiple').test(t)) put('vtype', 'multiple');
    }
    // the same sentence with the day written out: one tap answers «which Sunday?»
    r.ask.forEach(x => { if (x.c === 'two' && x.i != null && !prev) x.opts = [x.a, x.b].map(d => [d, (N.s.slice(0, N.map[x.i]) + ' ' + d + ' ' + N.s.slice((N.map[x.e - 1] || 0) + 1)).replace(/\s+/g, ' ').trim()]); });
    return { k, sub, f, got, miss, ask: r.ask, has, r, out: r.out };
  }

  // ---- the commands of HR and finance ----
  function cmd(text) {
    const N = norm(text), t = N.t; if (!t || t.length > 200) return null; const p = '(?:(?:ابي|ابغي|ابغا|ودي|ممكن|لو سمحت|اريد|please|رشيد|يا رشيد) )*(?:منك |انك |تكفي )?';
    const Q = rx('كم|كيف|كيفيه|طريقه|وش|ايش|شو|متي|هل|ليش|لماذا|مين|وين|اين|how|what|when|why|who|where|does|is|are'); if (Q.test(t)) return null;
    const job = s => { const m = /(?:^| )(?:علي |ل|في |حق |for (?:the )?|of (?:the )?)?(?:ال)?(?:وظيفه|وظيفتنا|شاغر|منصب|لوظيفه|للوظيفه|opening|position|job)(?: (?:ال)?(?:شاغره))? ?(.*)$/.exec(s); let i, e = s.length;
      if (m && m[1]) i = m.index + m[0].length - m[1].length; else { const x = /(?:^| )(?:for|علي) (?:the |an? )?(.+?)(?: (?:job|position|opening))?$/.exec(s); if (!x || /^(?:ال|هذه ال)?(?:وظيفه|وظيفتنا|شاغر|منصب|job|position|opening)$/.test(x[1])) return ''; i = x.index + x[0].indexOf(x[1]); e = i + x[1].length; }
      return typed(N, i, e).replace(/[\s؟?.،,]+$/, ''); };
    if (new RegExp('^' + p + '(?:ا?فرز|افرزلي|فرزلي|صنف|رتب|حلل|sort|screen|rank|triage)(?: لي)? (?:the )?(?:كل )?(?:ال)?(?:متقدمين|مرشحين|سير|السير الذاتيه|applicants|candidates|cvs|resumes)(?: |$)').test(t)) return { c: 'sort', job: job(t) };
    if (new RegExp('^' + p + '(?:رتب|رتبلي|جدول|جدوللي|نسق|حدد|جهز|schedule|arrange|plan|set up|organi[sz]e)(?: لي)? (?:the )?(?:مواعيد |جدول )?(?:ال)?(?:مقابلات|مقابله|interviews?)(?: |$)').test(t)) return { c: 'meet', job: job(t) };
    if (new RegExp('^' + p + '(?:راجع|راجعلي|دقق|افحص|شيك|شيك علي|review|check|audit)(?: لي)? (?:علي )?(?:the |this month s |this month )?(?:مسير(?: الرواتب| رواتب)?|(?:ال)?رواتب|المسير|payroll)(?: (?:هذا الشهر|هالشهر|الشهر|هذا|لهذا الشهر|this month|for this month|حق هالشهر))?$').test(t)) return { c: 'pay' };
    return null;
  }

  // ---- an opening's candidates by its own requirements ----
  const RANK = { secondary: 1, diploma: 2, bachelor: 3, master: 4, phd: 5 };
  const mustOf = q => { q = q || {}; return (q.must || []).filter(Boolean).length + (+q.years > 0 ? 1 : 0) + (q.edu ? 1 : 0) + (q.langs || []).length + (q.certs || []).length; };
  // c = { m: the analysis (cvmatch.js), cv: has a file, err: could not be read } · q = the requirements → { g: fit | look | not | todo, ok: […], no: […] }
  function group(c, q) {
    const m = c.m; if (c.err || !c.cv) return { g: 'look', ok: [], no: [], why: c.cv ? 'unread' : 'nocv' }; if (!m || c.fresh === false) return { g: 'todo', ok: [], no: [] };
    const ok = (m.matched || []).map(x => ({ k: 'must', t: x.term, ev: x.evidence })), no = (m.missing || []).map(x => ({ k: 'must', t: x }));
    if (+q.years > 0) (+m.years >= +q.years ? ok : no).push({ k: 'years', has: +m.years || 0, need: +q.years });
    if (q.edu) ((RANK[m.edu] || 0) >= RANK[q.edu] ? ok : no).push({ k: 'edu', has: m.edu || '', need: q.edu });
    (q.langs || []).forEach(l => ((m.langs || []).includes(l) ? ok : no).push({ k: 'lang', t: l })); (q.certs || []).forEach(l => ((m.certs || []).includes(l) ? ok : no).push({ k: 'cert', t: l }));
    return { g: !no.length ? 'fit' : no.length === 1 ? 'look' : 'not', ok, no, nice: (m.nice_matched || []).map(x => x.term) };
  }

  // ---- the free times of all the interviewers ----
  // ds = interview_busy's days · o = { from, to: the hours HR gave (minutes), wd: the week days, mins, gap, n: how many, now: {d, m} }
  // → { slots: [{ d, m }], why: { holiday, leave, trip, rest, day, busy }: the days nobody could meet and what stopped them }
  function slots(ds, o) {
    const out = [], why = {}, no = (k, d) => { (why[k] = why[k] || []).push(d); }, step = 5;
    for (const x of ds || []) {
      if (out.length >= o.n) break; if (!o.wd.includes(x.dow)) { no('day', x.d); continue; }
      const off = x.emps.find(e => e.off); if (off) { no(off.off, x.d); continue; }
      let a = o.from, z = o.to; x.emps.forEach(e => { if (e.f != null) { a = Math.max(a, e.f); z = Math.min(z, e.t); } });
      if (o.now && o.now.d === x.d) a = Math.max(a, o.now.m + 120);   // a candidate needs two hours at least (the link does not offer nearer times either)
      a = Math.ceil(a / step) * step; const bz = x.emps.flatMap(e => (e.busy || []).map(b => [b[0], b[1], b[2] === 'interview' ? o.gap : 0])).concat((x.room || []).map(b => [b[0], b[1], 0])); let got = 0;
      for (let t = a; t + o.mins <= z && out.length < o.n;) {
        const hit = bz.filter(b => t < b[1] + b[2] && t + o.mins + b[2] > b[0]); if (hit.length) { t = Math.ceil(Math.max(...hit.map(b => b[1] + b[2])) / step) * step; continue; }
        out.push({ d: x.d, m: t }); got++; t += o.mins + o.gap;
      }
      if (!got) no('busy', x.d);
    }
    return { slots: out, why };
  }
  // a time HR wrote by hand against the same days: '' or what it runs into
  function clash(ds, d, m, mins) {
    const x = (ds || []).find(y => y.d === d); if (!x) return 'range'; const off = x.emps.find(e => e.off); if (off) return off.off;
    if (x.emps.some(e => e.f != null && (m < e.f || m + mins > e.t))) return 'shift';
    const b = x.emps.flatMap(e => e.busy || []).concat(x.room || []).find(y => y[0] < m + mins && y[1] > m); return b ? b[2] : '';
  }
  return { read, cmd, group, mustOf, slots, clash, hm, norm, days };
})();
if (typeof module !== 'undefined') module.exports = DOP;
