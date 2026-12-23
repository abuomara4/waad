#!/usr/bin/env python3
"""Alerts that reach the Waad team (0343), run by .github/workflows/uptime.yml every 30 minutes — a different workflow from the
notify job, so a notify job that stopped is still noticed. Same channels as uptime.py (e-mail and/or the official WhatsApp):
  • the notify job did not run for 30 minutes (its heartbeat, public.job_beats), the backup had no good run for 7 hours;
  • a spike in browser errors (client_errors) or server errors (server_errors) in the last hour against the 7-day hourly average;
  • the project's API requests (Supabase Management API «usage.api-counts», only with SUPABASE_ACCESS_TOKEN) jumping to 3× the
    daily average — Supabase gives no free API for egress (data out), so egress itself is not measured here: see docs/ROLLBACK.md.
Each kind at most once per 6 hours (the API check once a day), remembered in the database (ops_alert_sent).
The Actions logs are public: only counts are printed; the alert itself carries counts and function names, never company data."""
import json, os, re, subprocess, sys, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
db = re.sub(r'\s', '', os.environ.get('DB', ''))
NOTIFY_LATE_MIN, BACKUP_LATE_MIN, EVERY_MIN = 30, 7 * 60, 6 * 60

def due(h, kind, every=EVERY_MIN):
    a = (h.get('sent') or {}).get(kind)
    return a is None or a >= every

def spike(x, floor, users=0):
    x = x or {}
    h1, avg = int(x.get('h1') or 0), float(x.get('avg') or 0)
    return h1 >= floor and h1 >= 3 * max(avg, 1.0) and int(x.get('users') or 0) >= users

