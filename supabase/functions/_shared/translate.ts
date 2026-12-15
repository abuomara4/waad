// Conversation translation (0248): pure helpers for the «translate» Edge Function, tested in translate_test.ts.
// Microsoft Translator v3 (https://learn.microsoft.com/azure/ai-services/translator/reference/v3-0-translate) names Filipino «fil»
// and Simplified Chinese «zh-Hans» (it may detect a message as zh-Hans or zh-Hant).

export const LANGS = ['ar', 'en', 'ur', 'hi', 'tl', 'bn', 'zh'] as const;
export type Lang = typeof LANGS[number];
export const okLang = (l: unknown): l is Lang => typeof l === 'string' && (LANGS as readonly string[]).includes(l);
export const msLang = (l: Lang) => (l === 'tl' ? 'fil' : l === 'zh' ? 'zh-Hans' : l);
export const fromMs = (l: string): string => (l === 'fil' ? 'tl' : /^zh/.test(l) ? 'zh' : l);

// where each kind of conversation lives: a table the reader reads with their own login (its row rules apply), or, for confidential
// reports (no table access from the app), a function that returns only what the reader may see
// by: the column holding the writer (a woman's own words are shown in her form, phrases.ts); confidential reports keep no writer here
export const SOURCES: Record<string, { table?: string; rpc?: string; num?: boolean; by?: string }> = {
  chat: { table: 'chat_posts', num: true, by: 'user_id' },          // team chat (0188)
  grievance: { rpc: 'grievance_msg_texts' },                         // confidential reports and their replies (0154)
  note: { table: 'record_notes', by: 'created_by' },                 // notes and @mentions on any record (0098)
  ticket: { table: 'ticket_notes', by: 'by_user' },                  // service tickets (0157)
  it: { table: 'it_ticket_notes', by: 'by_user' },                   // IT tickets (0225)
  visitor: { table: 'visitor_chat_msgs', num: true, by: 'by_user' }, // website visitor chat, read by the company (0188)
};
export const okSrc = (s: unknown): s is string => typeof s === 'string' && Object.prototype.hasOwnProperty.call(SOURCES, s);

export const MAX_IDS = 50, MAX_CHARS = 20000;   // one call: at most 50 messages and 20,000 characters (the service's own limit is 50,000)
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// the ids asked for: whole positive numbers (chat, visitor) or uuids (the rest), no repeats, at most MAX_IDS, as text
export function cleanIds(ids: unknown, num = true): string[] {
  if (!Array.isArray(ids)) return [];
  const out: string[] = [];
  for (const x of ids) {
    let v = '';
    if (num) { const n = Number(x); if (Number.isSafeInteger(n) && n > 0) v = String(n); }
    else if (typeof x === 'string' && UUID.test(x)) v = x.toLowerCase();
    if (v && !out.includes(v)) out.push(v);
    if (out.length >= MAX_IDS) break;
  }
  return out;
}

// the messages to send, within the character limit (the rest wait for the next call)
export function batch(posts: { id: string; body: string }[]): { id: string; body: string }[] {
  const out: { id: string; body: string }[] = []; let n = 0;
  for (const p of posts) { const l = (p.body || '').length; if (!l) continue; if (n + l > MAX_CHARS) break; out.push(p); n += l; }
  return out;
}

// the service's answer → one row per message: the translation, or «same» when the message was already in the reader's language
// `from`: the language Waad told the service (phrases.ts guessLang); otherwise the service's own guess. A guess outside the seven
// languages of Waad («Kumusta ka» read as Estonian) is not trusted: the message is shown as written rather than mistranslated.
export function rowsFrom(src: string, sent: { id: string; body: string }[], answer: unknown, lang: Lang, from?: Lang): { src: string; ref: string; lang: Lang; body: string; same: boolean }[] {
  if (!Array.isArray(answer) || answer.length !== sent.length) throw new Error('unexpected answer');
  return sent.map((p, i) => {
    const a = answer[i] as { detectedLanguage?: { language?: string }; translations?: { text?: string }[] };
    const det = from || fromMs(String(a?.detectedLanguage?.language || '').replace(/-Latn$/, ''));
    const text = String(a?.translations?.[0]?.text ?? '');
    const same = det === lang || !okLang(det) || !text.trim() || text.trim() === p.body.trim();
    return { src, ref: p.id, lang, body: same ? p.body : text.slice(0, 8000), same };
  });
}

// the translation budget (security review WAD-37, 0259 tr_budget_take): the characters about to be sent, per company, reserved
// before the outside service is called; what was reserved and not sent is given back with tr_budget_release
export type Need = Record<string, number>;
export function charsByCompany(sent: { id: string; body: string }[], companyOf: (id: string) => string | undefined): Need {
  const out: Need = {};
  for (const p of sent) {
    const c = companyOf(p.id), n = (p.body || '').length;
    if (!c || !n) continue;
    out[c] = (out[c] || 0) + n;
  }
  return out;
}
// a − b, keeping only what is left above zero
export function minus(a: Need, b: Need): Need {
  const out: Need = {};
  for (const [c, n] of Object.entries(a)) { const v = n - (b[c] || 0); if (v > 0) out[c] = v; }
  return out;
}
