#!/usr/bin/env python3
"""The stored attachments for the daily backup (security review WAD-01): since 0198 the files live in the private Storage bucket «files»
and the database keeps only their path, so a database copy alone restores rows that point at nothing.
The objects are listed with the job's own database secret (storage.objects), the «files» Edge Function gives 10-minute links to them
(it checks the database-kept sweep key, so the job never holds the server key), and each file is written under <W>/files/<path> with a
manifest <W>/files.tsv: path, bytes, sha256. The restore drill checks every stored path against it.
The Actions logs are public: only counts are printed. Exit 2 when some files could not be copied (the database copy is still made)."""
import hashlib, json, os, re, subprocess, sys, urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
W = sys.argv[1]
db = re.sub(r'\s', '', os.environ.get('DB', ''))
psql = os.environ.get('PGBIN', '') + 'psql'
src = open(os.path.join(ROOT, 'app/src/core.js'), encoding='utf-8').read()
SB_URL = re.search(r"url: '([^']+)'", src).group(1)

def q(sql):
    r = subprocess.run([psql, '-X', '-tA', '-d', db, '-c', sql], capture_output=True, text=True, timeout=120)
    if r.returncode: raise RuntimeError('database query failed')
    return [x for x in r.stdout.split('\n') if x]

os.makedirs(os.path.join(W, 'files'), exist_ok=True)
man = open(os.path.join(W, 'files.tsv'), 'w', encoding='utf-8')
man.write('path\tbytes\tsha256\n')
try:
    has = q("select to_regclass('storage.objects') is not null")[0] == 't'
except Exception:
    has = False
paths = q("select name from storage.objects where bucket_id = 'files' order by name") if has else []
if not paths:
    man.close(); print('files: 0 stored files'); sys.exit(0)
key = (q('select k from public.file_sweep_key limit 1') or [''])[0]
ok = failed = size = 0
for i in range(0, len(paths), 100):
    batch = paths[i:i + 100]
    req = urllib.request.Request(SB_URL + '/functions/v1/files', data=json.dumps({'action': 'backup', 'key': key, 'paths': batch}).encode(),
                                 headers={'Content-Type': 'application/json'}, method='POST')
    try:
        with urllib.request.urlopen(req, timeout=60) as r: links = json.loads(r.read() or b'{}').get('files') or []
    except Exception:
        links = []
    got = {x.get('path'): x.get('url') for x in links if x.get('url')}
    for p in batch:
        u = got.get(p)
        if not u: failed += 1; continue
        try:
            with urllib.request.urlopen(u, timeout=120) as r: data = r.read()
        except Exception:
            failed += 1; continue
        dest = os.path.join(W, 'files', *p.split('/'))
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        open(dest, 'wb').write(data)
        man.write('%s\t%d\t%s\n' % (p, len(data), hashlib.sha256(data).hexdigest()))
        ok += 1; size += len(data)
man.close()
print('files: %d copied (%.1f MB), %d failed' % (ok, size / 1048576, failed))
if failed:
    print('::error::%d stored files could not be copied into the backup (is the «files» function deployed?)' % failed)
    sys.exit(2)
