import { assertEquals } from 'jsr:@std/assert@1';
import { basicAuth, checkPayment, okUuid, tokenOk } from './moyasar.ts';

const W = '11111111-2222-3333-4444-555555555555';
Deno.test('a paid payment with this request id counts', () => {
  const c = checkPayment({ id: 'x', status: 'paid', amount: 49900, currency: 'SAR', metadata: { waad_id: W } }, W);
  assertEquals([c.ok, c.status, c.halalas, c.currency], [true, 'paid', 49900, 'SAR']);
});
Deno.test('a paid payment of another request never counts', () => {
  assertEquals(checkPayment({ status: 'paid', amount: 49900, currency: 'SAR', metadata: { waad_id: 'other' } }, W).ok, false);
  assertEquals(checkPayment({ status: 'paid', amount: 49900, currency: 'SAR' }, W).ok, false);
});
Deno.test('initiated is pending, failed carries the bank message', () => {
  assertEquals(checkPayment({ status: 'initiated', amount: 100, currency: 'SAR', metadata: { waad_id: W } }, W).status, 'pending');
  const f = checkPayment({ status: 'failed', amount: 100, currency: 'SAR', metadata: { waad_id: W }, source: { message: 'INSUFFICIENT_FUNDS' } }, W);
  assertEquals([f.ok, f.status, f.message], [false, 'failed', 'INSUFFICIENT_FUNDS']);
});
Deno.test('a non-integer amount is refused', () => {
  assertEquals(checkPayment({ status: 'paid', amount: 499.5, currency: 'SAR', metadata: { waad_id: W } }, W).halalas, -1);
});
Deno.test('helpers', () => {
  assertEquals(okUuid(W), true); assertEquals(okUuid('1; drop'), false);
  assertEquals(basicAuth('sk_test_abc'), 'Basic ' + btoa('sk_test_abc:'));
});
Deno.test('webhook token: only the exact configured secret is trusted (WAD-35)', () => {
  assertEquals(tokenOk('s3cret-token-123', 's3cret-token-123'), true);
  assertEquals(tokenOk('s3cret-token-124', 's3cret-token-123'), false);
  assertEquals(tokenOk('s3cret', 's3cret-token-123'), false);
  assertEquals(tokenOk(undefined, 's3cret-token-123'), false);
  assertEquals(tokenOk('', ''), false);   // no secret configured: never trusted
  assertEquals(tokenOk(123, '123'), false);
});
