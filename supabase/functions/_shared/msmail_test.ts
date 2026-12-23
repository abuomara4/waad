// deno test --allow-read supabase/functions/_shared/
import { assertEquals } from 'jsr:@std/assert@1';
import { jwtClaims, mailOf } from './msmail.ts';

const b64u = (o: unknown) => btoa(String.fromCharCode(...new TextEncoder().encode(JSON.stringify(o)))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
Deno.test('msmail: the address from the id_token (email, then preferred_username, then upn)', () => {
  assertEquals(mailOf(jwtClaims('x.' + b64u({ email: 'Jobs@Co.SA' }) + '.y')), 'jobs@co.sa');
  assertEquals(mailOf(jwtClaims('x.' + b64u({ preferred_username: 'hr@contoso.onmicrosoft.com', name: 'موارد' }) + '.y')), 'hr@contoso.onmicrosoft.com');
  assertEquals(mailOf(jwtClaims('x.' + b64u({ upn: 'a@b.sa', email: 'not-an-address' }) + '.y')), 'a@b.sa');
  assertEquals(mailOf(jwtClaims('broken')), '');
  assertEquals(mailOf({}), '');
});
