import { assertEquals } from 'jsr:@std/assert@1';
import { buildIndex, lookup, nameBook, norm, type Entry } from './phrases.ts';

const PB: Entry[] = [
  { t: { ar: 'متى ينزل الراتب؟', en: 'When will the salary be paid?', ur: 'تنخواہ کب آئے گی؟', hi: 'सैलरी कब आएगी?', tl: 'Kailan papasok ang sahod?', bn: 'বেতন কবে আসবে?', zh: '工资什么时候发？' },
    v: { ar: ['متى الراتب'], ur: ['salary kab aayegi'] } },
  { t: { ar: 'السلام عليكم', en: 'Peace be upon you', ur: 'السلام علیکم', hi: 'अस्सलाम अलैकुम', tl: 'Assalamu alaikum', bn: 'আসসালামু আলাইকুম', zh: '你好' } },
  { t: { ar: 'مرحبا {n}', en: 'Hello {n}', ur: 'ہیلو {n}', hi: 'नमस्ते {n}', tl: 'Hello {n}', bn: 'হ্যালো {n}', zh: '{n}，你好' },
    v: { ar: ['هلا {n}', 'مرحبا يا {n}'] } },
  { t: { ar: 'تعال المكتب يا {n}', en: '{n}, come to the office', ur: '{n}، دفتر آئیں', hi: '{n}, ऑफ़िस आइए', tl: '{n}, pumunta ka sa opisina', bn: '{n}, অফিসে আসুন', zh: '{n}，请来办公室' } },
];
const IDX = buildIndex(PB);
const NAMES = nameBook([{ ar: 'أحمد علي القحطاني', en: 'Ahmed Ali Al-Qahtani' }, { ar: 'راجو كومار', en: 'Raju Kumar' }]);

