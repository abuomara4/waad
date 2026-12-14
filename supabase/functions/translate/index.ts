// Supabase Edge Function «translate» (0248): conversations in the reader's language.
// {src, ids: [message ids], lang} → {tr: {id: {t, same}}}. The messages are read with the caller's own login (a table's row rules,
// or for confidential reports a function that returns only what the caller may see), so only messages they may already see are
// ever sent; the company must have chat_translate on. Each message is translated once per language and kept in msg_tr. Only the
// message text goes to Microsoft Translator (secrets AZURE_TRANSLATOR_KEY, AZURE_TRANSLATOR_REGION); without the key it answers
// {off: true} and the app shows the messages as written.
// Before the outside service (0250): the workplace phrasebook (everyday work sentences, «مرحبا {name}» for the company's own
// employees), then the same text already translated inside the same company (tr_memo; never across companies, never confidential
// reports), then (0251) the same short, impersonal text already translated anywhere in Waad (tr_shared). Only what none of them knows
// goes out; the characters answered inside Waad are counted as saved.
import { batch, cleanIds, msLang, okLang, okSrc, rowsFrom, SOURCES, type Lang } from '../_shared/translate.ts';
import { guessLang, type Index, loadIndex, lookup, nameBook, shareable } from '../_shared/phrases.ts';

const URL_ = Deno.env.get('SUPABASE_URL')!, ANON = Deno.env.get('SUPABASE_ANON_KEY')!, SERVICE = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const KEY = (Deno.env.get('AZURE_TRANSLATOR_KEY') || '').trim(), REGION = (Deno.env.get('AZURE_TRANSLATOR_REGION') || '').trim().toLowerCase();   // a pasted key may carry spaces or a line break
const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...CORS, 'Content-Type': 'application/json' } });
const SV = { apikey: SERVICE, Authorization: 'Bearer ' + SERVICE };
// the phrasebook's packed index lives in the database (0252: too big for this function's upload); read once per instance. Without
// it the function still answers (company memory, shared memory, the outside service), only without the phrasebook.
let IDX_P: Promise<Index | null> | null = null;
const getIdx = () => IDX_P || (IDX_P = (async () => {
  const r = await fetch(`${URL_}/rest/v1/tr_phrase_index?id=eq.1&select=gz`, { headers: SV });
  if (!r.ok) throw new Error('status ' + r.status);
  const [row] = (await r.json()) as { gz: string }[];
  return row ? await loadIndex(row.gz) : null;
})().catch(e => { console.error('phrase index', (e as Error).message); IDX_P = null; return null; }));
const sha = async (t: string) => [...new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(t.trim())))].map(b => b.toString(16).padStart(2, '0')).join('');

// the messages as the caller sees them
async function asCaller(src: string, ids: string[], auth: string): Promise<{ id: string; body: string; company_id: string }[] | null> {
  const s = SOURCES[src], h = { apikey: ANON, Authorization: auth };
  const r = s.rpc
    ? await fetch(`${URL_}/rest/v1/rpc/${s.rpc}`, { method: 'POST', headers: { ...h, 'Content-Type': 'application/json' }, body: JSON.stringify({ p_ids: ids }) })
    : await fetch(`${URL_}/rest/v1/${s.table}?id=in.(${ids.join(',')})&select=id,body,company_id`, { headers: h });
  if (!r.ok) return null;
  const rows = await r.json();
  return Array.isArray(rows) ? rows.map((x: { id: unknown; body: string; company_id: string }) => ({ id: String(x.id), body: x.body || '', company_id: x.company_id })) : null;
}

