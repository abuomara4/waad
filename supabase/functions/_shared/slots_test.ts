import { assertEquals } from 'jsr:@std/assert@1';
import { parseDay, parseDur, parseMoney, parseTime, renderDay, renderDur, renderMoney, renderTime } from './slots.ts';
import { buildIndex, lookup, nameBook, type Entry } from './phrases.ts';

Deno.test('time: digits of any script, a period word before or after, half past, Chinese and Hindi forms', () => {
  assertEquals(parseTime('3'), { k: 't', h: 3, mi: 0 });
  assertEquals(parseTime('الساعة ٤:٣٠ العصر'), { k: 't', h: 4, mi: 30, p: 'pm' });
  assertEquals(parseTime('10 الصبح'), { k: 't', h: 10, mi: 0, p: 'am' });
  assertEquals(parseTime('3 ونص'), { k: 't', h: 3, mi: 30 });
  assertEquals(parseTime('下午3点半'), { k: 't', h: 3, mi: 30, p: 'pm' });
  assertEquals(parseTime('शाम 5 बजे'), { k: 't', h: 5, mi: 0, p: 'pm' });
  assertEquals(parseTime('16:00'), { k: 't', h: 16, mi: 0, p: 'pm' });
  assertEquals(parseTime('5 pm'), { k: 't', h: 5, mi: 0, p: 'pm' });
  assertEquals(parseTime('25'), null); assertEquals(parseTime('بكرة'), null);
  const v = parseTime('16:00')!;
  assertEquals([renderTime(v, 'ar'), renderTime(v, 'en'), renderTime(v, 'ur'), renderTime(v, 'zh')], ['الساعة 4:00 مساءً', 'at 4:00 p.m.', 'شام 4:00 بجے', '下午4:00']);
});
Deno.test('day: words in seven languages and dialects, weekdays, dates day/month, with the right preposition', () => {
  assertEquals(parseDay('بكرة')?.id, 'tomorrow'); assertEquals(parseDay('bukas')?.id, 'tomorrow'); assertEquals(parseDay('明天')?.id, 'tomorrow');
  assertEquals(parseDay('يوم الأحد')?.id, 'sun'); assertEquals(parseDay('itwar ko')?.id, 'sun'); assertEquals(parseDay('on Friday')?.id, 'fri');
  assertEquals(parseDay('15/12'), { k: 'd', dd: 15, mm: 12 }); assertEquals(parseDay('٢٠/١'), { k: 'd', dd: 20, mm: 1 });
  assertEquals(parseDay('32/1'), null); assertEquals(parseDay('الراتب'), null);
  assertEquals([renderDay(parseDay('الاحد')!, 'en'), renderDay(parseDay('الاحد')!, 'ur'), renderDay(parseDay('بكره')!, 'en')], ['on Sunday', 'اتوار کو', 'tomorrow']);
  assertEquals(renderDay(parseDay('15/12')!, 'zh'), '12月15日');
});
Deno.test('duration: number and unit, Arabic dual words, half an hour, with plurals in each language', () => {
  assertEquals(parseDur('يومين'), { k: 'q', n: 2, u: 'day' }); assertEquals(parseDur('3 أيام'), { k: 'q', n: 3, u: 'day' });
  assertEquals(parseDur('ثلاث ايام'), { k: 'q', n: 3, u: 'day' }); assertEquals(parseDur('نص ساعة'), { k: 'q', n: 30, u: 'min' });
  assertEquals(parseDur('2 hours'), { k: 'q', n: 2, u: 'hour' }); assertEquals(parseDur('do din'), { k: 'q', n: 2, u: 'day' });
  assertEquals(parseDur('3天'), { k: 'q', n: 3, u: 'day' }); assertEquals(parseDur('a week'), { k: 'q', n: 1, u: 'week' });
  assertEquals(parseDur('لمدة اسبوع'), { k: 'q', n: 1, u: 'week' }); assertEquals(parseDur('بكرة'), null);
  assertEquals([renderDur({ k: 'q', n: 2, u: 'day' }, 'ar'), renderDur({ k: 'q', n: 5, u: 'day' }, 'ar'), renderDur({ k: 'q', n: 15, u: 'day' }, 'ar')], ['يومين', '5 أيام', '15 يومًا']);
  assertEquals([renderDur({ k: 'q', n: 1, u: 'hour' }, 'en'), renderDur({ k: 'q', n: 3, u: 'hour' }, 'ur'), renderDur({ k: 'q', n: 3, u: 'day' }, 'zh')], ['1 hour', '3 گھنٹے', '3天']);
});
Deno.test('money: riyals before or after, thousands, decimals', () => {
  assertEquals(parseMoney('500 ريال'), { k: 'm', n: '500' }); assertEquals(parseMoney('SAR 1,500'), { k: 'm', n: '1500' });
  assertEquals(parseMoney('٢٥٠٠'), { k: 'm', n: '2500' }); assertEquals(parseMoney('99.5 sr'), { k: 'm', n: '99.5' }); assertEquals(parseMoney('كثير'), null);
  assertEquals([renderMoney({ k: 'm', n: '1500' }, 'ar'), renderMoney({ k: 'm', n: '1500' }, 'en')], ['1,500 ريال', 'SAR 1,500']);
});
Deno.test('a sentence with slots: read from any language, written for the reader', () => {
  const pb: Entry[] = [
    { t: { ar: 'الاجتماع {t}.', en: 'The meeting is {t}.', ur: 'میٹنگ {t} ہے۔', hi: 'मीटिंग {t} है।', tl: 'Ang meeting ay {t}.', bn: 'মিটিং {t}।', zh: '会议在{t}。' },
      v: { ar: ['الاجتماع بيكون {t}'], ur: ['meeting {t} hai'] } },
    { t: { ar: 'أحتاج إجازة {q} من {d}.', en: 'I need leave for {q} from {d}.', ur: 'مجھے {d} سے {q} کی چھٹی چاہیے۔', hi: 'मुझे {d} से {q} की छुट्टी चाहिए।', tl: 'Kailangan ko ng leave na {q} simula {d}.', bn: 'আমার {d} থেকে {q} ছুটি দরকার।', zh: '我需要从{d}起请假{q}。' },
      v: { ar: ['ابي اجازه {q} من {d}'] } },
    { t: { ar: 'أبي سلفة {m}.', en: 'I would like an advance of {m}.', ur: 'مجھے {m} ایڈوانس چاہیے۔', hi: 'मुझे {m} एडवांस चाहिए।', tl: 'Gusto ko ng advance na {m}.', bn: 'আমার {m} অগ্রিম দরকার।', zh: '我想预支{m}。' } },
    { t: { ar: '{n} اتصل علي {t}.', en: '{n}, call me {t}.', ur: '{n}، مجھے {t} فون کریں۔', hi: '{n}, मुझे {t} फ़ोन करें।', tl: '{n}, tawagan mo ako {t}.', bn: '{n}, আমাকে {t} ফোন করুন।', zh: '{n}，请{t}给我打电话。' } },
  ];
  const ix = buildIndex(pb), nb = nameBook([{ ar: 'راجو', en: 'Raju' }]);
  assertEquals(lookup(ix, 'الاجتماع بيكون الساعة 4 العصر', 'en')?.t, 'The meeting is at 4:00 p.m.');
  assertEquals(lookup(ix, 'meeting 10:30 baje hai', 'ar')?.t, 'الاجتماع الساعة 10:30.');
  assertEquals(lookup(ix, 'ابي اجازه يومين من الاحد', 'ur')?.t, 'مجھے اتوار سے 2 دن کی چھٹی چاہیے۔');
  assertEquals(lookup(ix, 'أبي سلفة 1500 ريال', 'en')?.t, 'I would like an advance of SAR 1,500.');
  assertEquals(lookup(ix, 'راجو اتصل علي 5 المغرب', 'hi', nb)?.t, 'Raju, मुझे शाम 5:00 बजे फ़ोन करें।');
  assertEquals(lookup(ix, 'ابي اجازه 3 ايام من 15/12', 'en')?.t, 'I need leave for 3 days from 15/12.');
  assertEquals(lookup(ix, 'الاجتماع بكرة', 'en'), null);     // a day where a time is expected: not this sentence
  assertEquals(lookup(ix, 'أبي سلفة كبيرة', 'en'), null);
});
