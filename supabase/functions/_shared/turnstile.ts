// The law-firm application behind an «I am not a robot» check (Cloudflare Turnstile, owner's decision 2026-12-16).
// The whole handler lives here so the tests can run it with a mocked fetch; supabase/functions/lawfirm/index.ts only wires the
// environment. Flow: the website's form (site/pages/partners.html) sends {p: <application>, token: <Turnstile token>}; the token is
// checked with Cloudflare's siteverify using the server secret TURNSTILE_SECRET (never in the repo, never logged), the hostname must
// be one of Waad's and the action the form's; only then the application goes to the database through law_firm_apply_verified
// (service key only, 0273), which keeps the e-mail confirmation and the per-device / per-address daily limits.
// Without TURNSTILE_SECRET the function refuses every application (fails closed) and says so.

export const SITEVERIFY = 'https://challenges.cloudflare.com/turnstile/v0/siteverify';
export const ACTION = 'lawfirm_apply';                       // the widget's action (partners.html renders it with this)
export const HOSTS = ['abuomara4.github.io', 'waad-4k1.pages.dev'];   // + TURNSTILE_HOSTNAMES (the own domain when it comes)
export const MAX_BODY = 16384;                               // the whole form is ~2 KB; a token is at most 2,048 characters
export const MAX_TOKEN = 2048;

export const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'GET, POST, OPTIONS' };

// every refusal: a code the page translates, an Arabic and an English text
export const MSG: Record<string, [string, string]> = {
  off: ['التحقق من أنك لست روبوتا غير مهيأ على الخادم بعد، فلم يُرسل الطلب. حاول لاحقا أو تواصل معنا.', 'The "not a robot" check is not set up on the server yet, so the application was not sent. Try later or contact us.'],
  many: ['محاولات كثيرة من هذا الجهاز، انتظر دقائق ثم حاول مرة أخرى.', 'Too many attempts from this device; wait a few minutes and try again.'],
  big: ['الطلب أكبر من المسموح.', 'The application is too large.'],
  bad: ['طلب غير صالح، حدّث الصفحة وحاول مرة أخرى.', 'Invalid request; reload the page and try again.'],
  robot: ['أكمل التحقق «لست روبوتا» ثم أرسل الطلب.', 'Complete the "I am not a robot" check, then send.'],
  expired: ['انتهت صلاحية التحقق، أعد التحقق ثم أرسل الطلب.', 'The check expired; verify again, then send.'],
  down: ['تعذر التحقق الآن، حاول بعد قليل.', 'Could not verify right now; try again shortly.'],
};

export const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...CORS, 'Content-Type': 'application/json' } });
export const refuse = (code: keyof typeof MSG & string, status: number) => reply({ code, message: MSG[code][0], message_en: MSG[code][1] }, status);

// the allowed hostnames: Waad's two sites + a comma-separated list from the environment; a subdomain of one counts (Pages previews)
export function hostList(extra: string | undefined): string[] {
  const more = (extra || '').split(',').map(h => h.trim().toLowerCase()).filter(h => /^[a-z0-9.-]{3,253}$/.test(h));
  return [...new Set([...HOSTS, ...more])];
}
export function hostOk(h: unknown, list: string[]): boolean {
  if (typeof h !== 'string' || !h) return false;
  const x = h.toLowerCase();
  return list.some(a => x === a || x.endsWith('.' + a));
}

// the visitor's address: Cloudflare's header first (set by Cloudflare, not by the visitor), then the proxy's
export function clientIp(h: Headers): string | null {
  const c = [h.get('cf-connecting-ip'), h.get('x-real-ip'), (h.get('x-forwarded-for') || '').split(',')[0]];
  for (const v of c) { const s = (v || '').trim(); if (s && s.length <= 45 && /^[0-9a-fA-F:.]+$/.test(s)) return s; }
  return null;
}

// a small per-instance limiter: at most `max` POSTs per address in `windowMs` (the database keeps its own daily limits)
export function limiter(max = 8, windowMs = 10 * 60 * 1000) {
  const m = new Map<string, number[]>();
  return (key: string, now = Date.now()): boolean => {
    if (m.size > 5000) for (const [k, v] of m) if (!v.length || v[v.length - 1] < now - windowMs) m.delete(k);
    const v = (m.get(key) || []).filter(t => t > now - windowMs);
    if (v.length >= max) { m.set(key, v); return false; }
    v.push(now); m.set(key, v); return true;
  };
}

