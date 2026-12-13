// Phrasebook slots (0250): the changing part of a work sentence, read from a message in any of the seven languages and written
// back in the reader's language. {d} a day, {t} a time of day, {q} a duration, {m} an amount in riyals ({n} names: phrases.ts).
// Pure functions, tested in slots_test.ts. Dates are read day/month (as written in Saudi Arabia).
import type { Lang } from './translate.ts';

export type Kind = 'n' | 'd' | 't' | 'q' | 'm';
export const SLOT: Record<Kind, string> = { n: '', d: '', t: '', q: '', m: '' };
export const KIND_OF: Record<string, Kind> = { '': 'n', '': 'd', '': 't', '': 'q', '': 'm' };

// digits of every script → 0-9 (also used by norm in phrases.ts)
export const asciiDigits = (s: string) => s.replace(/[٠-٩۰-۹०-९০-৯]/g, c => {
  const n = c.charCodeAt(0); return String(n - (n >= 0x09E6 ? 0x09E6 : n >= 0x0966 ? 0x0966 : n >= 0x06F0 ? 0x06F0 : 0x0660));
});

// the same light normalisation as phrases.ts norm(), for the word lists below (kept here to avoid an import cycle)
const n0 = (s: string) => asciiDigits(s.normalize('NFKC').toLowerCase()).replace(/[ً-ٰٟـ]/g, '')
  .replace(/[أإآٱ]/g, 'ا').replace(/[ىیۍې]/g, 'ي').replace(/ؤ/g, 'و').replace(/ئ/g, 'ي').replace(/[ةۃ]/g, 'ه').replace(/[ہھ]/g, 'ه')
  .replace(/ک/g, 'ك').replace(/\s+/g, ' ').trim();
const set = (xs: string[]) => new Set(xs.map(n0));

// ---------- numbers written as words (1–12 and a few more) ----------
const NUMW: [number, string[]][] = [
  [1, ['واحد', 'وحده', 'واحده', 'one', 'a', 'an', 'ek', 'ایک', 'एक', 'isa', 'isang', 'এক', 'ak', 'ekta', '一', '一个']],
  [2, ['اثنين', 'اثنان', 'ثنين', 'اتنين', 'two', 'do', 'دو', 'दो', 'dalawa', 'দুই', 'dui', '二', '两', '两个']],
  [3, ['ثلاث', 'ثلاثه', 'تلات', 'تلاته', 'three', 'teen', 'tin', 'تین', 'तीन', 'tatlo', 'তিন', '三', '三个']],
  [4, ['اربع', 'اربعه', 'four', 'char', 'chaar', 'چار', 'चार', 'apat', 'চার', '四', '四个']],
  [5, ['خمس', 'خمسه', 'five', 'panch', 'paanch', 'پانچ', 'पांच', 'पाँच', 'lima', 'পাঁচ', '五', '五个']],
  [6, ['ست', 'سته', 'six', 'chhe', 'che', 'چھ', 'छह', 'छः', 'anim', 'ছয়', '六', '六个']],
  [7, ['سبع', 'سبعه', 'seven', 'saat', 'سات', 'सात', 'pito', 'সাত', '七', '七个']],
  [8, ['ثمان', 'ثمانيه', 'تمن', 'تمانيه', 'eight', 'aath', 'آٹھ', 'आठ', 'walo', 'আট', '八', '八个']],
  [9, ['تسع', 'تسعه', 'nine', 'nau', 'نو', 'नौ', 'siyam', 'নয়', '九', '九个']],
  [10, ['عشر', 'عشره', 'ten', 'das', 'دس', 'दस', 'sampu', 'দশ', '十', '十个']],
  [11, ['احدعش', 'احد عشر', 'eleven', 'gyarah', 'گیارہ', 'ग्यारह', 'labing-isa', 'এগারো', '十一']],
  [12, ['اثنعش', 'اطنعش', 'اثنا عشر', 'twelve', 'barah', 'بارہ', 'बारह', 'labindalawa', 'বারো', '十二']],
  [15, ['خمسطعش', 'خمسة عشر', 'fifteen', 'pandrah', 'پندرہ', 'पंद्रह', 'labinlima', 'পনেরো', '十五']],
  [20, ['عشرين', 'twenty', 'bees', 'بیس', 'बीस', 'dalawampu', 'বিশ', '二十']],
  [30, ['ثلاثين', 'thirty', 'tees', 'تیس', 'तीस', 'tatlumpu', 'ত্রিশ', '三十']],
];
const NUM = new Map<string, number>(); for (const [v, ws] of NUMW) for (const w of ws) NUM.set(n0(w), v);
const num = (s: string): number | null => {
  const t = s.trim().replace(/,(?=\d{3}\b)/g, '');
  if (/^\d+(\.\d+)?$/.test(t)) return Number(t);
  return NUM.has(t) ? NUM.get(t)! : null;
};

