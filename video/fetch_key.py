# -*- coding: utf-8 -*-
"""Fetches the Azure Speech key into ~/.waad-speech-key (and its region into ~/.waad-speech-region) after the owner signs in
to Microsoft (device code, the same public sign-in the Azure CLI uses). The key is written straight to the private file and
never printed. The sign-in is kept for the next runs in ~/.waad-azure-session (private file) until `fetch_key.py forget`."""
import base64, json, os, subprocess, sys, time, urllib.parse, urllib.request
TENANT = '95fa430e-7082-4164-97bc-908ba22bb325'            # the Default Directory of waad.erp@gmail.com
CLIENT = '04b07795-8ddb-461a-bbee-02f9e1bf7b46'            # Microsoft Azure CLI (public client)
SESSION = os.path.expanduser('~/.waad-azure-session')
ARM = 'https://management.azure.com'

def call(url, data=None, headers=None, method='POST'):
    body = urllib.parse.urlencode(data).encode() if isinstance(data, dict) else (data or b'')
    req = urllib.request.Request(url, data=body if method == 'POST' else None, method=method, headers=headers or {})
    for _ in range(6):   # a short network drop must not end the sign-in
        try: return json.loads(urllib.request.urlopen(req, timeout=30).read() or b'{}')
        except urllib.error.HTTPError as e: return json.loads(e.read() or b'{}')
        except (urllib.error.URLError, OSError): time.sleep(5)
    return {'error': 'network'}

def save(t):
    if t.get('refresh_token'): open(SESSION, 'w').write(t['refresh_token']); os.chmod(SESSION, 0o600)

def token():
    if os.path.exists(SESSION):
        t = call('https://login.microsoftonline.com/%s/oauth2/v2.0/token' % TENANT, {'grant_type': 'refresh_token', 'client_id': CLIENT,
                 'refresh_token': open(SESSION).read().strip(), 'scope': ARM + '/.default offline_access'})
        if 'access_token' in t: save(t); return t['access_token']
    dc = call('https://login.microsoftonline.com/%s/oauth2/v2.0/devicecode' % TENANT, {'client_id': CLIENT, 'scope': ARM + '/.default offline_access'})
    print('افتح:', dc.get('verification_uri'), ' واكتب الرمز:', dc.get('user_code'), flush=True)
    subprocess.run(['open', '-a', 'Google Chrome', dc.get('verification_uri', '')])
    end = time.time() + int(dc.get('expires_in', 900))
    while time.time() < end:
        time.sleep(int(dc.get('interval', 5)))
        t = call('https://login.microsoftonline.com/%s/oauth2/v2.0/token' % TENANT, {'grant_type': 'urn:ietf:params:oauth:grant-type:device_code', 'client_id': CLIENT, 'device_code': dc['device_code']})
        if 'access_token' in t: save(t); return t['access_token']
        if t.get('error') not in ('authorization_pending', 'slow_down', 'network'): print('توقف الدخول:', t.get('error')); sys.exit(1)
    print('انتهت المهلة'); sys.exit(1)

def get(path, tok): return call(ARM + path, headers={'Authorization': 'Bearer ' + tok}, method='GET')

if __name__ == '__main__':
    if sys.argv[1:] == ['forget']:
        if os.path.exists(SESSION): os.remove(SESSION)
        print('نُسي الدخول'); sys.exit(0)
    tok = token()
    pl = tok.split('.')[1]; pl += '=' * (-len(pl) % 4); who = json.loads(base64.urlsafe_b64decode(pl))
    print('دخلت باسم:', who.get('unique_name') or who.get('upn'), '· الدليل:', who.get('tid'), flush=True)
    subs = get('/subscriptions?api-version=2022-12-01', tok)
    if 'value' not in subs: print('خطأ الاشتراكات:', json.dumps(subs.get('error', subs))[:300]); sys.exit(1)
    print('الاشتراكات:', [(s['subscriptionId'], s['displayName'], s['state']) for s in subs['value']], flush=True)
    accs = []
    for s in subs['value']:
        r = get('/subscriptions/%s/providers/Microsoft.CognitiveServices/accounts?api-version=2024-10-01' % s['subscriptionId'], tok)
        if 'value' not in r: print('خطأ الخدمات:', json.dumps(r.get('error', r))[:300]); continue
        accs += [(a['id'], a['name'], a.get('kind'), a.get('location')) for a in r['value']]
    print('الخدمات:', [(n, k, l) for _, n, k, l in accs], flush=True)
    pick = next((a for a in accs if a[1].lower() == 'waad-voice'), None) or next((a for a in accs if a[2] in ('SpeechServices', 'AIServices')), None)
    if not pick: print('ما لقيت خدمة الصوت'); sys.exit(1)
    k = call(ARM + pick[0] + '/listKeys?api-version=2024-10-01', b'', {'Authorization': 'Bearer ' + tok, 'Content-Length': '0'})
    key = k.get('key1', '')
    if not key: print('تعذّر جلب المفتاح:', json.dumps(k.get('error', k))[:200]); sys.exit(1)
    p = os.path.expanduser('~/.waad-speech-key'); open(p, 'w').write(key); os.chmod(p, 0o600)
    open(os.path.expanduser('~/.waad-speech-region'), 'w').write(pick[3])
    print('تم: حُفظ مفتاح', pick[1], 'في الملف الخاص، الطول', len(key), '· المنطقة', pick[3])
