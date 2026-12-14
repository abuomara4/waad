// The workplace phrasebook (0250): everyday work sentences answered inside Waad, so they never reach Microsoft Translator.
// Pure functions, tested in phrases_test.ts. The data (phrasebook.ts) is one entry per meaning: `t` the sentence shown in each of the
// seven languages, `v` other ways people type it (Saudi dialect, Roman Urdu/Hindi/Bengali, Taglish…). Slots mark the changing part:
// {n} a person's name (only an employee of the company), {d} a day, {t} a time, {q} a duration, {m} an amount (slots.ts reads each
// one from the message and writes it in the reader's language).
import type { Lang } from './translate.ts';
import { asciiDigits, KIND_OF, type Kind, needsBare, parseSlot, renderSlot, SLOT, SLOT_SIZE, type Val } from './slots.ts';

// f: the sentence as a woman says it, where the speaker's own words change (Arabic, Urdu, Hindi first person: «أنا قادمة»)
export type Entry = { t: Record<Lang, string>; v?: Partial<Record<Lang, string[]>>; f?: Partial<Record<Lang, string>> };
export type Person = { ar?: string | null; en?: string | null };
type Hit = { i: number; l: Lang; q: boolean };
type Tpl = { rx?: RegExp; kinds: Kind[]; i: number; l: Lang; lit: number; src: string };   // rx: compiled on first use
export type Index = { exact: Map<string, Hit>; tpl: Tpl[]; keys: [string, Tpl[]][]; loose: Tpl[]; words: Map<string, Set<Lang>>; pb: Entry[] };
type Names = Map<string, { ar: string; en: string }>;

const SLOTS = Object.values(SLOT).join('');
const PH = /\{([ndtqm])\}/g;   // a slot as written in the data

// the same sentence however it is typed: no diacritics, one form of each Arabic letter (Urdu's ی ک ہ included), one form of digits,
// no punctuation or emoji (a time 3:30, a date 15/12 and a number 1,500 kept), lower case, a letter held down (شكراااا, hiii) counted
// once, single spaces
export function norm(s: string): string {
  return asciiDigits(String(s || '').normalize('NFKC').toLowerCase())
    .replace(/[\u064B-\u065F\u0670\u06D6-\u06ED\u0640]/g, '')          // Arabic diacritics and the stretching line
    .replace(/[أإآٱ]/g, 'ا').replace(/[ىیۍې]/g, 'ي').replace(/ؤ/g, 'و').replace(/ئ/g, 'ي')
    .replace(/[ةۃ]/g, 'ه').replace(/[ہھ]/g, 'ه').replace(/ک/g, 'ك')
    .replace(/(\d)\s*[:٫.]\s*(?=\d)/g, '$1:').replace(/(\d)\s*[/\-]\s*(?=\d)/g, '$1/').replace(/(\d),(?=\d{3}\b)/g, '$1')
    .replace(new RegExp(`[^\\p{L}\\p{N}\\p{M}${SLOTS}\\s:/]`, 'gu'), ' ')   // punctuation, symbols, emoji
    .replace(/(?<!\d)[:/]|[:/](?!\d)/g, ' ')
    .replace(/(\p{L})\1{2,}/gu, '$1')                                     // three or more of one letter → one
    .replace(/\s+/g, ' ').trim();
}

// a wording's key in the index: a 53-bit fingerprint of its normalised text (two FNV-1a hashes), written in base 36, so the packed
// index carries ~11 characters per wording instead of the text (a false match needs two of 200,000 keys among 9·10^15 values)
export function kh(s: string): string {
  let a = 0x811c9dc5, b = 0x050c5d1f;
  for (let i = 0; i < s.length; i++) { const c = s.charCodeAt(i); a = Math.imul(a ^ c, 0x01000193); b = Math.imul(b ^ c, 0x01000193) ^ (b >>> 15); }
  return ((a >>> 11) * 4294967296 + (b >>> 0)).toString(36);
}
const isQ = (s: string) => /[?؟？]\s*$/u.test(String(s).trim());
const esc = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const withSlots = (s: string) => String(s).replace(PH, (_, k: Kind) => SLOT[k]);

