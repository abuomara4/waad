"""Tests for the reports sent to chosen people (0386): which letters one person gets when his departments have different times.
Nothing is read or sent: the database, the figures and the mail are fakes. Run: python3 .github/scripts/report_to_test.py (must end with "0 failed")"""
import json, os, sys, types
D = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, D)
os.environ['DB'] = 'postgresql://nobody@127.0.0.1:1/none'
# the job runs when it is read: its functions only, without the run at its end
src = open(os.path.join(D, 'notify_new_companies.py'), encoding='utf-8').read()
assert src.count('\nrun_part(team)\n') == 1, 'the end of the job has changed'
N = types.ModuleType('notify_job'); N.__file__ = os.path.join(D, 'notify_new_companies.py')
exec(compile(src.split('\nrun_part(team)\n')[0], N.__file__, 'exec'), N.__dict__)

passed = failed = 0
def ok(c, name):
    global passed, failed
    passed += bool(c); failed += not c; print(('PASS ' if c else 'FAIL ') + name)

G = N.report_groups
ok(G(['fin']) == [['fin', 'purch', 'stock']], 'finance carries purchasing and inventory, as before')
ok(G(['fin'], ['stock']) == [['fin', 'purch']], 'inventory with times of its own is not in the daily finance report')
ok(G(['fin', 'stock']) == [['fin', 'purch', 'stock']], 'on the day both are due they are one letter')
ok(G(['stock'], ['fin']) == [['stock']], 'inventory alone on its own day')
ok(G(['hr'], ['recruit', 'train']) == [['hr']] and G(['hr'], []) == [['hr', 'recruit', 'train']], 'recruitment and training under HR in the same way')
ok(G(['exec'], ['fin']) == [['exec']] and G(None) == [None] and G(None, None) == [None], 'the whole report and the owner\'s stay one')
ok(G(['fin', 'sales'], ['stock']) in ([['fin', 'purch'], ['sales']], [['sales'], ['fin', 'purch']]), 'one letter for each department')

# the job itself: what it asks the database for, for a person with finance daily and inventory monthly
asked, marks, sent = [], [], []
row = dict(request_id=None, company_id='c1', name='منشأة', email='x@example.com', kind='week', from_date='2026-12-13', to_date='2026-12-19', recipient_id='r1', sections=['fin', 'sales'], branch_id=None, dept_id=None, skip=['stock'])
def psql(q):
    asked.append(q)
    if 'reports_due' in q: return json.dumps([row])
    if 'reports_mark' in q: marks.append(q)
    return 'f'
N.psql = psql
N.copy_make = lambda r, to, ref, secs=None: asked.append(('copy', to, ref, secs)) or dict(id='k', delivery='link', data=dict(kind='week', cur=dict(zip(('from', 'to'), (r['from_date'], r['to_date']))), sections=secs))
N.copy_done = lambda *a, **k: None
N.zdg = lambda d: d
N.copy_link_mail = lambda *a, **k: ('text', 'html')
N.mail_co = lambda *a, **k: sent.append(a[1]) or True
N.reports()
c = [x[3] for x in asked if isinstance(x, tuple)]
ok(sorted(map(tuple, c)) == [('fin', 'purch'), ('sales',)], 'the job makes one copy for each department, without inventory: %s' % c)
ok(len(sent) == 2 and len(marks) == 1 and 'true' in marks[0], 'two letters, and the person is marked once')
row.pop('skip'); asked.clear(); N.reports()
ok([x[3] for x in asked if isinstance(x, tuple) and 'fin' in x[3]] == [['fin', 'purch', 'stock']], 'a database without the new column sends as before')
# a daily trial copy on a quiet day (0386): always sent, saying that nothing happened; the ordinary daily letter stays silent
import re as _re
def quiet(request):
    asked.clear(); marks.clear(); sent.clear(); bodies.clear()
    row.update(kind='day', from_date='2026-12-19', to_date='2026-12-19', sections=['sales'], request_id=request, recipient_id=None if request else 'r1'); N.reports()
bodies = []; N.day_brief = lambda *a, **k: None; N.day_mail = lambda *a, **k: 1 / 0
N.mail_co = lambda *a, **k: sent.append(a[1]) or bodies.append(a[3]) or True
_psql = N.psql; N.psql = lambda q: '{}' if 'site_content' in q else _psql(q)
quiet('q1'); ok(len(sent) == 1 and 'لا يوجد ما يُذكر' in bodies[0] and 'Nothing to report' in bodies[0] and len(marks) == 1 and 'true' in marks[0], 'a trial copy of a quiet day is sent and says so')
quiet(None); ok(not sent and len(marks) == 1 and 'true' in marks[0], 'the ordinary daily report of a quiet day stays silent')
print('%d passed, %d failed' % (passed, failed)); sys.exit(1 if failed else 0)
