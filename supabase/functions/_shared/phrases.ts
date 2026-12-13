// The workplace phrasebook (0250): everyday work sentences answered inside Waad, so they never reach Microsoft Translator.
// Pure functions, tested in phrases_test.ts. The data (phrasebook.ts) is one entry per meaning: `t` the sentence shown in each of the
// seven languages, `v` other ways people type it (Saudi dialect, Roman Urdu/Hindi/Bengali, Taglish…). `{n}` marks a person's name:
// such an entry matches only when the words in its place are the name of one of the company's employees.
import type { Lang } from './translate.ts';

export type Entry = { t: Record<Lang, string>; v?: Partial<Record<Lang, string[]>> };
export type Person = { ar?: string | null; en?: string | null };
type Hit = { i: number; l: Lang; q: boolean };
type Tpl = { re: RegExp; i: number; l: Lang };
export type Index = { exact: Map<string, Hit>; tpl: Tpl[]; pb: Entry[] };

const SLOT = '';   // stands for {n} while a phrase is normalised (a private-use character: never typed)

// the same sentence however it is typed: no diacritics, one form of each Arabic letter (Urdu's ی ک ہ included), no punctuation or
// emoji, lower case, a letter held down (شكراااا, hiii) counted once, single spaces
export function norm(s: string): string {
  return String(s || '').normalize('NFKC').toLowerCase()
    .replace(/[ً-ٰٟۖ-ۭـ]/g, '')          // Arabic diacritics and the stretching line
    .replace(/[أإآٱ]/g, 'ا').replace(/[ىیۍې]/g, 'ي').replace(/ؤ/g, 'و').replace(/ئ/g, 'ي')
    .replace(/[ةۃ]/g, 'ه').replace(/[ہھ]/g, 'ه').replace(/ک/g, 'ك')
    .replace(new RegExp(`[^\\p{L}\\p{N}\\p{M}${SLOT}\\s]`, 'gu'), ' ')   // punctuation, symbols, emoji
    .replace(/(.)\1{2,}/gu, '$1')                                        // three or more of one letter → one
    .replace(/\s+/g, ' ').trim();
}

const isQ = (s: string) => /[?؟？]\s*$/u.test(String(s).trim());
const esc = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

export function buildIndex(pb: Entry[]): Index {
  const exact = new Map<string, Hit>(), tpl: Tpl[] = [], seen = new Set<string>();
  pb.forEach((e, i) => {
    for (const l of Object.keys(e.t) as Lang[]) {
      for (const raw of [e.t[l], ...(e.v?.[l] || [])]) {
        const k = norm(String(raw).replace(/\{n\}/g, SLOT));
        const sk = k + '|' + l + '|' + isQ(String(raw));
        if (!k || seen.has(sk)) continue;
        seen.add(sk);
        if (k.includes(SLOT)) {
          const [a, b] = k.split(SLOT);
          tpl.push({ re: new RegExp('^' + esc(a) + '(.{1,60}?)' + esc(b || '') + '$', 'u'), i, l });
        } else {
          // a question and a statement typed alike («جاهز؟» / «جاهز.») are told apart by the question mark; a wording with one meaning
          // matches with or without it (people often leave it out)
          const q = isQ(String(raw)), was = exact.get(k);
          if (!was) exact.set(k, { i, l, q });
          else if (was.q !== q && was.i !== i) exact.set(k + (q ? ' ?' : ' .'), { i, l, q });
        }
      }
    }
  });
  return { exact, tpl, pb };
}

// the company's people by every way their name may be written: the full name and the first name, in Arabic and in English
export function nameBook(people: Person[]): Map<string, { ar: string; en: string }> {
  const m = new Map<string, { ar: string; en: string }>();
  for (const p of people) {
    const ar = String(p.ar || '').trim(), en = String(p.en || '').trim();
    if (!ar && !en) continue;
    const full = { ar: ar || en, en: en || ar }, first = { ar: (ar || en).split(/\s+/)[0], en: (en || ar).split(/\s+/)[0] };
    for (const [k, v] of [[ar, full], [en, full], [ar.split(/\s+/)[0], first], [en.split(/\s+/)[0], first]] as [string, { ar: string; en: string }][]) {
      const n = norm(k); if (n.length >= 2 && !m.has(n)) m.set(n, v);
    }
  }
  return m;
}

// Arabic-script readers see the Arabic form of a name; the others the English (Latin) one
const nameFor = (v: { ar: string; en: string }, lang: Lang) => (lang === 'ar' || lang === 'ur' ? v.ar : v.en);

function one(idx: Index, part: string, lang: Lang, names: Map<string, { ar: string; en: string }>): { t: string; same: boolean } | null {
  const k = norm(part);
  if (!k) return { t: part, same: true };
  const q = isQ(part), h0 = idx.exact.get(k), h = (h0 && h0.q !== q && idx.exact.get(k + (q ? ' ?' : ' .'))) || h0;
  if (h) return h.l === lang ? { t: part, same: true } : { t: idx.pb[h.i].t[lang], same: false };
  if (!names.size) return null;
  for (const tp of idx.tpl) {
    const m = tp.re.exec(k); if (!m) continue;
    let who = names.get(m[1].trim());
    if (!who) { const s = m[1].replace(/^(يا|ya|o) /u, '').trim(); who = names.get(s); }
    if (!who) continue;
    if (tp.l === lang) return { t: part, same: true };
    return { t: idx.pb[tp.i].t[lang].replace('{n}', nameFor(who, lang)), same: false };
  }
  return null;
}

// a whole message: answered here only when every sentence of it is in the phrasebook (or carries no words: numbers, emoji, links);
// otherwise null, and the message goes to the outside service as a whole
export function lookup(idx: Index, text: string, lang: Lang, names: Map<string, { ar: string; en: string }> = new Map()): { t: string; same: boolean } | null {
  const body = String(text || '').trim();
  if (!body) return { t: body, same: true };
  if (!/\p{L}/u.test(body.replace(/https?:\/\/\S+/g, ''))) return { t: body, same: true };   // nothing to translate
  const whole = one(idx, body, lang, names);   // the whole message first (a sentence may hold a comma)
  if (whole) return whole.same ? { t: body, same: true } : whole;
  const parts = body.split(/(?<=[.!?؟،,;؛\n…。！？，])\s*/u).map(s => s.trim()).filter(Boolean);
  if (parts.length > 6) return null;
  const out: { t: string; same: boolean }[] = [];
  for (const p of parts) { const r = one(idx, p, lang, names); if (!r) return null; out.push(r); }
  if (out.every(r => r.same)) return { t: body, same: true };
  return { t: out.map(r => r.t).join(lang === 'zh' ? '' : ' '), same: false };
}