// ---------- {d} a day ----------
type DayId = 'today' | 'tomorrow' | 'after' | 'yesterday' | 'sun' | 'mon' | 'tue' | 'wed' | 'thu' | 'fri' | 'sat' | 'thisweek' | 'nextweek' | 'nextmonth';
const DAY_IN: Record<DayId, string[]> = {
  today: ['اليوم', 'اليوم ذا', 'هاليوم', 'today', 'tdy', 'aaj', 'aj', 'آج', 'आज', 'ngayon', 'ngayong araw', 'আজ', 'ajke', 'আজকে', '今天', '今日'],
  tomorrow: ['بكره', 'بكرا', 'باكر', 'باجر', 'غدا', 'غد', 'tomorrow', 'tmrw', 'tomorow', 'tmr', 'kal', 'کل', 'कल', 'bukas', 'আগামীকাল', 'কাল', 'kalke', 'আগামী কাল', '明天', '明日'],
  after: ['بعد بكره', 'بعد بكرا', 'بعد غد', 'بعد باكر', 'day after tomorrow', 'the day after tomorrow', 'parson', 'parso', 'پرسوں', 'परसों', 'sa makalawa', 'makalawa', 'পরশু', '后天'],
  yesterday: ['امس', 'البارحه', 'امبارح', 'yesterday', 'kahapon', 'গতকাল', '昨天'],
  sun: ['الاحد', 'احد', 'sunday', 'sun', 'itwar', 'اتوار', 'रविवार', 'इतवार', 'linggo', 'রবিবার', 'robibar', '周日', '星期日', '星期天', '礼拜天'],
  mon: ['الاثنين', 'الاتنين', 'الثنين', 'اثنين', 'monday', 'mon', 'peer', 'pir', 'پیر', 'सोमवार', 'lunes', 'সোমবার', 'shombar', '周一', '星期一'],
  tue: ['الثلاثاء', 'الثلاثا', 'التلات', 'الثلوث', 'tuesday', 'tue', 'mangal', 'منگل', 'मंगलवार', 'martes', 'মঙ্গলবার', 'mongolbar', '周二', '星期二'],
  wed: ['الاربعاء', 'الاربعا', 'الاربع', 'wednesday', 'wed', 'budh', 'بدھ', 'बुधवार', 'miyerkules', 'বুধবার', 'budhbar', '周三', '星期三'],
  thu: ['الخميس', 'خميس', 'thursday', 'thu', 'jumerat', 'jumeraat', 'جمعرات', 'गुरुवार', 'वीरवार', 'huwebes', 'বৃহস্পতিবার', '周四', '星期四'],
  fri: ['الجمعه', 'جمعه', 'friday', 'fri', 'juma', 'jumma', 'جمعہ', 'शुक्रवार', 'jumma ko', 'biyernes', 'শুক্রবার', 'shukrobar', '周五', '星期五'],
  sat: ['السبت', 'سبت', 'saturday', 'sat', 'sanichar', 'سنیچر', 'ہفتہ', 'शनिवार', 'sabado', 'শনিবার', 'shonibar', '周六', '星期六'],
  thisweek: ['هذا الاسبوع', 'هالاسبوع', 'الاسبوع هذا', 'this week', 'is hafte', 'اس ہفتے', 'इस हफ्ते', 'इस हफ़्ते', 'ngayong linggo', 'এই সপ্তাহে', '这周', '本周'],
  nextweek: ['الاسبوع الجاي', 'الاسبوع القادم', 'الاسبوع الياي', 'الاسبوع اللي جاي', 'next week', 'agle hafte', 'اگلے ہفتے', 'अगले हफ्ते', 'अगले हफ़्ते', 'sa susunod na linggo', 'susunod na linggo', 'আগামী সপ্তাহে', '下周', '下个星期'],
  nextmonth: ['الشهر الجاي', 'الشهر القادم', 'الشهر الياي', 'next month', 'agle mahine', 'اگلے مہینے', 'अगले महीने', 'sa susunod na buwan', 'আগামী মাসে', '下个月'],
};
const DAY_OUT: Record<DayId, Record<Lang, string>> = {
  today: { ar: 'اليوم', en: 'today', ur: 'آج', hi: 'आज', tl: 'ngayon', bn: 'আজ', zh: '今天' },
  tomorrow: { ar: 'غدًا', en: 'tomorrow', ur: 'کل', hi: 'कल', tl: 'bukas', bn: 'আগামীকাল', zh: '明天' },
  after: { ar: 'بعد غد', en: 'the day after tomorrow', ur: 'پرسوں', hi: 'परसों', tl: 'sa makalawa', bn: 'পরশু', zh: '后天' },
  yesterday: { ar: 'أمس', en: 'yesterday', ur: 'کل', hi: 'कल', tl: 'kahapon', bn: 'গতকাল', zh: '昨天' },
  sun: { ar: 'يوم الأحد', en: 'on Sunday', ur: 'اتوار کو', hi: 'रविवार को', tl: 'sa Linggo', bn: 'রবিবার', zh: '周日' },
  mon: { ar: 'يوم الاثنين', en: 'on Monday', ur: 'پیر کو', hi: 'सोमवार को', tl: 'sa Lunes', bn: 'সোমবার', zh: '周一' },
  tue: { ar: 'يوم الثلاثاء', en: 'on Tuesday', ur: 'منگل کو', hi: 'मंगलवार को', tl: 'sa Martes', bn: 'মঙ্গলবার', zh: '周二' },
  wed: { ar: 'يوم الأربعاء', en: 'on Wednesday', ur: 'بدھ کو', hi: 'बुधवार को', tl: 'sa Miyerkules', bn: 'বুধবার', zh: '周三' },
  thu: { ar: 'يوم الخميس', en: 'on Thursday', ur: 'جمعرات کو', hi: 'गुरुवार को', tl: 'sa Huwebes', bn: 'বৃহস্পতিবার', zh: '周四' },
  fri: { ar: 'يوم الجمعة', en: 'on Friday', ur: 'جمعہ کو', hi: 'शुक्रवार को', tl: 'sa Biyernes', bn: 'শুক্রবার', zh: '周五' },
  sat: { ar: 'يوم السبت', en: 'on Saturday', ur: 'ہفتے کو', hi: 'शनिवार को', tl: 'sa Sabado', bn: 'শনিবার', zh: '周六' },
  thisweek: { ar: 'هذا الأسبوع', en: 'this week', ur: 'اس ہفتے', hi: 'इस हफ़्ते', tl: 'ngayong linggo', bn: 'এই সপ্তাহে', zh: '本周' },
  nextweek: { ar: 'الأسبوع القادم', en: 'next week', ur: 'اگلے ہفتے', hi: 'अगले हफ़्ते', tl: 'sa susunod na linggo', bn: 'আগামী সপ্তাহে', zh: '下周' },
  nextmonth: { ar: 'الشهر القادم', en: 'next month', ur: 'اگلے مہینے', hi: 'अगले महीने', tl: 'sa susunod na buwan', bn: 'আগামী মাসে', zh: '下个月' },
};
const DAY_MAP = new Map<string, DayId>();
for (const id of Object.keys(DAY_IN) as DayId[]) for (const w of DAY_IN[id]) { const k = n0(w); if (!DAY_MAP.has(k)) DAY_MAP.set(k, id); }
const DAY_PRE = /^(?:يوم|في يوم|في|on|sa|el|ال)\s+/u, DAY_POST = /\s+(?:کو|को|ko|তারিখে|tarikh|ta)$/u;

