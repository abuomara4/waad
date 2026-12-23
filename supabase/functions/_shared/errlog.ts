// 0343: a failed Edge Function call is kept in the database table server_errors (the function's name and a short code only:
// no request, no company data), so the Waad team sees it in the admin site and the uptime workflow alerts on a spike.
export type Logger = (fn: string, code: string, status: number) => Promise<void>;

// the code kept for an answer: 5xx → HTTP5xx, a thrown error → EXC, anything else → nothing
export function edgeCode(status: number, thrown = false): string | null {
  if (thrown) return 'EXC';
  return status >= 500 && status <= 599 ? 'HTTP' + status : null;
}

// written with the service key (log_edge_error is granted to service_role only); a failure to log never fails the call
export const logEdgeError: Logger = async (fn, code, status) => {
  const url = Deno.env.get('SUPABASE_URL'), key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !key) return;
  try {
    await fetch(`${url}/rest/v1/rpc/log_edge_error`, { method: 'POST', headers: { apikey: key, Authorization: 'Bearer ' + key, 'Content-Type': 'application/json' },
      body: JSON.stringify({ p_fn: fn, p_code: code, p_status: status }) });
  } catch { /* logging is best effort */ }
};

// wraps a Deno.serve handler: 5xx answers and thrown errors are logged; a thrown error becomes a plain 500
export function withErrLog(fn: string, h: (req: Request) => Response | Promise<Response>, log: Logger = logEdgeError) {
  return async (req: Request): Promise<Response> => {
    try {
      const r = await h(req);
      const c = edgeCode(r.status);
      if (c) await log(fn, c, r.status);
      return r;
    } catch (_e) {
      await log(fn, 'EXC', 500);
      return new Response(JSON.stringify({ error: 'internal error' }), { status: 500, headers: { 'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*' } });
    }
  };
}
