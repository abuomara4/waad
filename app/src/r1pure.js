'use strict';
/* ===== 0343 pure rules (node test: app/tests/r1pure_test.js): which failed server call is a fault worth reporting, batches, punch keys ===== */
// a failed call (HTTP status, PostgREST / Postgres error code) → the code kept in server_errors, or null when it is a refusal the
// user can fix (a check, a duplicate, no permission, a wrong number) or no connection at all
const SRV_CLASSES = ['0A', '08', '21', '25', '2B', '2F', '39', '3F', '40', '42', '44', '53', '54', '55', '57', '58', 'XX', 'P0'];
function srvErrWorth(status, code) {
  const c = String(code || '').toUpperCase();
  if (/^PGRST[12]\d\d$/.test(c)) return c;                 // the request or the schema (a function or column missing): a fault
  if (/^PGRST/.test(c)) return null;                          // sign-in / token answers
  if (/^[0-9A-Z]{5}$/.test(c)) {
    if (c === '42501' || c === 'P0001') return null;        // no permission; a message written for the user (raise exception)
    if (c === '22012') return c;                              // division by zero
    return SRV_CLASSES.includes(c.slice(0, 2)) ? c : null;
  }
  const s = +status || 0;
  return s >= 500 && s <= 599 ? 'HTTP' + s : null;
}
// the function name of a REST path (/rest/v1/rpc/<name>), or null
const srvFnOf = path => { const m = /^\/rest\/v1\/rpc\/([a-z0-9_]{1,63})(?:[?#]|$)/.exec(String(path || '')); return m ? m[1] : null; };
// a list in batches of n (the bulk calls take up to 200 at a time)
function inBatches(a, n) { const out = [], k = Math.max(1, n | 0); for (let i = 0; i < (a || []).length; i += k) out.push(a.slice(i, i + k)); return out; }
// a random UUID for a kiosk punch (crypto.randomUUID where the browser has it)
function punchKey(rnd) {
  if (!rnd && typeof crypto !== 'undefined' && crypto.randomUUID) return crypto.randomUUID();
  const b = []; for (let i = 0; i < 16; i++) b.push(rnd ? rnd() : (typeof crypto !== 'undefined' && crypto.getRandomValues ? crypto.getRandomValues(new Uint8Array(1))[0] : Math.floor(Math.random() * 256)));
  b[6] = (b[6] & 0x0f) | 0x40; b[8] = (b[8] & 0x3f) | 0x80;
  const h = b.map(x => (x & 255).toString(16).padStart(2, '0')).join('');
  return h.slice(0, 8) + '-' + h.slice(8, 12) + '-' + h.slice(12, 16) + '-' + h.slice(16, 20) + '-' + h.slice(20);
}
if (typeof module !== 'undefined') module.exports = { srvErrWorth, srvFnOf, inBatches, punchKey };
