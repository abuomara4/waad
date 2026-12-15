// Pure checks on a payment fetched from Moyasar (GET https://api.moyasar.com/v1/payments/:id, docs.moyasar.com/api/payments/02-fetch-payment).
// Amounts are in halalas (1 SAR = 100). A payment counts for a Waad card request only when it carries that request's id in its
// metadata (waad_id): the browser's return link and the webhook body are never trusted on their own.

export type MoyasarPayment = { id?: string; status?: string; amount?: number; currency?: string; metadata?: Record<string, string> | null; source?: { message?: string } | null };
export type Check = { ok: boolean; status: 'paid' | 'failed' | 'pending'; halalas: number; currency: string; message: string };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const okUuid = (s: unknown): s is string => typeof s === 'string' && UUID.test(s);
// Moyasar payment ids are UUIDs as well
export const okPaymentId = okUuid;

export function checkPayment(p: MoyasarPayment, waadId: string): Check {
  const halalas = Number.isInteger(p?.amount) ? p.amount as number : -1, currency = String(p?.currency || ''), message = String(p?.source?.message || '');
  if (!p || p.metadata?.waad_id !== waadId) return { ok: false, status: 'failed', halalas, currency, message: 'payment does not belong to this request' };
  if (p.status === 'paid' || p.status === 'captured') return { ok: true, status: 'paid', halalas, currency, message };
  if (p.status === 'initiated' || p.status === 'authorized') return { ok: false, status: 'pending', halalas, currency, message };
  return { ok: false, status: 'failed', halalas, currency, message: message || String(p.status || '') };
}

export const basicAuth = (secret: string) => 'Basic ' + btoa(secret + ':');

// Moyasar's webhook carries the secret_token set with it in the Moyasar dashboard (server secret MOYASAR_WEBHOOK_SECRET here).
// A webhook with the right token is trusted to skip the pause between checks (security review WAD-35); compared in constant time.
// No secret configured → never trusted (the webhook is then checked like any other caller).
export function tokenOk(given: unknown, secret: string): boolean {
  if (!secret || typeof given !== 'string' || given.length !== secret.length) return false;
  let d = 0;
  for (let i = 0; i < secret.length; i++) d |= given.charCodeAt(i) ^ secret.charCodeAt(i);
  return d === 0;
}