// the body, read with a size cap (Content-Length can be missing or wrong)
export async function readBody(req: Request, max = MAX_BODY): Promise<string | null> {
  const n = Number(req.headers.get('content-length') || '0');
  if (n > max) return null;
  if (!req.body) return '';
  const r = req.body.getReader(); const parts: Uint8Array[] = []; let len = 0;
  for (;;) {
    const { done, value } = await r.read();
    if (done) break;
    len += value.length; if (len > max) { try { await r.cancel(); } catch { /* ignore */ } return null; }
    parts.push(value);
  }
  const all = new Uint8Array(len); let o = 0; for (const p of parts) { all.set(p, o); o += p.length; }
  return new TextDecoder().decode(all);
}

// {p, token}: p a plain object of at most 40 fields, token a Turnstile token
export function parseInput(s: string): { p: Record<string, unknown>; token: string } | 'bad' | 'robot' {
  let b: unknown;
  try { b = JSON.parse(s); } catch { return 'bad'; }
  if (!b || typeof b !== 'object' || Array.isArray(b)) return 'bad';
  const o = b as Record<string, unknown>, p = o.p;
  if (!p || typeof p !== 'object' || Array.isArray(p) || Object.keys(p).length > 40) return 'bad';
  if (typeof o.token !== 'string' || !o.token || o.token.length > MAX_TOKEN || !/^[\x21-\x7e]+$/.test(o.token)) return 'robot';
  return { p: p as Record<string, unknown>, token: o.token };
}

export type Verdict = { ok: true } | { ok: false; code: 'robot' | 'expired' | 'down' };

// Cloudflare's answer: success, Waad's hostname and the form's action; a used or old token asks for a new check
export async function verify(f: typeof fetch, secret: string, token: string, ip: string | null, hosts: string[]): Promise<Verdict> {
  const form = new URLSearchParams({ secret, response: token });
  if (ip) form.set('remoteip', ip);
  let j: Record<string, unknown>;
  try {
    const r = await f(SITEVERIFY, { method: 'POST', body: form, signal: AbortSignal.timeout(8000) });
    if (!r.ok) return { ok: false, code: 'down' };
    j = await r.json();
  } catch { return { ok: false, code: 'down' }; }
  const errs = Array.isArray(j['error-codes']) ? j['error-codes'] as string[] : [];
  if (j.success !== true) {
    if (errs.includes('timeout-or-duplicate')) return { ok: false, code: 'expired' };
    if (errs.some(e => e === 'missing-input-secret' || e === 'invalid-input-secret' || e === 'internal-error')) return { ok: false, code: 'down' };
    return { ok: false, code: 'robot' };
  }
  if (!hostOk(j.hostname, hosts) || j.action !== ACTION) return { ok: false, code: 'robot' };
  return { ok: true };
}

export type Deps = { secret: string; url: string; serviceKey: string; hosts: string[]; fetch: typeof fetch; allow: (key: string) => boolean };

export function handler(d: Deps) {
  return async (req: Request): Promise<Response> => {
    if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
    // the admin site asks whether the server is ready before the switch is turned on (never the secret itself)
    if (req.method === 'GET') return reply({ ready: !!d.secret && !!d.url && !!d.serviceKey });
    if (req.method !== 'POST') return reply({ error: 'method' }, 405);
    if (!d.secret || !d.url || !d.serviceKey) return refuse('off', 503);   // fails closed
    const ip = clientIp(req.headers);
    if (!d.allow(ip || 'unknown')) return refuse('many', 429);
    const s = await readBody(req);
    if (s === null) return refuse('big', 413);
    const inp = parseInput(s);
    if (inp === 'bad') return refuse('bad', 400);
    if (inp === 'robot') return refuse('robot', 400);
    const v = await verify(d.fetch, d.secret, inp.token, ip, d.hosts);
    if (!v.ok) return refuse(v.code, v.code === 'down' ? 503 : 400);
    let r: Response;
    try {
      r = await d.fetch(`${d.url}/rest/v1/rpc/law_firm_apply_verified`, { method: 'POST',
        headers: { apikey: d.serviceKey, Authorization: 'Bearer ' + d.serviceKey, 'Content-Type': 'application/json' }, body: JSON.stringify({ p: inp.p, p_ip: ip }) });
    } catch { return refuse('down', 503); }
    if (r.ok) return reply({ ok: true });
    const e = await r.json().catch(() => ({})) as Record<string, unknown>;
    // the database's own refusals (missing fields, daily limits) are Arabic texts written for the applicant
    if (r.status < 500 && typeof e.message === 'string' && e.message) return reply({ code: 'db', message: e.message }, 400);
    return refuse('down', 503);
  };
}