export function buildIndex(pb: Entry[]): Index {
  const exact = new Map<string, Hit>(), tpl: Tpl[] = [], seen = new Set<string>(), words = new Map<string, Set<Lang>>();
  pb.forEach((e, i) => {
    for (const l of Object.keys(e.t) as Lang[]) {
      for (const raw of [e.t[l], ...(e.f?.[l] ? [e.f[l]!] : []), ...(e.v?.[l] || [])]) {
        const k = norm(withSlots(raw));
        for (const w of k.split(' ')) if (/^\p{Script=Latin}{2,}$/u.test(w)) { if (!words.has(w)) words.set(w, new Set()); words.get(w)!.add(l); }
        const sk = k + '|' + l + '|' + isQ(String(raw));
        if (!k || seen.has(sk)) continue;
        seen.add(sk);
        const kinds = [...k].filter(c => KIND_OF[c]).map(c => KIND_OF[c]);
        if (kinds.length) {
          tpl.push({ kinds, i, l, lit: k.length - kinds.length, src: k });
        } else {
          // a question and a statement typed alike («جاهز؟» / «جاهز.») are told apart by the question mark; a wording with one meaning
          // matches with or without it (people often leave it out)
          const q = isQ(String(raw)), was = exact.get(kh(k));
          if (!was) exact.set(kh(k), { i, l, q });
          else if (was.q !== q && was.i !== i) exact.set(kh(k + (q ? ' ?' : ' .')), { i, l, q });
        }
      }
    }
  });
  tpl.sort((a, b) => b.lit - a.lit);   // the most specific wording first
  // speed: each wording with slots is filed under its longest fixed piece; a message is tried only against wordings whose piece it
  // contains (a few dozen instead of thousands); wordings with no piece of 2+ letters are always tried
  const by = new Map<string, Tpl[]>(), loose: Tpl[] = [];
  for (const t of tpl) {
    const piece = t.src.split(new RegExp(`[\\s${SLOTS}]+`, 'u')).filter(w => [...w].length >= 2).sort((a, b) => [...b].length - [...a].length)[0];
    if (!piece) { loose.push(t); continue; }
    if (!by.has(piece)) by.set(piece, []); by.get(piece)!.push(t);
  }
  return { exact, tpl, keys: [...by.entries()], loose, words, pb };
}

const reOf = (t: Tpl) => t.rx || (t.rx = new RegExp('^' + [...t.src].map(c => (KIND_OF[c] ? '(.{1,40}?)' : esc(c))).join('') + '$', 'u'));