Deno.test('normalising: diacritics, hamza, ta marbuta, punctuation, emoji, held letters and spaces do not matter', () => {
  assertEquals(norm('مَتَى الرّاتِب؟؟ 🙏'), norm('متى الراتب'));
  assertEquals(norm('أحمد'), norm('احمد'));
  assertEquals(norm('شكراااااا'), 'شكرا');
  assertEquals(norm('  Salary   KAB aayegi!! '), 'salary kab aayegi');
  assertEquals(norm('السلام علیکم'), norm('السلام عليكم'));   // Urdu ی and ک are the Arabic letters
});
Deno.test('a phrase in any of its wordings shows in the reader language, without the outside service', () => {
  assertEquals(lookup(IDX, 'متى الراتب؟', 'ur'), { t: 'تنخواہ کب آئے گی؟', same: false });
  assertEquals(lookup(IDX, 'salary kab aayegi', 'ar'), { t: 'متى ينزل الراتب؟', same: false });
  assertEquals(lookup(IDX, 'مَتى ينزل الراتب', 'zh'), { t: '工资什么时候发？', same: false });
});
Deno.test('a message already in the reader language is shown as written', () => {
  assertEquals(lookup(IDX, 'متى الراتب', 'ar'), { t: 'متى الراتب', same: true });
});
Deno.test('several known sentences in one message are each answered; one unknown sentence sends the whole message out', () => {
  assertEquals(lookup(IDX, 'السلام عليكم، متى الراتب؟', 'en'), { t: 'Peace be upon you When will the salary be paid?', same: false });
  assertEquals(lookup(IDX, 'السلام عليكم، عندي سؤال عن العقد الجديد', 'en'), null);
  assertEquals(lookup(IDX, 'كيف حالك اليوم يا صديقي', 'en'), null);
});
Deno.test('a phrase with a name: only an employee name of the company, written for the reader', () => {
  assertEquals(lookup(IDX, 'مرحبا أحمد', 'en', NAMES), { t: 'Hello Ahmed', same: false });
  assertEquals(lookup(IDX, 'هلا يا راجو', 'hi', NAMES), { t: 'नमस्ते Raju', same: false });
  assertEquals(lookup(IDX, 'تعال المكتب يا أحمد', 'ur', NAMES), { t: 'أحمد، دفتر آئیں', same: false });
  assertEquals(lookup(IDX, 'مرحبا أحمد علي القحطاني', 'zh', NAMES), { t: 'Ahmed Ali Al-Qahtani，你好', same: false });
  assertEquals(lookup(IDX, 'مرحبا بالجميع', 'en', NAMES), null);    // not a name: the outside service decides
  assertEquals(lookup(IDX, 'مرحبا أحمد', 'en'), null);              // no names given: never guessed
});
Deno.test('numbers, emoji and links alone are not translated', () => {
  assertEquals(lookup(IDX, '👍', 'en'), { t: '👍', same: true });
  assertEquals(lookup(IDX, '1500', 'ur'), { t: '1500', same: true });
  assertEquals(lookup(IDX, 'https://example.com/a', 'zh'), { t: 'https://example.com/a', same: true });
});
Deno.test('a question and a statement typed alike are told apart by the question mark', () => {
  const pb: Entry[] = [
    { t: { ar: 'جاهز؟', en: 'Is it ready?', ur: 'تیار ہے؟', hi: 'तैयार है?', tl: 'Handa na ba?', bn: 'তৈরি?', zh: '准备好了吗？' } },
    { t: { ar: 'جاهز.', en: 'It is ready.', ur: 'تیار ہے۔', hi: 'तैयार है।', tl: 'Handa na.', bn: 'তৈরি।', zh: '准备好了。' } },
  ];
  const ix = buildIndex(pb);
  assertEquals(lookup(ix, 'جاهز؟', 'en')?.t, 'Is it ready?');
  assertEquals(lookup(ix, 'جاهز', 'en')?.t, 'It is ready.');
  assertEquals(lookup(IDX, 'متى الراتب', 'en')?.t, 'When will the salary be paid?');   // one meaning: the mark may be left out
});
import { guessLang } from './phrases.ts';
Deno.test('the language of a message: by its script, and Filipino or English by their words; unsure → left to the service', () => {
  const ix = buildIndex([...PB, { t: { ar: 'سأتأخر اليوم.', en: 'I will be late today.', ur: 'میں آج دیر سے آؤں گا۔', hi: 'मैं आज देर से आऊँगा।', tl: 'Male-late ako ngayon.', bn: 'আমি আজ দেরি করব।', zh: '我今天会迟到。' } }]);
  assertEquals(guessLang(ix, 'Kumusta ka'), 'tl'); assertEquals(guessLang(ix, 'Salamat po'), 'tl'); assertEquals(guessLang(ix, 'Sige po'), 'tl');
  assertEquals(guessLang(ix, 'I will be late today'), 'en');
  assertEquals(guessLang(ix, 'meri tankhwah abhi tak nahi aayi'), null);   // Urdu/Hindi in English letters: the service reads them well
  assertEquals(guessLang(ix, 'کیا حال ہے'), 'ur'); assertEquals(guessLang(ix, 'كيف حالك'), 'ar');
  assertEquals(guessLang(ix, 'मेरी तनख्वाह'), 'hi'); assertEquals(guessLang(ix, 'বেতন কবে'), 'bn'); assertEquals(guessLang(ix, '工资什么时候发'), 'zh');
  assertEquals(guessLang(ix, '👍 123'), null);
});
import { shareable } from './phrases.ts';
Deno.test('shared memory: short impersonal messages only (no employee name, long number, e-mail or link)', () => {
  const nb = nameBook([{ ar: 'أحمد علي', en: 'Ahmed Ali' }]);
  assertEquals(shareable('Pupunta na ako sa site ngayon', nb), true);
  assertEquals(shareable('أحمد تعال المكتب', nb), false);
  assertEquals(shareable('call ahmed ali now', nb), false);
  assertEquals(shareable('رقمي 0551234567', nb), false);
  assertEquals(shareable('send it to a@b.com', nb), false);
  assertEquals(shareable('x'.repeat(201), nb), false);
});
import { splitKnown } from './phrases.ts';
Deno.test('a woman\'s own words in her form; a woman typing her form is understood', () => {
  const ix = buildIndex([{ t: { ar: 'أنا قادم.', en: 'I am coming.', ur: 'میں آ رہا ہوں۔', hi: 'मैं आ रहा हूँ।', tl: 'Papunta na ako.', bn: 'আমি আসছি।', zh: '我来了。' },
    f: { ar: 'أنا قادمة.', ur: 'میں آ رہی ہوں۔', hi: 'मैं आ रही हूँ।' } }]);
  assertEquals(lookup(ix, 'Papunta na ako', 'ur', new Map(), 'f')?.t, 'میں آ رہی ہوں۔');
  assertEquals(lookup(ix, 'Papunta na ako', 'ur', new Map(), 'm')?.t, 'میں آ رہا ہوں۔');
  assertEquals(lookup(ix, 'أنا قادمة', 'en')?.t, 'I am coming.');
});
Deno.test('a long message: the known sentences are answered here, only the others are marked to go out', () => {
  const sk = splitKnown(IDX, 'السلام عليكم، عندي سؤال عن العقد الجديد. متى الراتب؟', 'en');
  assertEquals(sk?.map(x => x.t ?? null), ['Peace be upon you', null, 'When will the salary be paid?']);
  assertEquals(splitKnown(IDX, 'السلام عليكم، متى الراتب؟', 'en'), null);         // all known: lookup answers it whole
  assertEquals(splitKnown(IDX, 'عندي سؤال عن العقد الجديد', 'en'), null);        // one sentence: the service as a whole
});
