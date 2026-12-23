// Supabase Edge Function «pay» (0230): confirms a Waad subscription paid by card through Moyasar.
// POST {id, payment}       from the app after Moyasar returns the browser (?waadpay=<id>&id=<payment>)
// POST {type, data:{...}}  Moyasar's webhook (payment_paid / payment_failed), set in the Moyasar dashboard
// Either way the payment is FETCHED from Moyasar with the secret key (server secret MOYASAR_SECRET_KEY, never in the page) and
// counts only when it is paid, carries this request's id, and its amount and currency match (card_pay_confirm checks them again).
// Before Moyasar is asked (security review WAD-35, 0259 card_pay_check): the request must exist here, be unpaid and at most 7 days
// old, and a request is checked at most once every 5 seconds and 40 times in all, so a loop of made-up calls cannot use up Moyasar's
// limits for the live key. A paid request is answered from Waad's own record. Moyasar's webhook with the secret_token set in its
// dashboard (server secret MOYASAR_WEBHOOK_SECRET, optional) is never held back; without that secret a webhook that comes too soon
// gets 429, so Moyasar sends it again.
import { basicAuth, checkPayment, okPaymentId, okUuid, tokenOk } from '../_shared/moyasar.ts';
import { withErrLog } from '../_shared/errlog.ts';   // 0343: failures kept in server_errors (name and code only)

const URL_ = Deno.env.get('SUPABASE_URL')!, SERVICE = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, SECRET = Deno.env.get('MOYASAR_SECRET_KEY') || '';
const HOOK_SECRET = (Deno.env.get('MOYASAR_WEBHOOK_SECRET') || '').trim();
const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...CORS, 'Content-Type': 'application/json' } });

const SV = { apikey: SERVICE, Authorization: 'Bearer ' + SERVICE, 'Content-Type': 'application/json' };

async function confirm(waadId: string, paymentId: string, webhook = false, trusted = false) {
  // Waad's own record first: no call to Moyasar for an unknown, paid, old or just-checked request
  const g = await fetch(`${URL_}/rest/v1/rpc/card_pay_check`, { method: 'POST', headers: SV, body: JSON.stringify({ p_id: waadId, p_moyasar_id: paymentId, p_trusted: trusted }) });
  if (!g.ok) return reply({ error: 'check ' + g.status }, 503);
  const gate = await g.json() as { go: boolean; http?: number; wait?: boolean; reply?: unknown };
  if (!gate.go) {
    // the app polls while a payment is pending: a check inside the pause is answered «pending» (it asks again a moment later);
    // a webhook inside the pause gets 429 so that Moyasar sends it again
    if (gate.wait && !webhook) return reply(gate.reply);
    return reply(gate.reply, gate.http || 400);
  }
  const r = await fetch('https://api.moyasar.com/v1/payments/' + paymentId, { headers: { Authorization: basicAuth(SECRET) } });
  if (!r.ok) return reply({ error: 'moyasar ' + r.status }, 502);   // in live mode Moyasar accepts the secret key only from allowed addresses
  const c = checkPayment(await r.json(), waadId);
  if (c.status === 'pending') return reply({ status: 'pending' });
  if (!c.ok && c.message === 'payment does not belong to this request') return reply({ error: 'mismatch' }, 400);
  const d = await fetch(`${URL_}/rest/v1/rpc/card_pay_confirm`, { method: 'POST', headers: SV,
    body: JSON.stringify({ p_id: waadId, p_moyasar_id: paymentId, p_status: c.status, p_halalas: c.halalas, p_currency: c.currency, p_message: c.message || null }) });
  const out = await d.json().catch(() => ({}));
  return d.ok ? reply(out) : reply({ error: (out && out.message) || 'confirm ' + d.status }, 400);
}

Deno.serve(withErrLog('pay', async req => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return reply({ error: 'method' }, 405);
  if (!SECRET) return reply({ error: 'card payment is not configured' }, 503);
  let b: Record<string, any>;
  try { b = await req.json(); } catch { return reply({ error: 'bad json' }, 400); }
  // the webhook: only the payment id and our request id are taken from it; everything else is fetched
  if (typeof b.type === 'string') {
    const p = b.data || {}, w = p.metadata && p.metadata.waad_id;
    if (b.type === 'webhook_verification') return reply({ ok: true });
    const trusted = tokenOk(b.secret_token, HOOK_SECRET);
    if (HOOK_SECRET && !trusted) return reply({ error: 'token' }, 401);   // a secret is set: a webhook without it is not Moyasar's
    if (!okPaymentId(p.id) || !okUuid(w)) return reply({ ignored: true });
    return confirm(w, p.id, true, trusted);
  }
  if (!okUuid(b.id) || !okPaymentId(b.payment)) return reply({ error: 'bad request' }, 400);
  return confirm(b.id, b.payment);
}));