// The index, packed at build time (make_phrase_index.ts → phrase_index.ts) so the translate function starts in a fraction of a
// second within its CPU and memory limits: the seven shown sentences per meaning, every wording's key, the wordings with slots and
// the Latin words for guessLang. The other ways of typing (the `v` lists) are needed only to build it, not to answer.
type Packed = { t: string[][]; f?: [number, string, string, string][]; ex: string; tp: [string, string, number, number, number][]; keys: [string, number[]][]; loose: number[]; words: [string, number][] };
const LS: Lang[] = ['ar', 'en', 'ur', 'hi', 'tl', 'bn', 'zh'];
export function packIndex(ix: Index): Packed {
  const tpn = new Map(ix.tpl.map((t, n) => [t, n]));
  return {
    t: ix.pb.map(e => LS.map(l => e.t[l])),
    f: ix.pb.map((e, i) => [i, e.f?.ar || '', e.f?.ur || '', e.f?.hi || ''] as [number, string, string, string]).filter(r => r[1] || r[2] || r[3]),
    // every wording: its 11-character key and a 4-character code (meaning, language, question mark), back to back
    ex: [...ix.exact].map(([k, h]) => k.padStart(11, '0') + (h.i * 16 + LS.indexOf(h.l) * 2 + (h.q ? 1 : 0)).toString(36).padStart(4, '0')).join(''),
    tp: ix.tpl.map(t => [t.src, t.kinds.join(''), t.i, LS.indexOf(t.l), t.lit]),
    keys: ix.keys.map(([p, ts]) => [p, ts.map(t => tpn.get(t)!)]),
    loose: ix.loose.map(t => tpn.get(t)!),
    words: [...ix.words].map(([w, ls]) => [w, [...ls].reduce((m, l) => m | (1 << LS.indexOf(l)), 0)]),
  };
}
// the packed index as stored in phrase_index.ts (gzip + base64) → the index
export async function loadIndex(gzB64: string): Promise<Index> {
  const bin = Uint8Array.from(atob(gzB64), c => c.charCodeAt(0));
  const json = await new Response(new Blob([bin]).stream().pipeThrough(new DecompressionStream('gzip'))).text();
  return unpackIndex(JSON.parse(json));
}
export function unpackIndex(p: Packed): Index {
  const tpl: Tpl[] = p.tp.map(([src, ks, i, li, lit]) => ({ src, kinds: [...ks] as Kind[], i, l: LS[li], lit }));
  return {
    pb: (() => { const pb: Entry[] = p.t.map(r => ({ t: Object.fromEntries(LS.map((l, j) => [l, r[j]])) as Record<Lang, string> }));
      for (const [i, ar, ur, hi] of p.f || []) { const f: Partial<Record<Lang, string>> = {}; if (ar) f.ar = ar; if (ur) f.ur = ur; if (hi) f.hi = hi; pb[i].f = f; }
      return pb; })(),
    exact: (() => {
      const m = new Map<string, Hit>();
      for (let o = 0; o < p.ex.length; o += 15) {
        const k = p.ex.slice(o, o + 11).replace(/^0+(?=.)/, ''), c = parseInt(p.ex.slice(o + 11, o + 15), 36);
        m.set(k, { i: c >> 4, l: LS[(c >> 1) & 7], q: !!(c & 1) });
      }
      return m;
    })(),
    tpl, keys: p.keys.map(([w, ns]) => [w, ns.map(n => tpl[n])]), loose: p.loose.map(n => tpl[n]),
    words: new Map(p.words.map(([w, m]) => [w, new Set(LS.filter((_, j) => m & (1 << j)))])),
  };
}

