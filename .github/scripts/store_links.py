#!/usr/bin/env python3
"""Linked stores (0361), every 10 minutes from notify.yml: asks the «stores» Edge Function to handle what a webhook left behind, read the
orders that were missed, renew the keys that are about to end and send the changed quantities and prices. Nothing is asked while no store
is linked. The key is read from the database with the job's own secret. The Actions logs are public: only counts are printed."""
import json, os, re, subprocess, sys, urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import siteconf
db = re.sub(r'\s', '', os.environ.get('DB', ''))
if not db: print('stores: no database secret'); sys.exit(0)
try:
    key = subprocess.run(['psql', db, '-tAc', "select k from public.file_sweep_key where exists(select 1 from public.store_links where status = 'on') limit 1"], capture_output=True, text=True, timeout=60).stdout.strip()
except Exception: key = ''
if not key: print('stores: none linked'); sys.exit(0)
total = {}
for _ in range(3):
    req = urllib.request.Request(siteconf.load()['supabase_url'] + '/functions/v1/stores', data=json.dumps({'op': 'sweep', 'key': key}).encode(), headers={'Content-Type': 'application/json'}, method='POST')
    try:
        with urllib.request.urlopen(req, timeout=110) as r: out = json.loads(r.read() or b'{}')
    except Exception as e: print('stores: function not reachable (%s)' % type(e).__name__); break
    if out.get('off'): print('stores: the platforms\' keys are not set'); break
    for k in ('events', 'links', 'orders', 'sent', 'failed'): total[k] = total.get(k, 0) + int(out.get(k) or 0)
    if not out.get('events') and not out.get('links'): break
print('stores: ' + (', '.join('%s %d' % x for x in total.items()) or 'nothing'))
