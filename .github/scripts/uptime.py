#!/usr/bin/env python3
"""Uptime check (every 10 minutes, from notify.yml): the website, the system, the admin site, Supabase's API and the database.
Tells the Waad team (e-mail and/or WhatsApp) when something goes down, again every hour while it stays down, and when it is back.
State between runs lives in .uptime/state.json (kept by actions/cache). The Actions logs are public: only counts are printed."""
import json, os, re, smtplib, subprocess, time, urllib.request
from email.mime.text import MIMEText

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SITE = 'https://abuomara4.github.io/waad/site/'
src = open(os.path.join(ROOT, 'app/src/core.js'), encoding='utf-8').read()
SB_URL, SB_KEY = re.search(r"url: '([^']+)', key: '([^']+)'", src).groups()
CHECKS = [('الموقع التسويقي', SITE, None), ('النظام', SITE + 'app/', None), ('لوحة الإدارة', SITE + 'admin/', None),
          ('خادم البيانات (Supabase)', SB_URL + '/auth/v1/health', SB_KEY)]
db = re.sub(r'\s', '', os.environ.get('DB', ''))
USER, PW = os.environ.get('NOTIFY_GMAIL_USER', '').strip(), re.sub(r'\s', '', os.environ.get('NOTIFY_GMAIL_APP_PASSWORD', ''))
TO = os.environ.get('NOTIFY_EMAIL_TO', '').strip()
WA_PHONE, WA_KEY = re.sub(r'[^\d+]', '', os.environ.get('CALLMEBOT_PHONE', '')), os.environ.get('CALLMEBOT_APIKEY', '').strip()
STATE = os.path.join(ROOT, '.uptime/state.json')

def http_ok(url, key):
    for attempt in range(3):   # a single slow answer is not an outage
        try:
            req = urllib.request.Request(url, headers={'User-Agent': 'waad-uptime', **({'apikey': key} if key else {})})
            with urllib.request.urlopen(req, timeout=20) as r:
                if 200 <= r.status < 400: return True
        except Exception:
            pass
        time.sleep(5)
    return False

def db_ok():
    if not db.startswith(('postgres://', 'postgresql://')): return True   # no secret: nothing to check
    for attempt in range(2):
        try:
            if subprocess.run(['psql', '-X', '-At', '-d', db, '-c', 'select 1'], capture_output=True, text=True, timeout=30).stdout.strip() == '1': return True
        except Exception:
            pass
        time.sleep(5)
    return False

def notify(subject, body):
    sent = False
    if USER and PW and TO:
        try:
            msg = MIMEText(body, 'plain', 'utf-8'); msg['Subject'] = subject; msg['From'] = 'وعد <%s>' % USER; msg['To'] = TO
            with smtplib.SMTP_SSL('smtp.gmail.com', 465, timeout=30) as s: s.login(USER, PW); s.send_message(msg)
            sent = True
        except Exception as e:
            print('::warning::e-mail not sent:', type(e).__name__)
    import wa_cloud
    sent = wa_cloud.send(subject + ' — ' + body) or sent
    tok, chat = os.environ.get('TELEGRAM_BOT_TOKEN', '').strip(), os.environ.get('TELEGRAM_CHAT_ID', '').strip()
    if tok and chat:
        try:
            data = urllib.parse.urlencode({'chat_id': chat, 'text': subject + '\n' + body}).encode()
            with urllib.request.urlopen('https://api.telegram.org/bot%s/sendMessage' % tok, data=data, timeout=30) as r: sent = sent or r.status == 200
        except Exception as e:
            print('::warning::Telegram not sent:', type(e).__name__)
    if WA_PHONE and WA_KEY:
        try:
            q = urllib.parse.urlencode({'phone': WA_PHONE, 'text': subject + '\n' + body, 'apikey': WA_KEY})
            with urllib.request.urlopen('https://api.callmebot.com/whatsapp.php?' + q, timeout=30) as r: sent = sent or r.status == 200
        except Exception as e:
            print('::warning::WhatsApp not sent:', type(e).__name__)
    return sent

