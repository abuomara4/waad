#!/usr/bin/env python3
"""Attachments → Supabase Storage (0198), every 10 minutes from notify.yml: asks the «files» Edge Function to move a few files still
kept in the database and to remove the stored objects of deleted rows. The sweep key is read from the database with the job's own
database secret, so nobody outside can run the sweep. The Actions logs are public: only counts are printed."""
import json, os, re, subprocess, sys, urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
src = open(os.path.join(ROOT, 'app/src/core.js'), encoding='utf-8').read()
SB_URL = re.search(r"url: '([^']+)'", src).group(1)
db = re.sub(r'\s', '', os.environ.get('DB', ''))
if not db:
    print('files: no database secret'); sys.exit(0)
try:
    key = subprocess.run(['psql', db, '-tAc', 'select k from public.file_sweep_key limit 1'], capture_output=True, text=True, timeout=60).stdout.strip()
except Exception:
    key = ''
if not key:
    print('files: not ready (migration 0198 not applied yet)'); sys.exit(0)
total = {'moved': 0, 'failed': 0, 'removed': 0}
waiting = None
for _ in range(5):   # up to 5 small batches a run (≈ 75 MB at most)
    req = urllib.request.Request(SB_URL + '/functions/v1/files', data=json.dumps({'action': 'sweep', 'key': key}).encode(),
                                 headers={'Content-Type': 'application/json'}, method='POST')
    try:
        with urllib.request.urlopen(req, timeout=110) as r: out = json.loads(r.read() or b'{}')
    except Exception as e:
        print('files: function not reachable (%s)' % type(e).__name__); break
    for k in total: total[k] += int(out.get(k) or 0)
    waiting = out.get('waiting')
    if not out.get('moved') and not out.get('removed'): break
print('files: moved %(moved)d, failed %(failed)d, removed %(removed)d' % total + ('' if waiting is None else ', waiting %s' % waiting))