export type DayVal = { k: 'd'; id?: DayId; dd?: number; mm?: number };
export function parseDay(s: string): DayVal | null {
  let t = n0(s); if (!t) return null;
  for (let i = 0; i < 2; i++) t = t.replace(DAY_PRE, '').replace(DAY_POST, '');
  const id = DAY_MAP.get(t); if (id) return { k: 'd', id };
  const m = t.match(/^(\d{1,2})\/(\d{1,2})(?:\/(\d{2}|\d{4}))?$/);
  if (m) { const dd = +m[1], mm = +m[2]; if (dd >= 1 && dd <= 31 && mm >= 1 && mm <= 12) return { k: 'd', dd, mm }; }
  return null;
}
const BARE_DAY: Partial<Record<Lang, (s: string) => string>> = {
  ar: s => s.replace(/^يوم /, ''), en: s => s.replace(/^on /, ''), ur: s => s.replace(/ کو$/, ''), hi: s => s.replace(/ को$/, ''),
  tl: s => s.replace(/^sa /, ''), bn: s => s.replace(/ তারিখে$/, ''),
};
export function renderDay(v: DayVal, l: Lang, bare = false): string {
  const full = renderDay0(v, l);
  return bare && BARE_DAY[l] ? BARE_DAY[l]!(full) : full;
}
function renderDay0(v: DayVal, l: Lang): string {
  if (v.id) return DAY_OUT[v.id][l];
  const dm = `${v.dd}/${v.mm}`;
  return { ar: `يوم ${dm}`, en: `on ${dm}`, ur: `${dm} کو`, hi: `${dm} को`, tl: `sa ${dm}`, bn: `${dm} তারিখে`, zh: `${v.mm}月${v.dd}日` }[l];
}

