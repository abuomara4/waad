import { assertEquals, assertThrows } from 'jsr:@std/assert@1';
import { batch, charsByCompany, cleanIds, fromMs, minus, msLang, okLang, okSrc, rowsFrom, MAX_IDS } from './translate.ts';

Deno.test('languages: the seven of the app; Filipino is «fil» and Chinese «zh-Hans» at the service', () => {
  assertEquals(okLang('ur'), true); assertEquals(okLang('zh'), true); assertEquals(okLang('fr'), false); assertEquals(okLang(null), false);
  assertEquals(msLang('tl'), 'fil'); assertEquals(msLang('ar'), 'ar'); assertEquals(fromMs('fil'), 'tl');
  assertEquals(msLang('zh'), 'zh-Hans'); assertEquals(fromMs('zh-Hans'), 'zh'); assertEquals(fromMs('zh-Hant'), 'zh');
});
Deno.test('sources: only the known conversations', () => {
  assertEquals(okSrc('chat'), true); assertEquals(okSrc('grievance'), true); assertEquals(okSrc('employees'), false); assertEquals(okSrc('constructor'), false);
});
Deno.test('ids: numbers or uuids by source, no repeats, at most 50', () => {
  assertEquals(cleanIds([3, '4', 3, -1, 1.5, 'x', 0]), ['3', '4']);
  assertEquals(cleanIds('1,2'), []);
  assertEquals(cleanIds(Array.from({ length: 80 }, (_, i) => i + 1)).length, MAX_IDS);
  const u = '0b9e3c1a-4d2f-4a6b-9c8d-1e2f3a4b5c6d';
  assertEquals(cleanIds([u, u.toUpperCase(), '1;drop', 5], false), [u]);
});
Deno.test('batch: stops before 20,000 characters and skips empty messages', () => {
  const big = 'a'.repeat(15000);
  assertEquals(batch([{ id: '1', body: big }, { id: '2', body: '' }, { id: '3', body: big }, { id: '4', body: 'b' }]).map(p => p.id), ['1']);
});
Deno.test('answer: translation, or the message as written when already in the reader language', () => {
  const sent = [{ id: '7', body: 'مرحبا' }, { id: '8', body: 'سلام' }];
  const rows = rowsFrom('chat', sent, [{ detectedLanguage: { language: 'ar' }, translations: [{ text: 'ہیلو' }] }, { detectedLanguage: { language: 'ur' }, translations: [{ text: 'سلام' }] }], 'ur');
  assertEquals(rows, [{ src: 'chat', ref: '7', lang: 'ur', body: 'ہیلو', same: false }, { src: 'chat', ref: '8', lang: 'ur', body: 'سلام', same: true }]);
  assertEquals(rowsFrom('note', [{ id: '9', body: 'Kumusta' }], [{ detectedLanguage: { language: 'fil' }, translations: [{ text: 'Kumusta' }] }], 'tl')[0].same, true);
  assertThrows(() => rowsFrom('chat', sent, [{}], 'ur'));
});
Deno.test('answer: a guess outside the seven languages is not trusted; a source Waad told the service is', () => {
  const sent = [{ id: '1', body: 'Kumusta ka' }];
  assertEquals(rowsFrom('chat', sent, [{ detectedLanguage: { language: 'et' }, translations: [{ text: 'كوموستا أيضا' }] }], 'ar')[0], { src: 'chat', ref: '1', lang: 'ar', body: 'Kumusta ka', same: true });
  assertEquals(rowsFrom('chat', sent, [{ translations: [{ text: 'كيف حالك' }] }], 'ar', 'tl')[0].body, 'كيف حالك');
  assertEquals(rowsFrom('chat', [{ id: '2', body: 'meri salary nahi aayi' }], [{ detectedLanguage: { language: 'hi-Latn' }, translations: [{ text: 'راتبي لم يصل' }] }], 'ar')[0].same, false);
});

Deno.test('budget (WAD-37): characters are counted per company, split parts by their message', () => {
  const co = new Map([['1', 'A'], ['2', 'B'], ['3~0', 'A'], ['3~1', 'A']]);
  const need = charsByCompany([{ id: '1', body: 'hello' }, { id: '2', body: 'abc' }, { id: '3~0', body: 'xy' }, { id: '3~1', body: '' }, { id: '9', body: 'nobody' }], id => co.get(id));
  assertEquals(need, { A: 7, B: 3 });
});
Deno.test('budget (WAD-37): what was sent is taken off the reservation, nothing below zero', () => {
  assertEquals(minus({ A: 7, B: 3 }, { A: 5 }), { A: 2, B: 3 });
  assertEquals(minus({ A: 7, B: 3 }, { A: 7, B: 9 }), {});
});
