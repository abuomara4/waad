// «msmail» (0337): reading the address from Microsoft's id_token (pure; tested in msmail_test.ts)
// the claims of a JWT (the id_token Microsoft returned over TLS to this function: read, not verified, only for the address)
export function jwtClaims(t: string): Record<string, unknown> {
  try {
    const p = t.split('.')[1].replace(/-/g, '+').replace(/_/g, '/');
    return JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(p + '='.repeat((4 - p.length % 4) % 4)), c => c.charCodeAt(0))));
  } catch { return {}; }
}
export function mailOf(c: Record<string, unknown>): string {
  const v = [c.email, c.preferred_username, c.upn].map(x => String(x || '').trim().toLowerCase()).find(x => /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(x));
  return v || '';
}

