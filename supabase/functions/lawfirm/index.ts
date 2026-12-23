// Supabase Edge Function «lawfirm» (0273, owner's decision 2026-12-16): the website's law-firm application behind Cloudflare
// Turnstile. POST {p, token} → {ok} or {code, message, message_en}; GET → {ready} (the admin site checks it before the switch).
// Deployed with --no-verify-jwt (visitors have no login); it trusts nobody: the token is verified with Cloudflare, then the
// application goes in with the service key through law_firm_apply_verified. All the logic and its tests: _shared/turnstile.ts.
// Secrets (Supabase → Edge Functions → Secrets): TURNSTILE_SECRET (required; without it every application is refused),
// TURNSTILE_HOSTNAMES (optional, comma-separated extra hostnames, e.g. the own domain).
import { handler, hostList, limiter } from '../_shared/turnstile.ts';
import { withErrLog } from '../_shared/errlog.ts';   // 0343: failures kept in server_errors (name and code only)

Deno.serve(withErrLog('lawfirm', handler({
  secret: (Deno.env.get('TURNSTILE_SECRET') || '').trim(),
  url: Deno.env.get('SUPABASE_URL') || '',
  serviceKey: Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '',
  hosts: hostList(Deno.env.get('TURNSTILE_HOSTNAMES')),
  fetch: (i, o) => fetch(i, o),
  allow: limiter(),
})));
