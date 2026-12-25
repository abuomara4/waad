// Supabase Edge Function «stores» (0361): a company's own online store on Salla or Zid. All the logic and its tests: _shared/stores_core.ts.
// Deployed with --no-verify-jwt (the platforms' webhooks have no login): a webhook is believed only with its signature, a user's request goes
// to the database with his own login, and the scheduled job shows its database key.
// Secrets (Supabase → Edge Functions → Secrets), entered by the owner; a platform stays «not available» until all of its own are there:
//   STORE_TOKEN_KEY (32 characters or more, made once and never changed: it seals the stores' keys)
//   SALLA_CLIENT_ID, SALLA_CLIENT_SECRET, SALLA_WEBHOOK_SECRET, SALLA_APP_ID (SALLA_OAUTH_MODE=custom only while trying an unpublished app)
//   ZID_CLIENT_ID, ZID_CLIENT_SECRET, ZID_APP_EVENT_SECRET
import { stores, UserError } from '../_shared/stores_core.ts';
import { APP_URL } from '../_shared/site_hosts.ts';
import { withErrLog } from '../_shared/errlog.ts';

const URL_ = (Deno.env.get('SUPABASE_URL') || '').replace(/\/$/, ''), ANON = Deno.env.get('SUPABASE_ANON_KEY') || '', SERVICE = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '';
const local = /^http:\/\/(127\.0\.0\.1|localhost)[:/]/.test(URL_ + '/');
const call = (fn: string, a: unknown, apikey: string, auth: string) => fetch(`${URL_}/rest/v1/rpc/${fn}`, { method: 'POST', headers: { apikey, Authorization: auth, 'Content-Type': 'application/json' }, body: JSON.stringify(a) });
const app = stores({
  env: k => Deno.env.get(k) || '', appUrl: (local && Deno.env.get('STORES_APP_URL')) || APP_URL, selfUrl: URL_ + '/functions/v1/stores',
  now: () => Date.now(), fetch: (i, o) => fetch(i, o), sleep: ms => new Promise(r => setTimeout(r, ms)),
  // deno-lint-ignore no-explicit-any
  defer: p => { const r = (globalThis as any).EdgeRuntime; if (r?.waitUntil) r.waitUntil(p); },
  rpc: async (fn, a) => { const r = await call(fn, a, SERVICE, 'Bearer ' + SERVICE); if (!r.ok) throw new Error('db ' + fn + ' ' + r.status); const t = await r.text(); return t ? JSON.parse(t) : null; },
  userRpc: async (auth, fn, a) => { const r = await call(fn, a, ANON, auth), j = await r.json().catch(() => null); if (!r.ok) throw new UserError(String(j?.message || 'تعذّر الطلب').slice(0, 300), r.status === 401 ? 401 : r.status === 403 ? 403 : 400); return j; },
});
Deno.serve(withErrLog('stores', app.handle));
