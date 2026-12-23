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
// Budget (0259, security review WAD-37): what goes out is reserved first against the platform's and the company's monthly caps
// (tr_budget_take); over a cap the messages are shown as written ({later: true, code: 'quota'}); a failed call gives the
// reservation back (tr_budget_release). msg_tr rows are tied to their message in the database (0259 msg_tr_bind) and deleted with it.
import { batch, charsByCompany, cleanIds, minus, msLang, okLang, okSrc, rowsFrom, SOURCES, type Lang, type Need } from '../_shared/translate.ts';
import { guessLang, type Index, joinParts, loadIndex, lookup, nameBook, shareable, splitKnown } from '../_shared/phrases.ts';
import { withErrLog } from '../_shared/errlog.ts';   // 0343: failures kept in server_errors (name and code only)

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
const rpc = (fn: string, args: unknown) => fetch(`${URL_}/rest/v1/rpc/${fn}`, { method: 'POST', headers: { ...SV, 'Content-Type': 'application/json' }, body: JSON.stringify(args) });
const release = (n: Need) => Object.keys(n).length ? rpc('tr_budget_release', { p_need: n }).then(() => {}, () => {}) : Promise.resolve();
const sha = async (t: string) => [...new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(t.trim())))].map(b => b.toString(16).padStart(2, '0')).join('');

// the messages as the caller sees them
async function asCaller(src: string, ids: string[], auth: string): Promise<{ id: string; body: string; company_id: string; by?: string }[] | null> {
  const s = SOURCES[src], h = { apikey: ANON, Authorization: auth };
  const r = s.rpc
    ? await fetch(`${URL_}/rest/v1/rpc/${s.rpc}`, { method: 'POST', headers: { ...h, 'Content-Type': 'application/json' }, body: JSON.stringify({ p_ids: ids }) })
    : await fetch(`${URL_}/rest/v1/${s.table}?id=in.(${ids.join(',')})&select=id,body,company_id${s.by ? ',' + s.by : ''}`, { headers: h });
  if (!r.ok) return null;
  const rows = await r.json();
  return Array.isArray(rows) ? rows.map((x: Record<string, unknown>) => ({ id: String(x.id), body: String(x.body || ''), company_id: String(x.company_id), by: s.by && x[s.by] ? String(x[s.by]) : undefined })) : null;
}