import urllib.parse
down = [name for name, url, key in CHECKS if not http_ok(url, key)]
dbok = db_ok()
if not dbok: down.append('قاعدة البيانات')
try: st = json.load(open(STATE))
except Exception: st = {}
# the public status page's history (0202): which services were down in this run; kept and sent later if the database is down
codes = [c for (name, _, _), c in zip(CHECKS, ['site', 'app', 'admin', 'api']) if name in down] + ([] if dbok else ['db'])
pend = (st.get('pending') or [])[-300:] + [[time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()), codes]]
if dbok and db.startswith(('postgres://', 'postgresql://')):
    sql = ''.join("select public.uptime_record('%s'::timestamptz, array[%s]::text[]);" % (t, ','.join("'%s'" % c for c in cs if c in ('site', 'app', 'admin', 'api', 'db'))) for t, cs in pend)
    try:
        ok_rec = subprocess.run(['psql', '-X', '-q', '-d', db, '-v', 'ON_ERROR_STOP=1', '-c', sql], capture_output=True, text=True, timeout=60).returncode == 0
    except Exception:
        ok_rec = False
    pend = [] if ok_rec else pend
now, prev = time.time(), st.get('down', [])
if down:
    if sorted(down) != sorted(prev) or now - st.get('alerted', 0) >= 3600:
        if notify('وعد: تنبيه توقف — ' + '، '.join(down),
                  'توقف أو لا يستجيب:\n' + '\n'.join('• ' + d for d in down) + '\n\nفُحص ثلاث مرات خلال دقيقة. سيصلك تنبيه كل ساعة ما دام متوقفا، ورسالة عند عودته.\n' + SITE):
            st['alerted'] = now
    st.setdefault('since', now)
elif prev:
    mins = int((now - st.get('since', now)) / 60)
    notify('وعد: عاد كل شيء للعمل', 'عاد للعمل: ' + '، '.join(prev) + '\nمدة التوقف التقريبية: %d دقيقة.' % mins)
    st = {}
# the file store (0198) near its plan limit: one alert a day (the percentage only); before then, move to Supabase's paid plan
FILE_T = ['agreement_files', 'archive_docs', 'candidate_files', 'company_document_files', 'contract_files', 'custody_files', 'document_files', 'project_docs', 'purchase_bill_files', 'request_attachments', 'supplier_inbox_files', 'travel_files', 'vehicle_files', 'mail_applications']
if db.startswith(('postgres://', 'postgresql://')) and now - st.get('files_at', 0) >= 86400:
    try:
        q = ("select round(100.0 * (select coalesce(sum(x), 0) from (" + " union all ".join("select coalesce(sum(size), 0) x from public.%s where path is not null" % t for t in FILE_T)
             + ") s) / (storage_limit_mb * 1048576.0)) from public.platform_settings limit 1")
        fp = int(subprocess.run(['psql', '-X', '-At', '-d', db, '-c', q], capture_output=True, text=True, timeout=60).stdout.strip())
        if fp >= 80 and notify('وعد: مخزن الملفات %d%%' % fp, 'اقترب مخزن الملفات من حد الخطة. انتقل إلى خطة Supabase المدفوعة أو راجع «أرقام النظام» في لوحة الإدارة.'): st['files_at'] = now
    except Exception:
        print('::warning::file store check skipped')
# the database near its plan limit: one alert a day (the percentage only)
if db.startswith(('postgres://', 'postgresql://')) and now - st.get('storage_at', 0) >= 86400:
    try:
        pct = int(subprocess.run(['psql', '-X', '-At', '-d', db, '-c', "select round(100.0 * pg_database_size(current_database()) / (db_limit_mb * 1048576.0)) from public.platform_settings limit 1"], capture_output=True, text=True, timeout=30).stdout.strip())
        if pct >= 80 and notify('وعد: مساحة قاعدة البيانات %d%%' % pct, 'اقتربت قاعدة البيانات من حد الخطة. راجع «أرقام النظام» في لوحة الإدارة.'): st['storage_at'] = now
    except Exception:
        print('::warning::storage check skipped')
st['down'] = down
st['pending'] = pend if db.startswith(('postgres://', 'postgresql://')) else []
os.makedirs(os.path.dirname(STATE), exist_ok=True); json.dump(st, open(STATE, 'w'))
print('uptime: %d of %d down' % (len(down), len(CHECKS) + 1))