// the company's people by every way their name may be written: the full name and the first name, in Arabic and in English
export function nameBook(people: Person[]): Names {
  const m: Names = new Map();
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

type Gender = 'm' | 'f' | null | undefined;
const shown = (e: Entry, lang: Lang, g: Gender) => (g === 'f' && e.f?.[lang]) || e.t[lang];   // a woman's own words in her form
function one(idx: Index, part: string, lang: Lang, names: Names, g?: Gender): { t: string; same: boolean } | null {
  const k = norm(part);
  if (!k) return { t: part, same: true };
  const q = isQ(part), h0 = idx.exact.get(kh(k)), h = (h0 && h0.q !== q && idx.exact.get(kh(k + (q ? ' ?' : ' .')))) || h0;
  if (h) return h.l === lang ? { t: part, same: true } : { t: shown(idx.pb[h.i], lang, g), same: false };
  const cand: Tpl[] = [...idx.loose];
  for (const [piece, ts] of idx.keys) if (k.includes(piece)) cand.push(...ts);
  cand.sort((a, b) => b.lit - a.lit);
  for (const tp of cand) {
    if (tp.kinds.includes('n') && !names.size) continue;
    const m = reOf(tp).exec(k); if (!m) continue;
    const vals: (Val | { k: 'n'; who: { ar: string; en: string } })[] = []; let ok = true;
    tp.kinds.forEach((kind, j) => {
      if (!ok) return;
      const s = m[j + 1].trim();
      if (kind === 'n') {
        const who = names.get(s) || names.get(s.replace(/^(يا|ya|o) /u, '').trim());
        if (who) vals.push({ k: 'n', who }); else ok = false;
      } else { const v = parseSlot(kind, s); if (v) vals.push(v); else ok = false; }
    });
    if (!ok) continue;
    if (tp.l === lang) return { t: part, same: true };
    // each kind of slot appears once per sentence, so the values go by kind (word order differs between languages)
    const byKind = new Map(tp.kinds.map((kd, j) => [kd, vals[j]]));
    const tt = shown(idx.pb[tp.i], lang, g);
    const out = tt.replace(PH, (_m: string, kd: Kind, at: number) => {
      const v = byKind.get(kd)!;
      if (v.k === 'n') return nameFor((v as { who: { ar: string; en: string } }).who, lang);
      return renderSlot(v as Val, lang, needsBare(tt.slice(0, at), tt.slice(at + 3), lang));
    }).replace(/([ap]\.m\.)\./g, '$1');
    return { t: out, same: false };
  }
  return null;
}

// a whole message: answered here only when the whole of it, or every sentence of it, is in the phrasebook (or it carries no words:
// numbers, emoji, links); otherwise null, and the message goes to the outside service as a whole
export function lookup(idx: Index, text: string, lang: Lang, names: Names = new Map(), g?: Gender): { t: string; same: boolean } | null {
  const body = String(text || '').trim();
  if (!body) return { t: body, same: true };
  if (!/\p{L}/u.test(body.replace(/https?:\/\/\S+/g, ''))) return { t: body, same: true };   // nothing to translate
  const whole = one(idx, body, lang, names, g);   // the whole message first (a sentence may hold a comma)
  if (whole) return whole.same ? { t: body, same: true } : whole;
  // sentences: split after ! ? ؟ ، ; ؛ … and the Chinese marks, and after . or , only before a space (3.30 and 1,500 stay whole)
  const parts = body.split(/(?<=[!?؟،;؛\n…。！？，])\s*|(?<=[.,])\s+/u).map(s => s.trim()).filter(Boolean);
  if (parts.length < 2 || parts.length > 6) return null;
  const out: { t: string; same: boolean }[] = [];
  for (const p of parts) { const r = one(idx, p, lang, names, g); if (!r) return null; out.push(r); }
  if (out.every(r => r.same)) return { t: body, same: true };
  return { t: out.map(r => r.t).join(lang === 'zh' ? '' : ' '), same: false };
}

// A long message split into sentences (after . ! ? ، , ; and line breaks) where some are in the phrasebook and some are not: the
// known ones are answered here and only the others go out (owner 2026-12-14). Sentences, not clauses: a sentence translated alone
// keeps its grammar. Null when it is one sentence, or none or all of them are known (lookup handles those).
export function splitKnown(idx: Index, text: string, lang: Lang, names: Names = new Map(), g?: Gender): { t?: string; raw: string }[] | null {
  const body = String(text || '').trim();
  const parts = body.split(/(?<=[!?؟،;؛\n…。！？，])\s*|(?<=[.,])\s+/u).map(s => s.trim()).filter(Boolean);
  if (parts.length < 2 || parts.length > 12) return null;
  const out = parts.map(p => { const r = /\p{L}/u.test(p) ? one(idx, p, lang, names, g) : { t: p, same: true }; return r ? { t: r.same ? p : r.t, raw: p } : { raw: p }; });
  const known = out.filter(o => o.t !== undefined).length;
  return known && known < out.length ? out : null;
}
export const joinParts = (ts: string[], lang: Lang) => ts.join(lang === 'zh' ? '' : ' ');

// how many typed messages the phrasebook answers: every fixed wording, and for each wording with slots the values each slot reads
export function coverage(idx: Index): { fixed: number; withSlots: number; total: number } {
  const fixed = idx.exact.size;
  const withSlots = idx.tpl.reduce((n, t) => n + t.kinds.reduce((p, k) => p * SLOT_SIZE[k], 1), 0);
  return { fixed, withSlots, total: fixed + withSlots };
}

// The language a message is written in, when Waad can tell for sure (null when not). The outside service guesses the language of
// short messages badly (it read «Kumusta ka» as Estonian, «Salamat po» as Polish), so a sure answer is passed to it as the source.
// Scripts settle Chinese, Hindi (Devanagari), Bengali, and Urdu or Arabic by their own letters; Latin letters are told apart by the
// phrasebook's words: Filipino or English when most words are known and one language clearly leads. Urdu, Hindi and Bengali typed in
// English letters are left to the service (it reads them well as «hi-Latn»).
const TL_MARK = new Set(['po', 'opo', 'ako', 'ikaw', 'kayo', 'siya', 'kami', 'tayo', 'ang', 'ng', 'mga', 'naman', 'lang', 'kasi', 'wala', 'salamat',
  'kumusta', 'kamusta', 'bukas', 'ngayon', 'sige', 'oo', 'hindi', 'nasaan', 'saan', 'ano', 'bakit', 'paano', 'kailan', 'pupunta', 'papunta',
  'nandito', 'nandiyan', 'pasensya', 'ingat', 'magandang', 'umaga', 'hapon', 'gabi', 'trabaho', 'sahod', 'sweldo', 'kanina', 'mamaya']);
const UH_MARK = new Set(['hai', 'hain', 'nahi', 'nahin', 'kya', 'mera', 'meri', 'main', 'mein', 'aap', 'tum', 'ki', 'ko', 'se', 'kab', 'kahan', 'kyun',
  'bhai', 'abhi', 'kal', 'aaj', 'tha', 'thi', 'raha', 'rahi', 'gaya', 'gayi', 'karo', 'karein', 'chahiye', 'shukriya', 'theek', 'acha', 'accha']);
export function guessLang(idx: Index, text: string): Lang | null {
  const t = String(text || '');
  const n = (re: RegExp) => (t.match(re) || []).length;
  const han = n(/\p{Script=Han}/gu), deva = n(/\p{Script=Devanagari}/gu), beng = n(/\p{Script=Bengali}/gu), arab = n(/\p{Script=Arabic}/gu), lat = n(/\p{Script=Latin}/gu);
  const all = han + deva + beng + arab + lat;
  if (!all) return null;
  if (han / all > 0.6) return 'zh';
  if (deva / all > 0.6) return 'hi';
  if (beng / all > 0.6) return 'bn';
  if (arab / all > 0.6) {
    const ur = n(/[\u0679\u0688\u0691\u06BA\u06D2\u06D3\u06A9\u06CC\u06C1\u06BE]/g), ar = n(/[\u0643\u064A\u0629\u0649]/g);   // ٹ ڈ ڑ ں ے ۓ ک ی ہ ھ / ك ي ة ى
    return ur && !ar ? 'ur' : ar && !ur ? 'ar' : null;
  }
  if (lat / all < 0.8) return null;
  const toks = norm(t).split(' ').filter(w => /^\p{Script=Latin}{2,}$/u.test(w));
  if (!toks.length) return null;
  // words that only Filipino uses this way, and their Urdu/Hindi-in-English-letters counterparts (a short «Salamat po» is Filipino)
  const tlw = toks.filter(w => TL_MARK.has(w)).length, uhw = toks.filter(w => UH_MARK.has(w)).length;
  if (tlw && tlw > uhw && tlw / toks.length >= 0.3) return 'tl';
  const score: Partial<Record<Lang, number>> = {}; let known = 0;
  for (const w of toks) { const ls = idx.words.get(w); if (!ls) continue; known++; for (const l of ls) score[l] = (score[l] || 0) + 1 / ls.size; }
  const top = (Object.entries(score) as [Lang, number][]).sort((a, b) => b[1] - a[1]);
  if (!top.length || known / toks.length < 0.5) return null;
  const [l1, s1] = top[0], s2 = top[1]?.[1] || 0;
  return (l1 === 'tl' || l1 === 'en') && s1 >= 1 && s1 >= 2 * s2 ? l1 : null;
}

// Waad's shared memory (0251): a message translated once is reused by every company when it is short and carries nothing personal:
// at most 200 characters, no long number (phone, id, account), no e-mail or link, and no word that is the name of one of the writing
// company's employees (a typed name keeps the message inside its company). Confidential reports never (the caller checks the source).
export function shareable(text: string, names: Names = new Map()): boolean {
  const t = String(text || '').trim();
  if (!t || t.length > 200 || /\d{5,}/.test(asciiDigits(t).replace(/[\s-]/g, '')) || /@|https?:|www\./i.test(t)) return false;
  const w = norm(t).split(' ');
  for (let i = 0; i < w.length; i++) if (names.has(w[i]) || (i + 1 < w.length && names.has(w[i] + ' ' + w[i + 1]))) return false;
  return true;
}
