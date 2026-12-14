import { assertEquals } from 'jsr:@std/assert@1';
import { buildIndex, loadIndex, lookup, nameBook, packIndex } from './phrases.ts';
import { PHRASEBOOK } from './phrasebook.ts';
import { PHRASE_INDEX_GZ } from './phrase_index.ts';

Deno.test('phrase_index.ts is up to date with phrasebook.ts (rerun make_phrase_index.ts after editing the phrasebook)', async () => {
  const bin = Uint8Array.from(atob(PHRASE_INDEX_GZ), c => c.charCodeAt(0));
  const json = await new Response(new Blob([bin]).stream().pipeThrough(new DecompressionStream('gzip'))).text();
  assertEquals(JSON.stringify(packIndex(buildIndex(PHRASEBOOK))) === json, true);
});
Deno.test('the packed index answers like the full one', async () => {
  const full = buildIndex(PHRASEBOOK), packed = await loadIndex(PHRASE_INDEX_GZ), nb = nameBook([{ ar: 'راجو', en: 'Raju' }]);
  for (const m of ['شلونك', 'متى الراتب؟', 'salary kab milegi', 'Kumusta ka', '我想请假', 'الاجتماع بكرة الساعة 10 الصبح', 'راجو تعال المكتب', 'ابي سلفة 1500 ريال', 'رسالة لا تشبه أي عبارة محفوظة أبدا'])
    for (const l of ['ar', 'en', 'ur', 'zh'] as const) assertEquals(lookup(packed, m, l, nb), lookup(full, m, l, nb));
});
