"""Tests for health_alerts.py (0343): the pure rules only, no database, no network."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import health_alerts as H
fails = 0
def ok(c, name):
    global fails
    print(('PASS  ' if c else 'FAIL  ') + name)
    if not c: fails += 1
quiet = {'beats': {'notify': {'age_min': 5, 'ok_age_min': 5, 'status': 'success'}, 'backup': {'age_min': 100, 'ok_age_min': 100}},
         'ce': {'h1': 3, 'users': 1, 'cos': 1, 'avg': 2}, 'se': {'h1': 0, 'avg': 0, 'top': []}, 'sent': {}}
ok(H.decide(quiet) == [], 'a quiet hour: nothing to send')
late = dict(quiet, beats={'notify': {'age_min': 45}, 'backup': {'age_min': 30, 'ok_age_min': 500}})
k = [a[0] for a in H.decide(late)]
ok(k == ['job_notify', 'job_backup'], 'a notify job silent for 45 minutes and no good backup for 8 hours')
ok(H.decide(dict(late, sent={'job_notify': 30, 'job_backup': 400})) == [('job_backup',) + H.decide(late)[1][1:]], 'an alert sent 30 minutes ago is not repeated; one sent 6+ hours ago is')
ok([a[0] for a in H.decide(dict(quiet, beats={'backup': {'age_min': 10, 'ok_age_min': None}}))] == ['job_backup'], 'a backup that never succeeded is reported')
ok(H.decide(dict(quiet, beats={})) == [], 'no heartbeat yet (before the first run): nothing')
spike = dict(quiet, ce={'h1': 60, 'users': 5, 'cos': 2, 'avg': 4})
ok([a[0] for a in H.decide(spike)] == ['client_errors'], 'browser errors: 60 in an hour from 5 users against 4 an hour')
ok(H.decide(dict(quiet, ce={'h1': 60, 'users': 1, 'cos': 1, 'avg': 4})) == [], 'one user''s broken browser is not a spike')
ok(H.decide(dict(quiet, ce={'h1': 60, 'users': 9, 'cos': 3, 'avg': 30})) == [], 'twice the usual is not a spike')
se = dict(quiet, se={'h1': 25, 'avg': 1, 'top': [{'src': 'rpc', 'fn': 'jd_save', 'code': '42883', 'n': 20}]})
a = H.decide(se)
ok([x[0] for x in a] == ['server_errors'] and 'jd_save 42883 × 20' in a[0][2], 'server errors: the alert names the function and the code')
ok(H.usage_jump([{'timestamp': i, 'total_rest_requests': 1000, 'total_auth_requests': 10} for i in range(14)]) is None, 'API requests: a steady week, nothing')
rows = [{'timestamp': i, 'total_rest_requests': 10000} for i in range(12)] + [{'timestamp': 12, 'total_rest_requests': 200000}, {'timestamp': 13, 'total_storage_requests': 100000}]
ok(H.usage_jump(rows) == (300000, 20000), 'API requests: the last day at 15× the usual')
ok(H.usage_jump([]) is None and H.usage_jump(None) is None and H.usage_jump([{'x': 1}] * 3) is None, 'API requests: an empty or unknown answer is ignored')
print('%d failed' % fails); sys.exit(1 if fails else 0)