def decide(h):
    """The alerts due now: [(kind, subject, body)]. Pure: tested by health_alerts_test.py."""
    out, b = [], h.get('beats') or {}
    n = b.get('notify')
    if n and (n.get('age_min') or 0) > NOTIFY_LATE_MIN and due(h, 'job_notify'):
        out.append(('job_notify', 'وعد: مهمة الإشعارات متوقفة', 'لم تعمل مهمة الإشعارات (البريد، التقارير، Webhooks، إعادة إرسال زاتكا) منذ %d دقيقة.\n'
                    'افتح GitHub ← Actions ← notify new requests وشغّلها يدويا، وتأكد أن الجداول الزمنية غير معطلة.' % n['age_min']))
    k = b.get('backup')
    if k:
        ok_age = k.get('ok_age_min')
        if (ok_age is None or ok_age > BACKUP_LATE_MIN) and due(h, 'job_backup'):
            out.append(('job_backup', 'وعد: لا نسخة احتياطية ناجحة', ('آخر نسخة احتياطية ناجحة قبل %d ساعة.' % (ok_age // 60) if ok_age is not None else 'لا توجد نسخة احتياطية ناجحة بعد.')
                        + '\nافتح GitHub ← Actions ← backup every 6 hours وراجع آخر تشغيل.'))
    ce = h.get('ce') or {}
    if spike(ce, 20, 3) and due(h, 'client_errors'):
        out.append(('client_errors', 'وعد: ارتفاع أخطاء المتصفح', 'أخطاء المتصفح في آخر ساعة: %d (المعدل %s في الساعة)، عند %d مستخدمين في %d منشآت.\nالتفاصيل: لوحة الإدارة ← أخطاء النظام.'
                    % (int(ce.get('h1') or 0), ce.get('avg') or 0, int(ce.get('users') or 0), int(ce.get('cos') or 0))))
    se = h.get('se') or {}
    if spike(se, 10) and due(h, 'server_errors'):
        top = '\n'.join('• %s %s × %d' % (t.get('fn', '?'), t.get('code', '?'), int(t.get('n') or 0)) for t in (se.get('top') or [])[:5])
        out.append(('server_errors', 'وعد: ارتفاع أخطاء الخادم', 'أخطاء الخادم في آخر ساعة: %d (المعدل %s في الساعة).\n%s\nالتفاصيل: لوحة الإدارة ← أخطاء النظام ← أخطاء الخادم.'
                    % (int(se.get('h1') or 0), se.get('avg') or 0, top)))
    return out

def usage_jump(rows):
    """API requests: the last seventh of the series against the rest (the series is 7 days). (last, usual) or None. Pure."""
    vals = []
    for r in rows or []:
        if isinstance(r, dict):
            vals.append(sum(v for k, v in r.items() if k.startswith('total_') and isinstance(v, (int, float))))
    if len(vals) < 7: return None
    k = len(vals) // 7
    last, rest = sum(vals[-k:]), vals[:-k]
    usual = sum(rest) / len(rest) * k if rest else 0
    return (int(last), int(usual)) if last >= 100000 and last > 3 * max(usual, 1) else None

def psql(q):
    # never check=True: its error would print the command, the database address and password with it, in the public log
    try:
        r = subprocess.run(['psql', '-X', '-At', '-v', 'ON_ERROR_STOP=1', '-d', db, '-c', q], capture_output=True, text=True, timeout=60)
    except subprocess.TimeoutExpired:
        raise RuntimeError('database call timed out') from None
    if r.returncode != 0: raise RuntimeError('database call failed (%d)' % r.returncode)
    return r.stdout.strip()

def send(subject, body):
    sys.path.insert(0, HERE); sys.path.insert(0, os.path.join(ROOT, 'tools'))
    import mailer, wa_cloud
    from email.mime.text import MIMEText
    sent, to = False, os.environ.get('NOTIFY_EMAIL_TO', '').strip()
    if mailer.ready() and to:
        try:
            m = MIMEText(body, 'plain', 'utf-8'); m['Subject'] = subject; m['To'] = to; sent = mailer.send(m)
        except Exception as e: print('::warning::e-mail not sent:', type(e).__name__)
    try: sent = wa_cloud.send(subject + ' — ' + body) or sent
    except Exception as e: print('::warning::WhatsApp not sent:', type(e).__name__)
    return sent

def api_rows():
    tok = os.environ.get('SUPABASE_ACCESS_TOKEN', '').strip()
    m = re.search(r'postgres\.([a-z0-9]{20})|db\.([a-z0-9]{20})\.supabase', db)
    if not tok or not m: return None
    ref = m.group(1) or m.group(2)
    req = urllib.request.Request('https://api.supabase.com/v1/projects/%s/analytics/endpoints/usage.api-counts?interval=7day' % ref,
                                 headers={'Authorization': 'Bearer ' + tok, 'User-Agent': 'waad-health'})
    with urllib.request.urlopen(req, timeout=30) as r:
        j = json.loads(r.read().decode('utf-8'))
    return j.get('result') if isinstance(j, dict) else None

def main():
    if not db.startswith(('postgres://', 'postgresql://')):
        print('health: no database secret, skipped'); return 0
    try: h = json.loads(psql('select public.ops_health()::text') or '{}')
    except Exception as e:
        print('::error::health figures not read:', e); return 1
    alerts = decide(h)
    try:
        rows = api_rows()
        j = usage_jump(rows) if rows is not None and due(h, 'api_usage', 24 * 60) else None
        if j: alerts.append(('api_usage', 'وعد: قفزة في طلبات الخادم', 'طلبات واجهة Supabase في آخر يوم: %d، والمعتاد نحو %d.\nقد يرفع هذا نقل البيانات (egress) فوق حد الخطة. راجع Supabase ← Usage.' % j))
        print('api usage: %s' % ('checked' if rows is not None else 'not checked (no token)'))
    except Exception as e:
        print('::warning::api usage not read:', type(e).__name__)
    n = 0
    for kind, subject, body in alerts:
        if send(subject, body):
            n += 1
            try: psql("select public.ops_alert_sent('%s')" % kind)
            except Exception as e: print('::warning::alert not remembered:', e)
    print('health: %d alerts due, %d sent' % (len(alerts), n))
    return 0

if __name__ == '__main__':
    sys.exit(main())