Deno.serve(withErrLog('translate', async req => {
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
  let held: Need = {};   // characters reserved and not yet sent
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
    const gen = new Map<string, 'm' | 'f'>();   // company:writer → the writer's gender, from their employee record
    const gOf = (p: { company_id: string; by?: string }) => (p.by ? gen.get(p.company_id + ':' + p.by) : undefined);
    if (rest.length) {
      const er = await fetch(`${URL_}/rest/v1/employees?company_id=in.(${cos.join(',')})&select=id,company_id,full_name,full_name_en,gender&limit=20000`, { headers: SV });
      const ppl = er.ok ? (await er.json()) as { id: string; company_id: string; full_name: string; full_name_en: string | null; gender: 'm' | 'f' }[] : [];
      books = new Map(cos.map(c => [c, nameBook(ppl.filter(x => x.company_id === c).map(x => ({ ar: x.full_name, en: x.full_name_en })))]));
      const writers = [...new Set(rest.map(p => p.by).filter(Boolean))];
      if (writers.length) {
        const mr = await fetch(`${URL_}/rest/v1/members?company_id=in.(${cos.join(',')})&user_id=in.(${writers.join(',')})&select=company_id,user_id,employee_id`, { headers: SV });
        const ms = mr.ok ? (await mr.json()) as { company_id: string; user_id: string; employee_id: string | null }[] : [];
        const g = new Map(ppl.map(x => [x.id, x.gender]));
        for (const m of ms) if (m.employee_id && g.get(m.employee_id)) gen.set(m.company_id + ':' + m.user_id, g.get(m.employee_id)!);
      }
      rest = rest.filter(p => {
        const r = IDX && lookup(IDX, p.body, lang, books.get(p.company_id), gOf(p));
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
    // 2c. a long message: its sentences in the phrasebook are answered here, only the others go out (each «id~k»), then joined back
    const plans = new Map<string, { t?: string; raw: string }[]>();
    const items: { id: string; body: string; company_id: string }[] = [];
    for (const p of rest) {
      const sk = IDX ? splitKnown(IDX, p.body, lang, books.get(p.company_id), gOf(p)) : null;
      if (!sk) { items.push(p); continue; }
      plans.set(p.id, sk);
      sk.forEach((x, k) => { if (x.t === undefined) items.push({ id: p.id + '~' + k, body: x.raw, company_id: p.company_id }); else saved += x.raw.length; });
    }
    for (const it of items) if (!guess.has(it.id)) guess.set(it.id, IDX ? guessLang(IDX, it.body) : null);
    if (memo) for (const it of items) if (!hs.has(it.id)) hs.set(it.id, await sha(it.body));
    for (const it of items) if (it.id.includes('~') && memo && shareable(it.body, books.get(it.company_id))) share.add(it.id);
    const todo = batch(items.map(p => ({ id: p.id, body: p.body })));
    // the characters sent are counted by tr_budget_take; this adds only what was answered inside Waad
    if (saved) await rpc('tr_usage_add', { p_chars: 0, p_saved: saved }).catch(() => {});
    if (fresh.length) {
      await fetch(`${URL_}/rest/v1/msg_tr`, { method: 'POST', headers: { ...SV, 'Content-Type': 'application/json', Prefer: 'resolution=ignore-duplicates' }, body: JSON.stringify(fresh) });
      for (const r of fresh) out[r.ref] = { t: r.body, same: r.same };
    }
    if (todo.length) {
      const coOf = new Map(items.map(p => [p.id, p.company_id]));
      const need = charsByCompany(todo, id => coOf.get(id));
      const bt = await rpc('tr_budget_take', { p_need: need });
      const bg = bt.ok ? await bt.json() as { ok: boolean; scope?: string } : null;
      if (!bg || !bg.ok) { console.error('translator budget', bg ? bg.scope : bt.status); return reply({ tr: out, later: true, code: bg ? 'quota' : 'budget' }); }
      held = need;
      const groups = new Map<string, typeof todo>();
      for (const p of todo) { const g = guess.get(p.id) || ''; if (!groups.has(g)) groups.set(g, []); groups.get(g)!.push(p); }
      const rows: { src: string; ref: string; lang: Lang; body: string; same: boolean }[] = [];
      for (const [g, part] of groups) {
        const mr = await fetch(`https://api.cognitive.microsofttranslator.com/translate?api-version=3.0&to=${msLang(lang)}${g ? '&from=' + msLang(g as Lang) : ''}`, {
          method: 'POST', headers: { 'Ocp-Apim-Subscription-Key': KEY, ...(REGION ? { 'Ocp-Apim-Subscription-Region': REGION } : {}), 'Content-Type': 'application/json' },
          body: JSON.stringify(part.map(p => ({ Text: p.body }))) });
        if (!mr.ok) { console.error('translator', mr.status); await release(held); held = {}; return reply({ tr: out, later: true, code: mr.status }); }   // the service's status only (401 key, 403 quota/region, 429 busy), never text
        held = minus(held, charsByCompany(part, id => coOf.get(id)));   // sent: counted for good
        rows.push(...rowsFrom(src, part, await mr.json(), lang, (g || undefined) as Lang | undefined));
      }
      // the split messages put back together (only when every sentence came back; the rest wait for the next call)
      const got = new Map(rows.map(r => [r.ref, r]));
      const whole = rows.filter(r => !r.ref.includes('~'));
      for (const [id, sk] of plans) {
        if (!sk.every((x, k) => x.t !== undefined || got.has(id + '~' + k))) continue;
        whole.push({ src, ref: id, lang, body: joinParts(sk.map((x, k) => x.t ?? got.get(id + '~' + k)!.body), lang).slice(0, 8000), same: false });
      }
      if (whole.length) await fetch(`${URL_}/rest/v1/msg_tr`, { method: 'POST', headers: { ...SV, 'Content-Type': 'application/json', Prefer: 'resolution=ignore-duplicates' }, body: JSON.stringify(whole) });
      if (memo) {
        const mem = rows.map(r => ({ company_id: coOf.get(r.ref), lang, h: hs.get(r.ref), body: r.body, same: r.same })).filter(m => m.company_id && m.h);
        if (mem.length) await fetch(`${URL_}/rest/v1/tr_memo`, { method: 'POST', headers: { ...SV, 'Content-Type': 'application/json', Prefer: 'resolution=ignore-duplicates' }, body: JSON.stringify(mem) }).catch(() => {});
      }
      const shr = rows.filter(r => share.has(r.ref)).map(r => ({ lang, h: hs.get(r.ref), body: r.body, same: r.same })).filter(m => m.h);
      if (shr.length) await fetch(`${URL_}/rest/v1/tr_shared`, { method: 'POST', headers: { ...SV, 'Content-Type': 'application/json', Prefer: 'resolution=ignore-duplicates' }, body: JSON.stringify(shr) }).catch(() => {});
      for (const r of whole) out[r.ref] = { t: r.body, same: r.same };
    }
    return reply({ tr: out });
  } catch (e) {
    await release(held);
    console.error('translate', (e as Error).message);   // never the message text
    return reply({ error: 'failed' }, 500);
  }
}));