Deno.serve(async req => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return reply({ error: 'POST only' }, 405);
  const auth = req.headers.get('Authorization') || '';
  if (!/^Bearer .{20,}/.test(auth)) return reply({ error: 'sign in' }, 401);
  let body: { src?: unknown; ids?: unknown; lang?: unknown };
  try { body = await req.json(); } catch { return reply({ error: 'bad request' }, 400); }
  const src = body.src ?? 'chat', lang = body.lang;
  if (!okSrc(src) || !okLang(lang)) return reply({ error: 'bad request' }, 400);
  const ids = cleanIds(body.ids, !!SOURCES[src].num);
  if (!ids.length) return reply({ error: 'bad request' }, 400);
  if (!KEY) return reply({ off: true });
  try {
    const posts = await asCaller(src, ids, auth);
    if (!posts) return reply({ error: 'not allowed' }, 403);
    if (!posts.length) return reply({ tr: {} });
    const cos = [...new Set(posts.map(p => p.company_id))];
    const cr = await fetch(`${URL_}/rest/v1/companies?id=in.(${cos.join(',')})&select=id,chat_translate`, { headers: SV });
    const on = new Set(((await cr.json()) as { id: string; chat_translate: boolean }[]).filter(c => c.chat_translate).map(c => c.id));
    const mine = posts.filter(p => on.has(p.company_id));
    if (!mine.length) return reply({ off: true });
    const out: Record<string, { t: string; same: boolean }> = {};
    const kr = await fetch(`${URL_}/rest/v1/msg_tr?src=eq.${src}&lang=eq.${lang}&ref=in.(${mine.map(p => p.id).join(',')})&select=ref,body,same`, { headers: SV });
    for (const k of (await kr.json()) as { ref: string; body: string; same: boolean }[]) out[k.ref] = { t: k.body, same: k.same };
    const IDX = await getIdx();
    let rest = mine.filter(p => !out[p.id]), saved = 0;
    const fresh: { src: string; ref: string; lang: Lang; body: string; same: boolean }[] = [];
    // 1. the phrasebook (names: the company's employees, read here with the service key and never sent anywhere)
    let books = new Map<string, ReturnType<typeof nameBook>>();
    if (rest.length) {
      const er = await fetch(`${URL_}/rest/v1/employees?company_id=in.(${cos.join(',')})&select=company_id,full_name,full_name_en&limit=20000`, { headers: SV });
      const ppl = er.ok ? (await er.json()) as { company_id: string; full_name: string; full_name_en: string | null }[] : [];
      books = new Map(cos.map(c => [c, nameBook(ppl.filter(x => x.company_id === c).map(x => ({ ar: x.full_name, en: x.full_name_en })))]));
      rest = rest.filter(p => {
        const r = IDX && lookup(IDX, p.body, lang, books.get(p.company_id));
        if (!r) return true;
        fresh.push({ src, ref: p.id, lang, body: r.t.slice(0, 8000), same: r.same }); saved += p.body.length; return false;
      });
    }
    // 2. the same text already translated inside the same company
    const memo = src !== 'grievance';
    const hs = new Map<string, string>();
    if (memo && rest.length) {
      for (const p of rest) hs.set(p.id, await sha(p.body));
      const mr0 = await fetch(`${URL_}/rest/v1/tr_memo?company_id=in.(${cos.join(',')})&lang=eq.${lang}&h=in.(${[...new Set(hs.values())].join(',')})&select=company_id,h,body,same`, { headers: SV });
      const got = mr0.ok ? (await mr0.json()) as { company_id: string; h: string; body: string; same: boolean }[] : [];
      const key = new Map(got.map(g => [g.company_id + ':' + g.h, g]));
      rest = rest.filter(p => {
        const g = key.get(p.company_id + ':' + hs.get(p.id)); if (!g) return true;
        fresh.push({ src, ref: p.id, lang, body: g.same ? p.body : g.body, same: g.same }); saved += p.body.length; return false;
      });
    }
    // 2b. the same short, impersonal text already translated anywhere in Waad (shared by every company; never confidential reports,
    //     never a message naming one of the company's employees, a long number, an e-mail or a link)
    const share = new Set(memo ? rest.filter(p => shareable(p.body, books.get(p.company_id))).map(p => p.id) : []);
    if (share.size) {
      const sh = [...new Set(rest.filter(p => share.has(p.id)).map(p => hs.get(p.id)!))];
      const sr = await fetch(`${URL_}/rest/v1/tr_shared?lang=eq.${lang}&h=in.(${sh.join(',')})&select=h,body,same`, { headers: SV });
      const got = new Map((sr.ok ? (await sr.json()) as { h: string; body: string; same: boolean }[] : []).map(g => [g.h, g]));
      rest = rest.filter(p => {
        const g = share.has(p.id) && got.get(hs.get(p.id)!); if (!g) return true;
        fresh.push({ src, ref: p.id, lang, body: g.same ? p.body : g.body, same: g.same }); saved += p.body.length; return false;
      });
    }
    // 3. the outside service, for what is left, told the source language when Waad can tell it (a message already in the reader's
    //    language is not sent at all)
    const guess = new Map(rest.map(p => [p.id, IDX ? guessLang(IDX, p.body) : null]));
    rest = rest.filter(p => {
      if (guess.get(p.id) !== lang) return true;
      fresh.push({ src, ref: p.id, lang, body: p.body, same: true }); saved += p.body.length; return false;
    });
    const todo = batch(rest.map(p => ({ id: p.id, body: p.body })));
    if (!todo.length && saved) await fetch(`${URL_}/rest/v1/rpc/tr_usage_add`, { method: 'POST', headers: { ...SV, 'Content-Type': 'application/json' }, body: JSON.stringify({ p_chars: 0, p_saved: saved }) }).catch(() => {});
    if (fresh.length) {
      await fetch(`${URL_}/rest/v1/msg_tr`, { method: 'POST', headers: { ...SV, 'Content-Type': 'application/json', Prefer: 'resolution=ignore-duplicates' }, body: JSON.stringify(fresh) });
      for (const r of fresh) out[r.ref] = { t: r.body, same: r.same };
    }
    if (todo.length) {
      const groups = new Map<string, typeof todo>();
      for (const p of todo) { const g = guess.get(p.id) || ''; if (!groups.has(g)) groups.set(g, []); groups.get(g)!.push(p); }
      const rows: { src: string; ref: string; lang: Lang; body: string; same: boolean }[] = [];
      for (const [g, part] of groups) {
        const mr = await fetch(`https://api.cognitive.microsofttranslator.com/translate?api-version=3.0&to=${msLang(lang)}${g ? '&from=' + msLang(g as Lang) : ''}`, {
          method: 'POST', headers: { 'Ocp-Apim-Subscription-Key': KEY, ...(REGION ? { 'Ocp-Apim-Subscription-Region': REGION } : {}), 'Content-Type': 'application/json' },
          body: JSON.stringify(part.map(p => ({ Text: p.body }))) });
        if (!mr.ok) { console.error('translator', mr.status); return reply({ tr: out, later: true, code: mr.status }); }   // the service's status only (401 key, 403 quota/region, 429 busy), never text
        rows.push(...rowsFrom(src, part, await mr.json(), lang, (g || undefined) as Lang | undefined));
      }
      // the month's use for the admin site's warning (0249): characters sent, never the text
      await fetch(`${URL_}/rest/v1/rpc/tr_usage_add`, { method: 'POST', headers: { ...SV, 'Content-Type': 'application/json' }, body: JSON.stringify({ p_chars: todo.reduce((n, p) => n + p.body.length, 0), p_saved: saved }) }).catch(() => {});
      await fetch(`${URL_}/rest/v1/msg_tr`, { method: 'POST', headers: { ...SV, 'Content-Type': 'application/json', Prefer: 'resolution=ignore-duplicates' }, body: JSON.stringify(rows) });
      if (memo) {
        const co = new Map(rest.map(p => [p.id, p.company_id]));
        const mem = rows.map(r => ({ company_id: co.get(r.ref), lang, h: hs.get(r.ref), body: r.body, same: r.same })).filter(m => m.company_id && m.h);
        if (mem.length) await fetch(`${URL_}/rest/v1/tr_memo`, { method: 'POST', headers: { ...SV, 'Content-Type': 'application/json', Prefer: 'resolution=ignore-duplicates' }, body: JSON.stringify(mem) }).catch(() => {});
      }
      const shr = rows.filter(r => share.has(r.ref)).map(r => ({ lang, h: hs.get(r.ref), body: r.body, same: r.same })).filter(m => m.h);
      if (shr.length) await fetch(`${URL_}/rest/v1/tr_shared`, { method: 'POST', headers: { ...SV, 'Content-Type': 'application/json', Prefer: 'resolution=ignore-duplicates' }, body: JSON.stringify(shr) }).catch(() => {});
      for (const r of rows) out[r.ref] = { t: r.body, same: r.same };
    }
    return reply({ tr: out });
  } catch (e) {
    console.error('translate', (e as Error).message);   // never the message text
    return reply({ error: 'failed' }, 500);
  }
});
