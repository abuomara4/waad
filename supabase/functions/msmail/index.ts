// Supabase Edge Function «msmail» (0337): a company's Microsoft 365 / Outlook recruitment mailbox, linked through Microsoft sign-in.
// Microsoft accepts no app passwords for reading mail over IMAP, so HR signs in with Microsoft once (OAuth 2.0 with PKCE, a public
// client: no secret anywhere) and this function keeps the refresh token; the notify job (recruit_mail.py) then reads the inbox
// read-only over IMAP with a short-lived token (XOAUTH2), like the other mailboxes.
//   {op: 'cfg'}  → {client_id, scope}, or {off: true} while the platform has no Microsoft app (secret MS_MAIL_CLIENT_ID, set by the owner)
//   {op: 'link', company, code, verifier, redirect} → the code is exchanged at Microsoft, the address read from the id_token, and the
//      link kept (recruit_mailbox_ms_save). Only a user who may link the company's mailbox (recruit_mailbox_ms_can, asked with his own login).
// Only Microsoft's sign-in host is called; nothing of the company's data is sent there.
import { jwtClaims, mailOf } from '../_shared/msmail.ts';
import { withErrLog } from '../_shared/errlog.ts';   // 0343: failures kept in server_errors (name and code only)

const URL_ = Deno.env.get('SUPABASE_URL')!, ANON = Deno.env.get('SUPABASE_ANON_KEY')!, SERVICE = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const CLIENT = (Deno.env.get('MS_MAIL_CLIENT_ID') || '').trim();
const SCOPE = 'openid email offline_access https://outlook.office.com/IMAP.AccessAsUser.All';
const TOKEN = 'https://login.microsoftonline.com/organizations/oauth2/v2.0/token';
const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...CORS, 'Content-Type': 'application/json' } });
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

Deno.serve(withErrLog('msmail', async req => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return reply({ error: 'POST only' }, 405);
  const auth = req.headers.get('Authorization') || '';
  if (!/^Bearer .{20,}/.test(auth)) return reply({ error: 'sign in' }, 401);
  let b: { op?: unknown; company?: unknown; code?: unknown; verifier?: unknown; redirect?: unknown };
  try { b = await req.json(); } catch { return reply({ error: 'bad request' }, 400); }
  if (!CLIENT) return reply({ off: true });
  if (b.op === 'cfg') return reply({ client_id: CLIENT, scope: SCOPE });
  if (b.op !== 'link') return reply({ error: 'bad request' }, 400);
  const company = String(b.company || ''), code = String(b.code || ''), verifier = String(b.verifier || ''), redirect = String(b.redirect || '');
  if (!UUID.test(company) || code.length < 10 || code.length > 4000 || !/^[A-Za-z0-9._~-]{43,128}$/.test(verifier) || !/^https:\/\/[^\s#]+$/.test(redirect)) return reply({ error: 'bad request' }, 400);
  // may the caller link this company's recruitment mailbox? (asked with his own login)
  const u = { apikey: ANON, Authorization: auth, 'Content-Type': 'application/json' };
  const can = await fetch(`${URL_}/rest/v1/rpc/recruit_mailbox_ms_can`, { method: 'POST', headers: u, body: JSON.stringify({ p_company: company }) }).then(r => r.ok ? r.json() : false).catch(() => false);
  if (can !== true) return reply({ error: 'غير مصرح' }, 403);
  const me = await fetch(`${URL_}/auth/v1/user`, { headers: { apikey: ANON, Authorization: auth } }).then(r => r.ok ? r.json() : null).catch(() => null);
  if (!me || !UUID.test(String(me.id || ''))) return reply({ error: 'sign in' }, 401);
  const t = await fetch(TOKEN, { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ client_id: CLIENT, grant_type: 'authorization_code', code, redirect_uri: redirect, code_verifier: verifier, scope: SCOPE }) }).catch(() => null);
  const j = t ? await t.json().catch(() => ({})) : {};
  if (!t || !t.ok || !j.refresh_token) { console.error('msmail: token', t ? t.status : 0, String(j.error || '')); return reply({ error: 'تعذّر الربط مع Microsoft، أعد المحاولة' }, 400); }
  const email = mailOf(jwtClaims(String(j.id_token || '')));
  if (!email) return reply({ error: 'لم يُعرف البريد من حساب Microsoft' }, 400);
  const s = await fetch(`${URL_}/rest/v1/rpc/recruit_mailbox_ms_save`, { method: 'POST', headers: { apikey: SERVICE, Authorization: 'Bearer ' + SERVICE, 'Content-Type': 'application/json' },
    body: JSON.stringify({ p_company: company, p_email: email, p_client: CLIENT, p_refresh: j.refresh_token, p_user: me.id }) });
  if (!s.ok) { console.error('msmail: save', s.status); return reply({ error: 'تعذّر حفظ الربط' }, 500); }
  return reply({ ok: true, email });
}));
