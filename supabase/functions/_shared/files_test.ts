import { assert, assertEquals, assertThrows } from 'jsr:@std/assert@1';
import { ALLOWED_MIME, b64Bytes, FILE_TABLES, inlineMime, MAX_FILE_BYTES, uploadMime, objectPath, okId, okTable, safeName } from './files.ts';

const C = '11111111-2222-3333-4444-555555555555', R = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';
Deno.test('files: only the attachment tables are accepted', () => {
  assert(okTable('request_attachments') && okTable('candidate_files'));
  assert(!okTable('employees') && !okTable('__proto__') && !okTable('constructor') && !okTable(''));
  assertEquals(Object.keys(FILE_TABLES).length, 22);   // + gov_docs (0237), law_firm_files (0241), supplier_files (0288), it_files (0289), legal_files (0291), platform_contract_files (0300), audit_evidence and calib_records (0307)
  assert(okTable("legal_files"));
});
Deno.test('files: the path is company/table/row, and nothing else gets through', () => {
  assertEquals(objectPath(C, 'document_files', R), `${C}/document_files/${R}`);
  assertThrows(() => objectPath('../x', 'document_files', R));
  assertThrows(() => objectPath(C, 'users', R));
  assertThrows(() => objectPath(C, 'document_files', R + '/../../x'));
  assert(okId(R) && !okId('x') && !okId(R.toUpperCase()));
});
Deno.test('files: only PDFs and pictures open in a tab', () => {
  assert(inlineMime('application/pdf') && inlineMime('IMAGE/PNG'));
  assert(!inlineMime('text/html') && !inlineMime('image/svg+xml') && !inlineMime('application/msword') && !inlineMime(null));
});
Deno.test('files: base64 to bytes, and a safe download name', () => {
  assertEquals([...b64Bytes('SGVsbG8=')], [72, 101, 108, 108, 111]);
  assertEquals(safeName('../../etc/"pass"wd'), '_pass_wd');
  assertEquals(safeName(''), 'file');
  assertEquals(safeName('عقد العمل.pdf'), 'عقد العمل.pdf');
});

Deno.test('0343: an object is stored with an accepted type only; the bucket takes the largest table limit', () => {
  if (uploadMime('application/pdf') !== 'application/pdf' || uploadMime('IMAGE/PNG') !== 'image/png') throw new Error('kept types');
  if (uploadMime('text/plain; charset=utf-8') !== 'text/plain') throw new Error('parameters dropped');
  if (uploadMime('text/html') !== 'application/octet-stream' || uploadMime('image/svg+xml') !== 'application/octet-stream' || uploadMime(null) !== 'application/octet-stream') throw new Error('others become a download');
  if (ALLOWED_MIME.some(m => /html|svg|javascript/.test(m))) throw new Error('no page or script type');
  if (Math.max(...Object.values(FILE_TABLES)) > MAX_FILE_BYTES) throw new Error('bucket limit below a table limit');
});
