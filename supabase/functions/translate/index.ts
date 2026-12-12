// Supabase Edge Function «translate» (0248): conversations in the reader's language.
// {src, ids: [message ids], lang} → {tr: {id: {t, same}}}. The messages are read with the caller's own login (a table's row rules,
// or for confidential reports a function that returns only what the caller may see), so only messages they may already see are
// ever sent; the company must have chat_translate on. Each message is translated once per language and kept in msg_tr. Only the
// message text goes to Microsoft Translator (secrets AZURE_TRANSLATOR_KEY, AZURE_TRANSLATOR_REGION); without the key it answers
// {off: true} and the app shows the messages as written.
import { batch, cleanIds, msLang, okLang, okSrc, rowsFrom, SOURCES } from '../_shared/translate.ts';

const URL_ = Deno.env.get('SUPABASE_URL')!, ANON = Deno.env.get('SUPABASE_ANON_KEY')!, SERVICE = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const KEY = (Deno.env.get('AZURE_TRANSLATOR_KEY') || '').trim(), REGION = (Deno.env.get('AZURE_TRANSLATOR_REGION') || '').trim().toLowerCase();   // a pasted key may carry spaces or a line break
const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...CORS, 'Content-Type': 'application/json' } });
const SV = { apikey: SERVICE, Authorization: 'Bearer ' + SERVICE };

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
    const todo = batch(mine.filter(p => !out[p.id]).map(p => ({ id: p.id, body: p.body })));
    if (todo.length) {
      const mr = await fetch(`https://api.cognitive.microsofttranslator.com/translate?api-version=3.0&to=${msLang(lang)}`, {
        method: 'POST', headers: { 'Ocp-Apim-Subscription-Key': KEY, ...(REGION ? { 'Ocp-Apim-Subscription-Region': REGION } : {}), 'Content-Type': 'application/json' },
        body: JSON.stringify(todo.map(p => ({ Text: p.body }))) });
      if (!mr.ok) { console.error('translator', mr.status); return reply({ tr: out, later: true, code: mr.status }); }   // the service's status only (401 key, 403 quota/region, 429 busy), never text
      const rows = rowsFrom(src, todo, await mr.json(), lang);
      // the month's use for the admin site's warning (0249): characters sent, never the text
      await fetch(`${URL_}/rest/v1/rpc/tr_usage_add`, { method: 'POST', headers: { ...SV, 'Content-Type': 'application/json' }, body: JSON.stringify({ p_chars: todo.reduce((n, p) => n + p.body.length, 0) }) }).catch(() => {});
      await fetch(`${URL_}/rest/v1/msg_tr`, { method: 'POST', headers: { ...SV, 'Content-Type': 'application/json', Prefer: 'resolution=ignore-duplicates' }, body: JSON.stringify(rows) });
      for (const r of rows) out[r.ref] = { t: r.body, same: r.same };
    }
    return reply({ tr: out });
  } catch (e) {
    console.error('translate', (e as Error).message);   // never the message text
    return reply({ error: 'failed' }, 500);
  }
});