// ---------- {t} a time of day ----------
const AM = set(['صباحا', 'صباحاً', 'الصبح', 'صباح', 'الصباح', 'الفجر', 'ص', 'am', 'a m', 'morning', 'in the morning', 'subah', 'subha', 'صبح', 'सुबह', 'umaga', 'ng umaga', 'সকাল', 'সকালে', 'shokal', '上午', '早上']);
const PM = set(['مساء', 'مساءا', 'مساءً', 'المسا', 'العصر', 'عصر', 'الظهر', 'ظهر', 'المغرب', 'الليل', 'بالليل', 'م', 'pm', 'p m', 'afternoon', 'evening', 'in the afternoon', 'in the evening', 'at night', 'night', 'shaam', 'sham', 'raat', 'شام', 'رات', 'دوپہر', 'سہ پہر', 'दोपहर', 'शाम', 'रात', 'hapon', 'ng hapon', 'gabi', 'ng gabi', 'বিকাল', 'বিকেল', 'বিকালে', 'বিকেলে', 'সন্ধ্যা', 'সন্ধ্যায়', 'রাত', 'রাতে', '下午', '晚上', '中午']);
const T_PRE = /^(?:الساعه|ساعه|في تمام الساعه|at|around|nang|ng|alas|by)\s*/u;
const T_POST = /\s*(?:بجے|baje|बजे|টায়|টার দিকে|টা|o clock|oclock|点钟|点|o'clock)$/u;

export type TimeVal = { k: 't'; h: number; mi: number; p?: 'am' | 'pm' };
export function parseTime(s: string): TimeVal | null {
  let t = n0(s).replace(/(\d)\s*(?:点|點)\s*(半)?/u, (_, d, half) => d + (half ? ':30' : ''));
  let p: 'am' | 'pm' | undefined;
  // a period word before or after the number («العصر 4», «4 العصر», «下午3点», «शाम 5 बजे»)
  for (let i = 0; i < 2; i++) {
    t = t.replace(T_PRE, '').replace(T_POST, '').trim();
    const w = t.split(' ');
    for (let n = Math.min(3, w.length - 1); n >= 1; n--) {
      const head = w.slice(0, n).join(' '), tail = w.slice(-n).join(' ');
      if (AM.has(head) || PM.has(head)) { p = AM.has(head) ? 'am' : 'pm'; t = w.slice(n).join(' '); break; }
      if (AM.has(tail) || PM.has(tail)) { p = AM.has(tail) ? 'am' : 'pm'; t = w.slice(0, -n).join(' '); break; }
    }
    t = t.replace(/^(上午|早上)(?=\d)/u, () => { p = 'am'; return ''; }).replace(/^(下午|晚上|中午)(?=\d)/u, () => { p = 'pm'; return ''; });
  }
  t = t.replace(T_PRE, '').replace(T_POST, '').trim();
  let mi = 0;
  t = t.replace(/\s*(?:و نص|ونص|ونصف|و نصف|and a half|half|সাড়ে)$/u, () => { mi = 30; return ''; })
       .replace(/\s*(?:وربع|و ربع|and a quarter|quarter past)$/u, () => { mi = 15; return ''; }).trim();
  const m = t.match(/^(\d{1,2})(?::(\d{2}))?$/) || null;
  let h: number | null = null;
  if (m) { h = +m[1]; if (m[2] !== undefined) mi = +m[2]; } else { h = num(t); }
  if (h === null || !Number.isInteger(h) || h < 0 || h > 23 || mi < 0 || mi > 59) return null;
  if (h > 12) p = 'pm';
  return { k: 't', h, mi, ...(p ? { p } : {}) };
}
export function renderTime(v: TimeVal, l: Lang, bare = false): string {
  const full = renderTime0(v, l);
  return !bare ? full : l === 'en' ? full.replace(/^at /, '') : l === 'tl' ? full.replace(/^nang /, '') : l === 'ar' ? full.replace(/^الساعة /, 'الساعة ') : full;
}
function renderTime0(v: TimeVal, l: Lang): string {
  const h12 = v.h > 12 ? v.h - 12 : v.h === 0 ? 12 : v.h, hm = `${h12}:${String(v.mi).padStart(2, '0')}`, p = v.p;
  switch (l) {
    case 'ar': return `الساعة ${hm}${p ? (p === 'am' ? ' صباحًا' : ' مساءً') : ''}`;
    case 'en': return `at ${hm}${p ? (p === 'am' ? ' a.m.' : ' p.m.') : ''}`;
    case 'ur': return `${p ? (p === 'am' ? 'صبح ' : 'شام ') : ''}${hm} بجے`;
    case 'hi': return `${p ? (p === 'am' ? 'सुबह ' : 'शाम ') : ''}${hm} बजे`;
    case 'tl': return `nang ${hm}${p ? (p === 'am' ? ' ng umaga' : ' ng hapon') : ''}`;
    case 'bn': return `${p ? (p === 'am' ? 'সকাল ' : 'বিকাল ') : ''}${hm}টায়`;
    case 'zh': return `${p ? (p === 'am' ? '上午' : '下午') : ''}${hm}`;
  }
}

// ---------- {q} a duration ----------
type Unit = 'min' | 'hour' | 'day' | 'week' | 'month';
const UNIT_IN: [Unit, string[]][] = [
  ['min', ['دقيقه', 'دقايق', 'دقائق', 'دقيقة', 'minute', 'minutes', 'min', 'mins', 'mint', 'minat', 'منٹ', 'मिनट', 'minuto', 'মিনিট', 'minit', '分钟', '分']],
  ['hour', ['ساعه', 'ساعات', 'hour', 'hours', 'hr', 'hrs', 'ghanta', 'ghante', 'گھنٹہ', 'گھنٹے', 'घंटा', 'घंटे', 'oras', 'ঘণ্টা', 'ghonta', '小时', '个小时', '钟头', '个钟头']],
  ['day', ['يوم', 'ايام', 'day', 'days', 'din', 'دن', 'روز', 'दिन', 'araw', 'দিন', '天']],
  ['week', ['اسبوع', 'اسابيع', 'week', 'weeks', 'hafta', 'hafte', 'ہفتہ', 'ہفتے', 'हफ्ता', 'हफ्ते', 'हफ़्ता', 'हफ़्ते', 'सप्ताह', 'linggo', 'সপ্তাহ', '周', '个星期', '星期']],
  ['month', ['شهر', 'شهور', 'اشهر', 'month', 'months', 'mahina', 'mahine', 'مہینہ', 'مہینے', 'महीना', 'महीने', 'buwan', 'মাস', '个月', '月']],
];
const UNIT = new Map<string, Unit>(); for (const [u, ws] of UNIT_IN) for (const w of ws) UNIT.set(n0(w), u);
// Arabic singular / dual words that carry their own number («يومين» = 2 days)
const AR_DUAL: Record<string, [number, Unit]> = { [n0('دقيقتين')]: [2, 'min'], [n0('ساعتين')]: [2, 'hour'], [n0('يومين')]: [2, 'day'], [n0('اسبوعين')]: [2, 'week'], [n0('شهرين')]: [2, 'month'],
  [n0('نص ساعه')]: [30, 'min'], [n0('نصف ساعه')]: [30, 'min'], [n0('ربع ساعه')]: [15, 'min'], [n0('half an hour')]: [30, 'min'], [n0('half hour')]: [30, 'min'],
  [n0('آدھا گھنٹہ')]: [30, 'min'], [n0('आधा घंटा')]: [30, 'min'], [n0('kalahating oras')]: [30, 'min'], [n0('আধা ঘণ্টা')]: [30, 'min'], [n0('半小时')]: [30, 'min'], [n0('半个小时')]: [30, 'min'] };
const Q_PRE = /^(?:لمده|لمدة|مده|مدة|خلال|for|in|within|ng|ka|sa loob ng|في)\s+/u;

export type DurVal = { k: 'q'; n: number; u: Unit };
export function parseDur(s: string): DurVal | null {
  let t = n0(s); for (let i = 0; i < 2; i++) t = t.replace(Q_PRE, '');
  if (AR_DUAL[t]) return { k: 'q', n: AR_DUAL[t][0], u: AR_DUAL[t][1] };
  if (UNIT.has(t)) return { k: 'q', n: 1, u: UNIT.get(t)! };                    // «يوم» / "a day" written as the unit alone
  const glued = t.match(/^(\d+(?:\.\d+)?)(\D.*)$/u);   // «3天», «2days»
  const tries: [string, string][] = glued ? [[glued[1], glued[2].trim()]] : [];
  const w = t.split(' ');
  for (let k = 1; k <= 2 && k < w.length; k++) tries.push([w.slice(0, -k).join(' '), w.slice(-k).join(' ')]);
  for (const [a, b] of tries) {
    const n = num(a), u = UNIT.get(b) || UNIT.get(b.replace(/^ka /, ''));
    if (n !== null && u && n > 0 && n <= 999) return { k: 'q', n, u };
  }
  return null;
}
const AR_U: Record<Unit, [string, string, string, string]> = {
  min: ['دقيقة', 'دقيقتين', 'دقائق', 'دقيقة'], hour: ['ساعة', 'ساعتين', 'ساعات', 'ساعة'], day: ['يوم', 'يومين', 'أيام', 'يومًا'],
  week: ['أسبوع', 'أسبوعين', 'أسابيع', 'أسبوعًا'], month: ['شهر', 'شهرين', 'أشهر', 'شهرًا'] };
const OUT_U: Record<Exclude<Lang, 'ar'>, Record<Unit, [string, string]>> = {
  en: { min: ['minute', 'minutes'], hour: ['hour', 'hours'], day: ['day', 'days'], week: ['week', 'weeks'], month: ['month', 'months'] },
  ur: { min: ['منٹ', 'منٹ'], hour: ['گھنٹہ', 'گھنٹے'], day: ['دن', 'دن'], week: ['ہفتہ', 'ہفتے'], month: ['مہینہ', 'مہینے'] },
  hi: { min: ['मिनट', 'मिनट'], hour: ['घंटा', 'घंटे'], day: ['दिन', 'दिन'], week: ['हफ़्ता', 'हफ़्ते'], month: ['महीना', 'महीने'] },
  tl: { min: ['minuto', 'minuto'], hour: ['oras', 'oras'], day: ['araw', 'araw'], week: ['linggo', 'linggo'], month: ['buwan', 'buwan'] },
  bn: { min: ['মিনিট', 'মিনিট'], hour: ['ঘণ্টা', 'ঘণ্টা'], day: ['দিন', 'দিন'], week: ['সপ্তাহ', 'সপ্তাহ'], month: ['মাস', 'মাস'] },
  zh: { min: ['分钟', '分钟'], hour: ['小时', '小时'], day: ['天', '天'], week: ['周', '周'], month: ['个月', '个月'] },
};
export function renderDur(v: DurVal, l: Lang): string {
  const n = v.n;
  if (l === 'ar') { const f = AR_U[v.u]; return n === 1 ? f[0] : n === 2 ? f[1] : n >= 3 && n <= 10 && Number.isInteger(n) ? `${n} ${f[2]}` : `${n} ${f[3]}`; }
  const f = OUT_U[l][v.u];
  return l === 'zh' ? `${n}${f[0]}` : `${n} ${n === 1 ? f[0] : f[1]}`;
}

// ---------- {m} an amount in riyals ----------
const CUR = /(?:ريال سعودي|ريالات|ريال|ر س|رس|sar|sr|riyals|riyal|rial|riyal saudi|saudi riyal|ریال|रियाल|রিয়াল|沙特里亚尔|里亚尔|元)/u;
export type MoneyVal = { k: 'm'; n: string };
export function parseMoney(s: string): MoneyVal | null {
  const t = n0(s).replace(new RegExp('^' + CUR.source + '\\s*', 'u'), '').replace(new RegExp('\\s*' + CUR.source + '$', 'u'), '').trim();
  const m = t.match(/^(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d{1,2}))?$/);
  if (!m) return null;
  const n = m[1].replace(/,/g, '') + (m[2] ? '.' + m[2] : '');
  return Number(n) > 0 && Number(n) < 1e9 ? { k: 'm', n } : null;
}
export function renderMoney(v: MoneyVal, l: Lang): string {
  const n = Number(v.n).toLocaleString('en-US', { maximumFractionDigits: 2 });
  return { ar: `${n} ريال`, en: `SAR ${n}`, ur: `${n} ریال`, hi: `${n} रियाल`, tl: `${n} riyal`, bn: `${n} রিয়াল`, zh: `${n}里亚尔` }[l];
}

