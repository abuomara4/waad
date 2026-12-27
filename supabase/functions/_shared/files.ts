// Attachments out of the database into Supabase Storage (0198). Pure helpers shared by the «files» Edge Function and its tests.
// A file is first saved as today (base64 in its table, so nothing is lost if the move fails); the function then copies it to the
// private bucket «files» at <company>/<table>/<row id> and clears the column. Reads go through short signed links.

// the tables that hold attachments, with the largest file each accepts (bytes)
export const FILE_TABLES: Record<string, number> = {
  agreement_files: 5 * 1048576, archive_docs: 5 * 1048576, candidate_files: 3 * 1048576, company_document_files: 5 * 1048576,
  contract_files: 5 * 1048576, custody_files: 5 * 1048576, document_files: 5 * 1048576, project_docs: 5 * 1048576,
  purchase_bill_files: 5 * 1048576, request_attachments: 5 * 1048576, supplier_inbox_files: 5 * 1048576, travel_files: 5 * 1048576,
  vehicle_files: 5 * 1048576, mail_applications: 3 * 1048576, gov_docs: 15 * 1048576,   // board packs (0237)
  law_firm_files: 15 * 1048576,   // documents between a company and its law firm (0241)
  acct_files: 15 * 1048576,   // documents between a company and its accounting office (0380)
  supplier_files: 5 * 1048576,   // a supplier's qualification documents and tender proposals (0288)
  it_files: 5 * 1048576,   // IT ticket and register attachments (0289)
  legal_files: 15 * 1048576,   // documents of cases, legal requests, matters and the other legal registers (0291)
  audit_evidence: 15 * 1048576, calib_records: 5 * 1048576,   // audit evidence and calibration certificates (0307)
  work_files: 5 * 1048576,   // files of a work log (0385)
  pr_files: 5 * 1048576,   // press clippings and releases' attachments (0355)
  platform_contract_files: 10 * 1048576,   // the signed paper contracts, readable by the Waad team only (0300)
};
export const BUCKET = 'files';
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

export function okTable(t: unknown): t is string { return typeof t === 'string' && Object.prototype.hasOwnProperty.call(FILE_TABLES, t); }
export function okId(id: unknown): id is string { return typeof id === 'string' && UUID.test(id); }
// where a row's file lives in the bucket: the company first, so a whole company can be listed or removed at once
export function objectPath(company: string, table: string, id: string): string {
  if (!okId(company) || !okTable(table) || !okId(id)) throw new Error('bad path');
  return `${company}/${table}/${id}`;
}
// only PDFs and pictures open in a tab; anything else is downloaded (a stored HTML or SVG must never run in the system's origin)
export function inlineMime(mime: unknown): boolean { return /^(application\/pdf|image\/(jpeg|png|webp|gif))$/.test(String(mime || '').toLowerCase()); }
// 0343: the types the bucket accepts (the same list as public.file_mime_ok in the database, which refuses anything else on save);
// the bucket is created / set with this list and the largest file any table takes, so Storage refuses the rest too
export const ALLOWED_MIME = ['application/pdf', 'image/jpeg', 'image/jpg', 'image/png', 'image/webp', 'image/gif', 'image/heic', 'image/heif', 'image/bmp', 'image/tiff',
  'text/plain', 'text/csv', 'text/xml', 'application/xml', 'application/json', 'application/zip', 'application/x-zip-compressed', 'application/rtf', 'text/rtf',
  'application/msword', 'application/vnd.ms-excel', 'application/vnd.ms-powerpoint', 'application/vnd.ms-outlook', 'message/rfc822',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'application/vnd.openxmlformats-officedocument.presentationml.presentation', 'application/vnd.oasis.opendocument.text',
  'application/vnd.oasis.opendocument.spreadsheet', 'application/vnd.oasis.opendocument.presentation',
  'audio/mpeg', 'audio/mp4', 'audio/x-m4a', 'video/mp4', 'application/octet-stream'];
export const MAX_FILE_BYTES = 15 * 1048576;
// the type an object is stored with: the row's type when it is on the list (parameters dropped), else a plain download
export function uploadMime(mime: unknown): string {
  const m = String(mime || '').toLowerCase().split(';')[0].trim();
  return ALLOWED_MIME.includes(m) ? m : 'application/octet-stream';
}
export function b64Bytes(b64: string): Uint8Array<ArrayBuffer> {
  const bin = atob(b64.replace(/\s/g, '')); const u = new Uint8Array(new ArrayBuffer(bin.length));
  for (let i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i);
  return u;
}
// a safe download name: no path, no control or quote characters, at most 120 characters
export function safeName(n: unknown): string {
  const s = String(n || 'file').split(/[\\/]/).pop()!.replace(/[\u0000-\u001f"<>|*?:]/g, '_').trim();
  return (s || 'file').slice(0, 120);
}
