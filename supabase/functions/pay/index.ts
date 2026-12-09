// Supabase Edge Function «pay» (0230): confirms a Waad subscription paid by card through Moyasar.
// POST {id, payment}       from the app after Moyasar returns the browser (?waadpay=<id>&id=<payment>)
// POST {type, data:{...}}  Moyasar's webhook (payment_paid / payment_failed), set in the Moyasar dashboard
// Either way the payment is FETCHED from Moyasar with the secret key (server secret MOYASAR_SECRET_KEY, never in the page) and
// counts only when it is paid, carries this request's id, and its amount and currency match (card_pay_confirm checks them again).
import { basicAuth, checkPayment, okPaymentId, okUuid } from '../_shared/moyasar.ts';

const URL_ = Deno.env.get('SUPABASE_URL')!, SERVICE = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, SECRET = Deno.env.get('MOYASAR_SECRET_KEY') || '';
const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...CORS, 'Content-Type': 'application/json' } });

async function confirm(waadId: string, paymentId: string) {
  const r = await fetch('https://api.moyasar.com/v1/payments/' + paymentId, { headers: { Authorization: basicAuth(SECRET) } });
  if (!r.ok) return reply({ error: 'moyasar ' + r.status }, 502);   // in live mode Moyasar accepts the secret key only from allowed addresses
  const c = checkPayment(await r.json(), waadId);
  if (c.status === 'pending') return reply({ status: 'pending' });
  if (!c.ok && c.message === 'payment does not belong to this request') return reply({ error: 'mismatch' }, 400);
  const d = await fetch(`${URL_}/rest/v1/rpc/card_pay_confirm`, { method: 'POST', headers: { apikey: SERVICE, Authorization: 'Bearer ' + SERVICE, 'Content-Type': 'application/json' },
    body: JSON.stringify({ p_id: waadId, p_moyasar_id: paymentId, p_status: c.status, p_halalas: c.halalas, p_currency: c.currency, p_message: c.message || null }) });
  const out = await d.json().catch(() => ({}));
  return d.ok ? reply(out) : reply({ error: (out && out.message) || 'confirm ' + d.status }, 400);
}

Deno.serve(async req => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return reply({ error: 'method' }, 405);
  if (!SECRET) return reply({ error: 'card payment is not configured' }, 503);
  let b: Record<string, any>;
  try { b = await req.json(); } catch { return reply({ error: 'bad json' }, 400); }
  // the webhook: only the payment id and our request id are taken from it; everything else is fetched
  if (typeof b.type === 'string') {
    const p = b.data || {}, w = p.metadata && p.metadata.waad_id;
    if (b.type === 'webhook_verification') return reply({ ok: true });
    if (!okPaymentId(p.id) || !okUuid(w)) return reply({ ignored: true });
    return confirm(w, p.id);
  }
  if (!okUuid(b.id) || !okPaymentId(b.payment)) return reply({ error: 'bad request' }, 400);
  return confirm(b.id, b.payment);
});
