// Supabase Edge Function «files» (0198): attachments live in the private Storage bucket «files», not in the database.
// action "move" {table, id}: the app calls it right after saving a file (still base64 in its row). The caller must see the row with
//   their own login; the file is copied to <company>/<table>/<id> and the row's copy is cleared. If anything fails the file simply
//   stays in the database and keeps working.
// action "url" {table, id}: a link valid for 60 seconds to a moved file, only for someone who can see the row with their own login.
//   PDFs and pictures open in the browser; anything else is a download (a stored HTML or SVG must never run as a page).
// action "backup": short links to stored files for the daily backup (the sweep key), see below.
// action "export_files": short links to one company's stored files for the Waad team's export, within the owner's approval (0270).
// action "sweep": moves a few files still in the database (oldest first) and removes the objects of deleted rows. Called by the notify
//   job every 10 minutes; it only ever moves files to their own place or deletes objects whose rows are gone, so it needs no login.
import { ALLOWED_MIME, b64Bytes, BUCKET, FILE_TABLES, inlineMime, MAX_FILE_BYTES, objectPath, okId, okTable, safeName, uploadMime } from '../_shared/files.ts';
import { withErrLog } from '../_shared/errlog.ts';   // 0343: failures kept in server_errors (name and code only)

const URL_ = Deno.env.get('SUPABASE_URL')!, ANON = Deno.env.get('SUPABASE_ANON_KEY')!, SERVICE = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...CORS, 'Content-Type': 'application/json' } });
const SV = { apikey: SERVICE, Authorization: 'Bearer ' + SERVICE };

async function service(fn: string, args: Record<string, unknown>) {
  const r = await fetch(`${URL_}/rest/v1/rpc/${fn}`, { method: 'POST', headers: { ...SV, 'Content-Type': 'application/json' }, body: JSON.stringify(args) });
  if (!r.ok) throw new Error(fn + ': ' + r.status + ' ' + (await r.text()).slice(0, 200));
  return r.json();
}
// the row as the caller sees it (their own login, so every permission and branch rule applies)
async function rowAsCaller(table: string, id: string, auth: string) {
  const r = await fetch(`${URL_}/rest/v1/${table}?id=eq.${id}&select=id,company_id,path,file_name,mime`, { headers: { apikey: ANON, Authorization: auth } });
  if (!r.ok) return null;
  const rows = await r.json();
  return Array.isArray(rows) && rows.length === 1 ? rows[0] : null;
}
async function put(path: string, mime: string, b64: string) {
  const send = () => fetch(`${URL_}/storage/v1/object/${BUCKET}/${path}`, { method: 'POST', headers: { ...SV, 'Content-Type': uploadMime(mime), 'x-upsert': 'true' }, body: b64Bytes(b64) });
  let r = await send();
  if (!r.ok && /bucket not found/i.test(await r.clone().text())) {   // the migration could not make the private bucket: make it once
    await fetch(`${URL_}/storage/v1/bucket`, { method: 'POST', headers: { ...SV, 'Content-Type': 'application/json' }, body: JSON.stringify({ id: BUCKET, name: BUCKET, public: false, file_size_limit: MAX_FILE_BYTES, allowed_mime_types: ALLOWED_MIME }) });   // 0343: types and size limited by Storage too
    r = await send();
  }
  if (!r.ok) throw new Error('upload: ' + r.status);
}
async function moveRow(table: string, id: string, company: string, mime: string, data: string) {
  const bytes = Math.floor(data.length * 3 / 4);
  if (bytes > FILE_TABLES[table] * 1.05) throw new Error('too large');
  const path = objectPath(company, table, id);
  await put(path, mime, data);
  return await service('file_move_done', { p_table: table, p_id: id, p_path: path });
}

