import { assertEquals } from 'jsr:@std/assert@1';
import { buildIndex, lookup, nameBook, packIndex, unpackIndex } from './phrases.ts';
import { PHRASEBOOK } from './phrasebook.ts';
import { PHRASE_INDEX } from './phrase_index.ts';

Deno.test('phrase_index.ts is up to date with phrasebook.ts (rerun make_phrase_index.ts after editing the phrasebook)', () => {
  assertEquals(JSON.stringify(packIndex(buildIndex(PHRASEBOOK))) === JSON.stringify(PHRASE_INDEX), true);
});
Deno.test('the packed index answers like the full one', () => {
  const full = buildIndex(PHRASEBOOK), packed = unpackIndex(PHRASE_INDEX), nb = nameBook([{ ar: 'راجو', en: 'Raju' }]);
  for (const m of ['شلونك', 'متى الراتب؟', 'salary kab milegi', 'Kumusta ka', '我想请假', 'الاجتماع بكرة الساعة 10 الصبح', 'راجو تعال المكتب', 'ابي سلفة 1500 ريال', 'رسالة لا تشبه أي عبارة محفوظة أبدا'])
    for (const l of ['ar', 'en', 'ur', 'zh'] as const) assertEquals(lookup(packed, m, l, nb), lookup(full, m, l, nb));
});