export type Val = DayVal | TimeVal | DurVal | MoneyVal;
export function parseSlot(k: Exclude<Kind, 'n'>, s: string): Val | null {
  return k === 'd' ? parseDay(s) : k === 't' ? parseTime(s) : k === 'q' ? parseDur(s) : parseMoney(s);
}
export function renderSlot(v: Val, l: Lang, bare = false): string {
  return v.k === 'd' ? renderDay(v, l, bare) : v.k === 't' ? renderTime(v, l, bare) : v.k === 'q' ? renderDur(v, l) : renderMoney(v, l);
}
// the sentence already has a word that does the preposition's job right before or after the slot
const BEFORE: Partial<Record<Lang, RegExp>> = {
  ar: /(?:^|\s)(?:من|منذ|حتى|إلى|الى|قبل|بعد|لين|يوم)\s*$/u, en: /(?:^|\s)(?:from|until|till|by|before|after|since|to|at|on|between|and)\s*$/iu,
  tl: /(?:^|\s)(?:mula|hanggang|bago|pagkatapos|sa|nang|ng|simula)\s*$/iu,
};
const AFTER: Partial<Record<Lang, RegExp>> = {
  ur: /^\s*(?:سے|تک|کے|کو|پر)(?:\s|$|[۔،])/u, hi: /^\s*(?:से|तक|के|को|पर)(?:\s|$|[।,])/u, bn: /^\s*(?:থেকে|পর্যন্ত|এর|এ)(?:\s|$|[।,])/u,
};
export const needsBare = (before: string, after: string, l: Lang) => !!(BEFORE[l]?.test(before) || AFTER[l]?.test(after));

// how many different typed values a slot reads (for the owner's count of what the phrasebook understands)
export const SLOT_SIZE: Record<Kind, number> = {
  n: 1, d: DAY_MAP.size + 366, t: 24 * 60 * 3, q: UNIT.size * 99 + Object.keys(AR_DUAL).length, m: 100000,
};