Deno.serve(withErrLog('files', async req => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return reply({ error: 'POST only' }, 405);
  const auth = req.headers.get('Authorization') || '';
  // deno-lint-ignore no-explicit-any
  let p: any; try { p = await req.json(); } catch { return reply({ error: 'bad request' }, 400); }

  if (p.action === 'move' || p.action === 'url') {
    if (!okTable(p.table) || !okId(p.id)) return reply({ error: 'bad request' }, 400);
    const row = await rowAsCaller(p.table, p.id, auth);
    if (!row) return reply({ error: 'المرفق غير موجود' }, 404);
    if (p.action === 'move') {
      if (row.path) return reply({ ok: true, path: row.path });
      try {
        const [f] = await service('file_move_one', { p_table: p.table, p_id: p.id });
        if (!f) return reply({ ok: false });
        const done = await moveRow(p.table, p.id, f.company_id, f.mime, f.data);
        return reply({ ok: !!done });
      } catch (e) { return reply({ ok: false, error: (e as Error).message }, 200); }   // the file stays in the database
    }
    if (!row.path) return reply({ error: 'not moved' }, 409);
    // only the row's own place is ever signed (security review WAD-14: a path written into a row could point at another company's file)
    if (row.path !== objectPath(row.company_id, p.table, p.id)) return reply({ error: 'المرفق غير موجود' }, 404);
    const r = await fetch(`${URL_}/storage/v1/object/sign/${BUCKET}/${row.path}`, { method: 'POST', headers: { ...SV, 'Content-Type': 'application/json' }, body: JSON.stringify({ expiresIn: 60 }) });
    if (!r.ok) return reply({ error: 'sign ' + r.status }, 502);
    const { signedURL } = await r.json();
    const inline = inlineMime(row.mime);
    const url = `${URL_}/storage/v1${signedURL}` + (inline ? '' : `&download=${encodeURIComponent(safeName(row.file_name))}`);
    return reply({ url, inline, mime: row.mime, name: safeName(row.file_name) });
  }

  // a board document opened from an external member's private link (0237): the link is checked by the database, not a login;
  // 0338: the link may carry the session key of the member's one-time code (<64 hex>.<32 hex>), which gov_portal_doc_ok checks
  if (p.action === 'gov_url') {
    if (!okId(p.id) || typeof p.token !== 'string' || !/^[0-9a-f]{64}(\.[0-9a-f]{32})?$/.test(p.token)) return reply({ error: 'bad request' }, 400);
    const ok = await service('gov_portal_doc_ok', { p_token: p.token, p_doc: p.id }).catch(() => false);
    if (ok !== true) return reply({ error: 'المرفق غير موجود' }, 404);
    const g = await fetch(`${URL_}/rest/v1/gov_docs?id=eq.${p.id}&select=company_id,path,file_name,mime,data`, { headers: SV });
    const [row] = g.ok ? await g.json() : [];
    if (!row) return reply({ error: 'المرفق غير موجود' }, 404);
    if (!row.path) return reply({ data: row.data, mime: row.mime, name: safeName(row.file_name) });   // not moved yet: the bytes themselves
    if (row.path !== objectPath(row.company_id, 'gov_docs', p.id)) return reply({ error: 'المرفق غير موجود' }, 404);
    const r = await fetch(`${URL_}/storage/v1/object/sign/${BUCKET}/${row.path}`, { method: 'POST', headers: { ...SV, 'Content-Type': 'application/json' }, body: JSON.stringify({ expiresIn: 60 }) });
    if (!r.ok) return reply({ error: 'sign ' + r.status }, 502);
    const { signedURL } = await r.json();
    return reply({ url: `${URL_}/storage/v1${signedURL}&download=${encodeURIComponent(safeName(row.file_name))}`, mime: row.mime, name: safeName(row.file_name) });
  }

  // action "export_files" {key, table, ids}: the Waad team's export of one company (0270, WAD-27). The database checks the caller's
  // own login (a team member with the export permission, the one who made this export) and the export's key (two hours), and gives
  // the Storage places of those rows of that company only; each is signed for 5 minutes
  if (p.action === 'export_files') {
    if (typeof p.key !== 'string' || !/^[0-9a-f]{64}$/.test(p.key) || !okTable(p.table) || !Array.isArray(p.ids) || !p.ids.length || p.ids.length > 100 || !p.ids.every(okId))
      return reply({ error: 'bad request' }, 400);
    const r0 = await fetch(`${URL_}/rest/v1/rpc/platform_export_paths`, { method: 'POST', headers: { apikey: ANON, Authorization: auth, 'Content-Type': 'application/json' },
      body: JSON.stringify({ p_key: p.key, p_table: p.table, p_ids: p.ids }) });
    if (!r0.ok) return reply({ error: 'forbidden' }, 403);
    const rows: { id: string; path: string }[] = await r0.json();
    const ok = (Array.isArray(rows) ? rows : []).filter(x => { try { return okId(x.id) && x.path === objectPath(String(x.path).slice(0, 36), p.table, x.id); } catch { return false; } });
    if (!ok.length) return reply({ files: [] });
    const r = await fetch(`${URL_}/storage/v1/object/sign/${BUCKET}`, { method: 'POST', headers: { ...SV, 'Content-Type': 'application/json' }, body: JSON.stringify({ expiresIn: 300, paths: ok.map(x => x.path) }) });
    if (!r.ok) return reply({ error: 'sign ' + r.status }, 502);
    // deno-lint-ignore no-explicit-any
    const signed: any[] = await r.json(), byPath = new Map(ok.map(x => [x.path, x.id]));
    return reply({ files: signed.map(x => ({ id: byPath.get(x.path) || null, url: x.signedURL ? `${URL_}/storage/v1${x.signedURL}` : null })).filter(x => x.id) });
  }

  if (p.action === 'sweep') {
    let moved = 0, failed = 0, removed = 0;
    try {
      if (typeof p.key !== 'string' || !(await service('file_sweep_ok', { p_key: p.key }))) return reply({ error: 'forbidden' }, 403);
      const batch = await service('file_move_batch', { p_limit: 20, p_max_bytes: 15 * 1048576 });
      for (const f of batch) {
        try { if (await moveRow(f.tbl, f.id, f.company_id, f.mime, f.data)) moved++; } catch { failed++; }
      }
      const gone: string[] = await service('file_trash_take', { p_limit: 200 });
      if (gone.length) {
        // a refused or failed request puts the paths back as well as a bad answer (security review WAD-25: a network error skipped this)
        let done = false;
        try { const r = await fetch(`${URL_}/storage/v1/object/${BUCKET}`, { method: 'DELETE', headers: { ...SV, 'Content-Type': 'application/json' }, body: JSON.stringify({ prefixes: gone }) }); done = r.ok; }
        catch { done = false; }
        if (done) removed = gone.length; else await service('file_trash_back', { p_paths: gone });   // try again next time
      }
      const waiting = await service('files_waiting', {});
      return reply({ moved, failed, removed, waiting });   // counts only
    } catch (e) { return reply({ error: (e as Error).message, moved, failed, removed }, 500); }
  }
  // action "backup" {key, paths}: links valid for 10 minutes to up to 100 stored files, for the daily backup job only (it holds the same
  // database-kept key as the sweep). The job lists the objects itself with its database secret and keeps a copy of each file with its
  // checksum (security review WAD-01: restoring the database alone left every moved file's path pointing at nothing)
  if (p.action === 'backup') {
    if (typeof p.key !== 'string' || !(await service('file_sweep_ok', { p_key: p.key }).catch(() => false))) return reply({ error: 'forbidden' }, 403);
    const paths: string[] = Array.isArray(p.paths) ? p.paths.slice(0, 100) : [];
    if (!paths.length || paths.some(x => typeof x !== 'string' || !/^[0-9a-f-]{36}\/[a-z_]{2,40}\/[0-9a-f-]{36}$/.test(x))) return reply({ error: 'bad request' }, 400);
    const r = await fetch(`${URL_}/storage/v1/object/sign/${BUCKET}`, { method: 'POST', headers: { ...SV, 'Content-Type': 'application/json' }, body: JSON.stringify({ expiresIn: 600, paths }) });
    if (!r.ok) return reply({ error: 'sign ' + r.status }, 502);
    // deno-lint-ignore no-explicit-any
    const out = (await r.json()).map((x: any) => ({ path: x.path, url: x.signedURL ? `${URL_}/storage/v1${x.signedURL}` : null, error: x.error || null }));
    return reply({ files: out });
  }
  return reply({ error: 'unknown action' }, 400);
}));
