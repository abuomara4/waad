import { assertEquals } from 'jsr:@std/assert@1';
import { edgeCode, withErrLog } from './errlog.ts';

Deno.test('errlog (0343): only 5xx answers and thrown errors are kept', () => {
  assertEquals(edgeCode(200), null); assertEquals(edgeCode(400), null); assertEquals(edgeCode(403), null);
  assertEquals(edgeCode(500), 'HTTP500'); assertEquals(edgeCode(502), 'HTTP502'); assertEquals(edgeCode(200, true), 'EXC');
});
Deno.test('errlog (0343): the wrapper logs a 5xx and a throw, nothing else, and answers 500 for a throw', async () => {
  const seen: string[] = [];
  const log = async (fn: string, code: string, status: number) => { seen.push(`${fn}:${code}:${status}`); };
  const ok = withErrLog('t', () => new Response('ok'), log);
  const bad = withErrLog('t', () => new Response('x', { status: 503 }), log);
  const boom = withErrLog('t', () => { throw new Error('secret detail'); }, log);
  assertEquals((await ok(new Request('http://x'))).status, 200);
  assertEquals((await bad(new Request('http://x'))).status, 503);
  const r = await boom(new Request('http://x'));
  assertEquals(r.status, 500); assertEquals((await r.text()).includes('secret'), false);
  assertEquals(seen, ['t:HTTP503:503', 't:EXC:500']);
});
