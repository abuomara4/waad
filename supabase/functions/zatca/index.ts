// Supabase Edge Function «zatca»: the server side of the Fatoora (ZATCA Phase 2) link (docs/ZATCA_PHASE2.md).
// action "onboard" {company, otp, env}: the owner / an admin pastes the OTP from the Fatoora portal; the function checks the
// caller with the database (their own login), creates the key + CSR, passes ZATCA's six compliance documents, gets the
// production certificate and stores it with the service key. The private key never leaves the server.
// With "branch" the same is done for one branch, which becomes an e-invoicing unit of its own.
// action "process" {company}: send what is waiting, in chain order (simplified → reporting, standard → clearance). Called by the
// app right after posting a sales document and when a finance user opens it; the caller must be allowed to see the sales.
import { onboard, type Company } from '../_shared/fatoora.ts';
import { processCompany } from '../_shared/process.ts';
import type { Env } from '../_shared/csr.ts';
import { withErrLog } from '../_shared/errlog.ts';   // 0343: failures kept in server_errors (name and code only)

const URL_ = Deno.env.get('SUPABASE_URL')!, ANON = Deno.env.get('SUPABASE_ANON_KEY')!, SERVICE = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...CORS, 'Content-Type': 'application/json' } });

async function rpc(fn: string, args: unknown, auth: string, key: string) {
  const r = await fetch(`${URL_}/rest/v1/rpc/${fn}`, { method: 'POST', headers: { apikey: key, Authorization: auth, 'Content-Type': 'application/json' }, body: JSON.stringify(args) });
  const t = await r.text(); let b: unknown = t; try { b = JSON.parse(t); } catch { /* text */ }
  // deno-lint-ignore no-explicit-any
  if (!r.ok) throw new Error((b as any)?.message || t || String(r.status));
  return b;
}
const service = (fn: string, args: Record<string, unknown>) => rpc(fn, args, 'Bearer ' + SERVICE, SERVICE);

Deno.serve(withErrLog('zatca', async req => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return reply({ error: 'POST only' }, 405);
  const auth = req.headers.get('Authorization') || '';
  // deno-lint-ignore no-explicit-any
  let p: any; try { p = await req.json(); } catch { return reply({ error: 'bad request' }, 400); }
  if (p.action === 'onboard') {
    const env: Env = ['sandbox', 'simulation', 'production'].includes(p.env) ? p.env : 'simulation';
    if (!/^[0-9a-f-]{36}$/.test(String(p.company)) || !/^\d{6}$/.test(String(p.otp || '').trim())) return reply({ error: 'رمز OTP من 6 أرقام' }, 400);
    // with "branch": that branch becomes an e-invoicing unit of its own (own certificate, counter and chain — 0139)
    const br = p.branch ? String(p.branch) : null;
    if (br && !/^[0-9a-f-]{36}$/.test(br)) return reply({ error: 'bad request' }, 400);
    let info: Company;
    try { info = await rpc(br ? 'zatca_unit_onboard_info' : 'zatca_onboard_info', br ? { p_company: p.company, p_branch: br } : { p_company: p.company }, auth, ANON) as Company; }
    catch (e) { return reply({ error: (e as Error).message }, 403); }
    try {
      const r = await onboard(env, info, p.otp);
      const keep = { p_env: env, p_serial: r.egsSerial, p_cert: r.cert, p_key: r.keyPem, p_token: r.token, p_secret: r.secret };
      if (br) await service('zatca_unit_onboarded', { p_company: p.company, p_branch: br, ...keep });
      else await service('zatca_onboarded', { p_company: p.company, ...keep });
      return reply({ ok: true, env, results: r.results });
    } catch (e) {
      const msg = (e as Error).message;
      await (br ? service('zatca_unit_onboard_failed', { p_company: p.company, p_branch: br, p_error: msg }) : service('zatca_onboard_failed', { p_company: p.company, p_error: msg })).catch(() => {});
      return reply({ error: msg }, 422);
    }
  }
  if (p.action === 'process') {
    if (!/^[0-9a-f-]{36}$/.test(String(p.company))) return reply({ error: 'bad request' }, 400);
    let ok = false;
    try { ok = await rpc('zatca_can_send', { p_company: p.company }, auth, ANON) === true; } catch { ok = false; }
    if (!ok) return reply({ error: 'غير مصرح' }, 403);
    try { return reply({ ok: true, done: await processCompany(p.company, service) }); }
    catch (e) { return reply({ error: (e as Error).message }, 500); }
  }
  return reply({ error: 'unknown action' }, 400);
}));
