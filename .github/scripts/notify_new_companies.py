"""Run by .github/workflows/notify.yml every 10 minutes:
 1. tell the Waad team about companies waiting for approval (status 'pending', not yet notified);
 2. remind each customer by e-mail 3 days before its trial or subscription ends (once per end date);
 3. tell the team about new support requests; 4. e-mail the team's reply to the customer who asked;
 5. send the welcome e-mail once a company is accepted;
 6. on the 1st–3rd of each month, e-mail each owner a summary of last month (once; they can switch it off in settings);
 7. a company that ended and was not renewed: e-mail its owner 30 and 7 days before the deletion decision (day 60);
 8. the Waad team exported a company's data at its owner's request: e-mail the owner at once;
 9. notifications on users' devices (Web Push): approvals waiting, decisions, signatures, mentions, payslips.
10. approvers reminded of late requests; companies' webhooks delivered (signed); scheduled custom reports (a link only).
Channels (each optional, set as repository secrets):
  e-mail   : MAIL_SMTP_HOST/PORT/USER/PASSWORD + MAIL_FROM (any provider, mailer.py), or the older NOTIFY_GMAIL_USER +
             NOTIFY_GMAIL_APP_PASSWORD (a Google «App password»); team mail goes to NOTIFY_EMAIL_TO or to the sender
  WhatsApp (official, Meta Cloud API): WA_TOKEN + WA_PHONE_ID + WA_TO (+ WA_TEMPLATE) — see wa_cloud.py; team notices only, and they carry
             only the count and the admin-site link (no names, e-mails, phones or ticket text: owner's decision «official WhatsApp only»,
             review 2026-12-15; CallMeBot and Telegram were removed)
Something is marked as done only after it was delivered; with no channel set nothing is marked."""
import datetime, hashlib, hmac, json, os, re, smtplib, subprocess, sys, time, urllib.error, urllib.parse, urllib.request
from email.mime.text import MIMEText
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import webhook_send

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'tools'))
import siteconf   # config/site.json: the website, system and admin addresses and the public contact details
SC = siteconf.load()
ADMIN, SITE, APP = SC['admin_url'], SC['site_url'], SC['app_url']
TEST = os.environ.get('NOTIFY_TEST') == 'true'   # «Run workflow» with test = true: one test message to the team, nothing read or marked
db = re.sub(r'\s', '', os.environ.get('DB', ''))
if not TEST and not db.startswith(('postgres://', 'postgresql://')):
    print('::error::SUPABASE_DB_URL is missing or not a connection URI'); sys.exit(1)
import mailer   # the SMTP server and sender: repository secrets MAIL_* (or the older NOTIFY_GMAIL_*), see mailer.py
USER = mailer.SENDER

FAILED = []
def part_failed(name, e): FAILED.append(name); print('::warning::%s failed: %s' % (name, type(e).__name__))

def psql(q):
    return subprocess.run(['psql', '-X', '-q', '-At', '-v', 'ON_ERROR_STOP=1', '-d', db, '-c', q], check=True, capture_output=True, text=True).stdout.strip()

def mail(to, subject, body, html=None, files=(), s=None, pics=()):
    # pics: [(content id, 'png', bytes)] shown inside the e-mail as src="cid:…" (a company's logo is data in Waad, not a web address)
    # s: a company's own mailbox (0332, company_mail_out); None = Waad's sender
    if not to or not (s or mailer.ready()): return False
    try:
        from email.mime.multipart import MIMEMultipart
        if html:   # the designed e-mail, with the plain text kept for mail apps that show no HTML
            msg = MIMEMultipart('alternative'); msg.attach(MIMEText(body, 'plain', 'utf-8')); msg.attach(MIMEText(html, 'html', 'utf-8'))
            if pics:
                from email.mime.image import MIMEImage
                rel = MIMEMultipart('related'); rel.attach(msg); msg = rel
                for pid, kind, data in pics:
                    im = MIMEImage(data, _subtype=kind); im.add_header('Content-ID', '<%s>' % pid); im.add_header('Content-Disposition', 'inline', filename='%s.%s' % (pid, kind)); msg.attach(im)
        else: msg = MIMEText(body, 'plain', 'utf-8')
        if files:   # PDF attachments: [(file name, bytes)]
            from email.mime.application import MIMEApplication
            outer = MIMEMultipart('mixed'); outer.attach(msg); msg = outer
            for fn, data in files:
                part = MIMEApplication(data, _subtype='pdf'); part.add_header('Content-Disposition', 'attachment', filename=('utf-8', '', fn)); msg.attach(part)
        msg['Subject'] = subject; msg['To'] = to
        if s: return mailer.send(msg, s)
        return mailer.send(msg)
    except Exception as e:
        if s: raise   # the company's mailbox: the caller records why and falls back to Waad's sender
        print('::warning::e-mail not sent:', type(e).__name__); return False

CO_BOX = {}
def co_box(cid):
    # 0339: the company's own tested mailbox (0332, company_mail_out), read once per run; None = Waad's sender
    if not cid: return None
    if cid not in CO_BOX:
        try: CO_BOX[cid] = json.loads(psql("select coalesce(public.company_mail_sender('%s')::text, 'null')" % cid) or 'null')
        except Exception as e: print('::warning::company mailbox not read:', type(e).__name__); CO_BOX[cid] = None
        if CO_BOX[cid]: CO_BOX[cid].setdefault('reply_to', '')
    return CO_BOX[cid]

def mail_co(cid, to, subject, body, html=None, files=(), pics=()):
    # 0339: internal e-mails (reports to the owner and his managers) leave from the company's own mailbox when it has a tested one
    # (owner 2026-12-20); if that mailbox fails the e-mail still goes, from Waad's sender, and the mailbox is marked for a new test
    cs = co_box(cid)
    if cs:
        try:
            if mail(to, subject, body, html, files, s=cs, pics=pics):
                psql("select public.company_mail_mark('%s', 'ok', true)" % cid); return True
        except Exception as e:
            print('::warning::company mailbox failed, sent from Waad instead:', type(e).__name__); psql("select public.company_mail_mark('%s', 'error')" % cid); CO_BOX[cid] = None
    return mail(to, subject, body, html, files, pics=pics)

CO_LOGO = {}
def co_logo(cid):
    """the company's own logo (companies.logo, a data address of a PNG, JPEG or WebP up to 200 KB), read once per run; '' when it has none"""
    if not cid: return ''
    if cid not in CO_LOGO:
        try: v = psql("select coalesce(logo, '') from public.companies where id = '%s'" % cid) or ''
        except Exception as e: print('::warning::company logo not read:', type(e).__name__); v = ''
        CO_LOGO[cid] = v.strip() if re.match(r'^data:image/(png|jpeg|webp);base64,[A-Za-z0-9+/=]+$', v.strip()) else ''
    return CO_LOGO[cid]
def logo_pic(logo):   # the same logo as a picture inside the e-mail (mail apps show no data addresses, and some no WebP: the initial stands in)
    m = re.match(r'^data:image/(png|jpeg);base64,(.+)$', logo or '')
    if not m: return []
    import base64
    try: return [('cologo', m.group(1), base64.b64decode(m.group(2)))]
    except Exception: return []

import report_pdf   # the weekly dashboard report (PDF)
import wa_cloud   # official WhatsApp (Meta Cloud API) — .github/scripts/wa_cloud.py
# ---------- 1. new requests → the Waad team ----------
def team():
    rows = [{'company_id': None, 'name': 'رسالة تجربة من وعد', 'email': 'test@example.com', 'at': 'الآن'}] if TEST else json.loads(psql("""select coalesce(json_agg(x), '[]') from (
      select s.company_id, c.name, to_char(c.created_at at time zone 'Asia/Riyadh', 'YYYY-MM-DD HH24:MI') as at,
             (select u.email from public.members m join auth.users u on u.id = m.user_id where m.company_id = c.id and m.role = 'owner' limit 1) as email,
             c.owner_phone as phone, c.city, c.size_band as size
        from public.company_subscriptions s join public.companies c on c.id = s.company_id
       where s.status = 'pending' and s.notified_at is null order by c.created_at limit 20) x"""))
    if not rows:
        print('no new requests'); return
    lines = ['• %s — %s — %s' % (r['name'], ' · '.join(x for x in (r['email'], r.get('phone'), r.get('city'), r.get('size') and r['size'] + ' موظف') if x) or '—', r['at']) for r in rows]
    title = 'وعد: ' + ar_n(len(rows), 'طلب تجربة جديد', 'طلبا تجربة جديدان', 'طلبات تجربة جديدة', 'طلب تجربة جديدا')
    body = title + ' — للقبول افتح لوحة الإدارة ← المنشآت: ' + ADMIN   # WhatsApp: the count and the link only, never names, e-mails or phones
    mtext, mhtml = letter(title.replace('وعد: ', ''), ['وصلت طلبات جديدة لتجربة وعد، وتنتظر القبول من لوحة الإدارة:'], box=('', [l.lstrip('• ') for l in lines]), tone='info',
                          btn=(ADMIN, 'افتح لوحة الإدارة'), team=True)
    sent = [n for n, ok in (('email', mail(os.environ.get('NOTIFY_EMAIL_TO', '').strip() or USER, title, mtext, mhtml)), ('whatsapp-official', wa_cloud.send(body))) if ok]
    if TEST:
        print('test message sent by %s' % (' + '.join(sent) or 'nothing — check the secrets')); sys.exit(0 if sent else 1)
    if not sent:
        print('::warning::%d new request(s) but no notification channel worked — set the secrets (see this file)' % len(rows)); return
    psql('update public.company_subscriptions set notified_at = now() where company_id in (%s)' % ','.join("'%s'" % r['company_id'] for r in rows))
    print('notified %d request(s) by %s' % (len(rows), ' + '.join(sent)))

# 0351: companies in grace, read-only or closed, sent to the team when the list changes (never daily for the same list)
def follow_up():
    d = json.loads(psql('select public.platform_follow_due()') or '{}'); rows = d.get('rows') or []
    if not rows:
        print('follow-up list: unchanged'); return
    K = {'trial': 'انتهت التجربة', 'sub': 'انتهى الاشتراك', 'inst': 'قسط متأخر'}
    line = lambda r: '%s — %s منذ %s%s' % (r['name'], K[r['kind']], r['since'], ' — المهلة حتى %s' % r['grace_until'] if r['phase'] == 'grace' else ' — للقراءة فقط' if r['phase'] == 'readonly' else ' — مقفلة')
    title = ar_n(len(rows), 'منشأة تحتاج متابعتك', 'منشأتان تحتاجان متابعتك', 'منشآت تحتاج متابعتك', 'منشأة تحتاج متابعتك')
    mtext, mhtml = letter(title, ['تأخر قسطها أو انتهت مدتها ولم تُجدَّد:'], box=('', [line(r) for r in rows[:40]]), tone='warn', btn=(ADMIN, 'افتح لوحة الإدارة'), team=True)
    if not mail(os.environ.get('NOTIFY_EMAIL_TO', '').strip() or USER, 'وعد: ' + title, mtext, mhtml):
        print('::warning::follow-up list of %d not sent' % len(rows)); return
    psql("update public.platform_settings set follow_sig = '%s' where id" % re.sub(r'[^0-9a-f]', '', d['sig'])); print('follow-up list: %d' % len(rows))

# a subsidiary that started by itself within the number agreed for its group (0350): the team is told, nothing to approve
def group_started():
    rows = json.loads(psql("""select coalesce(json_agg(x), '[]') from (
      select s.company_id, c.name, g.name as grp, public.group_covered(g.id) as n, g.max_companies as mx
        from public.company_subscriptions s join public.companies c on c.id = s.company_id join public.company_groups g on g.id = c.group_id
       where s.sub_of is not null and s.notified_at is null order by c.created_at limit 20) x"""))
    if not rows:
        print('no new subsidiaries'); return
    title = ar_n(len(rows), 'شركة فرعية جديدة بدأت ضمن اشتراك مجموعتها', 'شركتان فرعيتان جديدتان بدأتا ضمن اشتراك مجموعتهما', 'شركات فرعية جديدة بدأت ضمن اشتراك مجموعاتها', 'شركة فرعية جديدة بدأت ضمن اشتراك مجموعتها')
    mtext, mhtml = letter(title, ['بدأت تلقائيا لأنها ضمن العدد المتفق عليه في العقد، ولا تحتاج قبولك. تقدر توقفها أو تفصلها من لوحة الإدارة:'],
                          box=('', ['%s — مجموعة %s — %s من %s' % (r['name'], r['grp'], r['n'], r['mx'] or '—') for r in rows]), tone='info', btn=(ADMIN, 'افتح لوحة الإدارة'), team=True)
    if not mail(os.environ.get('NOTIFY_EMAIL_TO', '').strip() or USER, 'وعد: ' + title, mtext, mhtml):
        print('::warning::%d new subsidiaries but the e-mail did not go out' % len(rows)); return
    psql('update public.company_subscriptions set notified_at = now() where company_id in (%s)' % ','.join("'%s'" % r['company_id'] for r in rows))
    print('told of %d new subsidiaries' % len(rows))

# ---------- 2. 3 days before the end → the customer ----------
def remind():
    rows = json.loads(psql("""select coalesce(json_agg(x), '[]') from (
      select s.company_id, c.name, s.status, s.bill_mode is not distinct from 'instalments' and s.sub_ends < s.contract_end as inst, case when s.status = 'trial' then public.trial_live_until(s.trial_ends, s.payroll_proven_on) else s.sub_ends end as ends,
             (case when s.status = 'trial' then public.trial_live_until(s.trial_ends, s.payroll_proven_on) else s.sub_ends end) - (now() at time zone 'Asia/Riyadh')::date as days,
             (select u.email from public.members m join auth.users u on u.id = m.user_id where m.company_id = c.id and m.role = 'owner' limit 1) as email
        from public.company_subscriptions s join public.companies c on c.id = s.company_id
       where s.status in ('trial','active')
         and not (s.status = 'active' and public.sub_yearly(s.company_id) and not (s.bill_mode is not distinct from 'instalments' and s.sub_ends < s.contract_end))   -- 0292: yearly = renew_notices(); 0351: a monthly instalment is reminded here
         and (case when s.status = 'trial' then public.trial_live_until(s.trial_ends, s.payroll_proven_on) else s.sub_ends end) between (now() at time zone 'Asia/Riyadh')::date and (now() at time zone 'Asia/Riyadh')::date + 3
         and s.reminded_end is distinct from (case when s.status = 'trial' then public.trial_live_until(s.trial_ends, s.payroll_proven_on) else s.sub_ends end)
       limit 50) x"""))
    if not rows:
        print('no reminders due'); return
    phone, cmail = contact()
    reach = 'واتساب أو اتصال: %s · %s\n%scontact.html' % (phone, cmail, SITE)
    done = []
    for r in rows:
        if not r.get('email'): continue
        if r.get('inst'):   # a yearly contract paid monthly: the instalment is due, the subscription is not ending
            subject = 'قسط اشتراككم في وعد يستحق في %s' % r['ends']
            body, html = letter(subject, ['السلام عليكم ورحمة الله،', 'نودّ تذكيركم بأن القسط الشهري القادم من اشتراك «%s» السنوي يستحق في %s.' % (r['name'], r['ends'])],
                box=('إذا تأخر السداد', ['تبدأ مهلة بكامل الصلاحيات، ثم يصبح النظام للقراءة فقط حتى سداد القسط.']), facts=[('المنشأة', r['name']), ('تاريخ الاستحقاق', r['ends'])], tone='info',
                btn=(APP + '#/settings?tab=sub', 'الأقساط في النظام'), btn2=('https://wa.me/966%s' % phone[1:], 'راسلنا واتساب'),
                en=('Your Waad instalment is due on %s' % r['ends'], ['The next monthly instalment of the yearly subscription for «%s» is due on %s.' % (r['name'], r['ends'])], 'Open Waad'))
            if mail(r['email'], subject, body, html):
                psql("update public.company_subscriptions set reminded_end = '%s' where company_id = '%s'" % (r['ends'], r['company_id'])); done.append(r['name'])
            continue
        trial, when = r['status'] == 'trial', ('اليوم' if r['days'] == 0 else 'بكرة' if r['days'] == 1 else 'بعد يومين' if r['days'] == 2 else 'بعد %d أيام' % r['days'])
        what, what_en = ('تجربتك المجانية', 'free trial') if trial else ('اشتراكك', 'subscription')
        subject = '%s في وعد تنتهي %s' % (what, when)
        body, html = letter(subject, ['السلام عليكم ورحمة الله،', 'نودّ تذكيرك بأن %s لمنشأة «%s» تنتهي %s، بتاريخ %s.' % (what, r['name'], when, r['ends'])],
            box=('حتى يستمر عملكم دون انقطاع', ['راسلنا قبل هذا التاريخ، ونساعدك في اختيار الباقة المناسبة لعدد موظفيك.' if trial else 'راسلنا قبل هذا التاريخ لتجديد الاشتراك.',
                 'بياناتكم محفوظة كما هي، ولا يُحذف شيء بانتهاء المدة.']), facts=[('المنشأة', r['name']), ('تاريخ الانتهاء', r['ends'])], tone='warn',
            btn=('https://wa.me/966%s' % phone[1:], 'راسلنا واتساب'), btn2=(SITE + 'pricing.html', 'الباقات والأسعار'),
            en=('Your Waad %s ends on %s' % (what_en, r['ends']), ['A quick reminder that the %s for «%s» ends on %s. %s, just get in touch before then. Your data stays exactly as it is.' % (what_en, r['name'], r['ends'], 'To choose a plan' if trial else 'To renew')], 'Message us on WhatsApp'))
        if mail(r['email'], subject, body, html):
            psql("update public.company_subscriptions set reminded_end = '%s' where company_id = '%s'" % (r['ends'], r['company_id'])); done.append(r['name'])
    print('reminded %d of %d' % (len(done), len(rows)) if done else '::warning::%d reminder(s) due but none sent — check the e-mail secrets' % len(rows))

# ---------- 7. a company that ended and was not renewed: 30 and 7 days before the deletion decision (0101) ----------
def purge_notices():
    rows = json.loads(psql("select coalesce(json_agg(x), '[]') from (select * from public.purge_notices_due()) x"))
    if not rows:
        print('purge notices: none due'); return
    phone, cmail = contact()
    n = 0
    for r in rows:
        if not r.get('email'): continue
        last = r['stage'] == 2
        subject = '%sبيانات «%s» تُحذف في %s' % ('تنبيه أخير: ' if last else 'تنبيه: ', r['name'], r['purge_on'])
        body, html = letter(subject, ['السلام عليكم ورحمة الله،', 'انتهى اشتراك «%s» في وعد بتاريخ %s ولم يُجدَّد. بياناتكم ما زالت محفوظة كاملة، لكنها ستُحذف نهائيا من خوادمنا في %s.' % (r['name'], r['ended_on'], r['purge_on']),
                 'نرسل لك هذا التنبيه حتى لا يفوتك شيء.'],
            box=('قبل هذا التاريخ تستطيع', ['تجديد الاشتراك، فيعود كل شيء كما كان.', 'أو الدخول بحساب المالك وتنزيل نسخة كاملة من بياناتك (Excel وJSON) من «إعدادات المنشأة».']), tone='danger',
            after=['تذكير مهم: حفظ السجلات المحاسبية والفواتير للمدة النظامية مسؤولية المنشأة، فنوصيك بتنزيل نسختك قبل الحذف.'],
            facts=[('انتهى الاشتراك', r['ended_on']), ('تاريخ الحذف النهائي', r['purge_on'])], btn=(APP, 'ادخل ونزّل نسختك'), btn2=('https://wa.me/966%s' % phone[1:], 'جدّد الاشتراك'),
            en=('Your company data will be deleted on %s' % r['purge_on'], ['The subscription for «%s» ended on %s and was not renewed. Everything is still kept, but it will be permanently deleted on %s.' % (r['name'], r['ended_on'], r['purge_on']),
                'Before then you can renew, or sign in as the owner and download a full copy from the company settings.'], 'Sign in'))
        if mail(r['email'], subject, body, html):
            psql("select public.purge_notice_sent('%s', %d, '%s')" % (r['company_id'], int(r['stage']), r['purge_on'])); n += 1
    print('purge notices: sent %d of %d' % (n, len(rows)) if n else '::warning::%d purge notice(s) due but none sent — check the e-mail secrets' % len(rows))

# ---------- 7b. a VAT / zakat / withholding filing is due within 10 days → remind the owner once (0211) ----------
def filing_reminders():
    rows = json.loads(psql("select coalesce(json_agg(x), '[]') from public.filing_reminders_due() x"))
    if not rows:
        print('filing reminders: none due'); return
    what = {'vat': ('إقرار ضريبة القيمة المضافة وسدادها', 'the VAT return and payment'), 'zakat': ('إقرار الزكاة وسدادها', 'the zakat return and payment'),
            'wht': ('توريد ضريبة الاستقطاع', 'paying the withholding tax'), 'deposit': ('إيداع القوائم المالية', 'depositing the financial statements')}
    n = 0
    for r in rows:
        if not r.get('email'):
            psql("select public.filing_reminder_sent('%s', '%s', '%s')" % (r['company_id'], r['kind'], r['due'])); continue
        ar, en = what[r['kind']]
        subject = 'تذكير: آخر موعد لـ%s %s' % (ar, r['due'])
        if r['kind'] == 'deposit':   # 0380: the statements go to the Saudi Business Center, not to ZATCA (Companies Law art. 17/2, its regulation art. 5)
            body, html = letter('موعد قريب: ' + ar, ['السلام عليكم ورحمة الله،', 'آخر موعد لإيداع القوائم المالية لمنشأة «%s» هو %s، بعد %d أيام.' % (r['name'], r['due'], int(r['days'])),
                'القوائم جاهزة في وعد، وتودعها أنت لدى المركز السعودي للأعمال عبر برنامج الإيداع الإلكتروني.'],
                facts=[('المنشأة', r['name']), ('آخر موعد', r['due'])], btn=(APP + '#/fs', 'افتح القوائم المالية'),
                en=('Due soon: ' + en, ['The last day to deposit the financial statements of «%s» is %s, in %d days. The statements are ready in Waad; you deposit them with the Saudi Business Center.' % (r['name'], r['due'], int(r['days']))], 'Open it'))
            if mail(r['email'], subject, body, html):
                psql("select public.filing_reminder_sent('%s', '%s', '%s')" % (r['company_id'], r['kind'], r['due'])); n += 1
            continue
        body, html = letter('موعد قريب: ' + ar, ['السلام عليكم ورحمة الله،', 'آخر موعد لـ%s لمنشأة «%s» هو %s، بعد %d أيام.' % (ar, r['name'], r['due'], int(r['days'])),
            'وعد جهّز الأرقام في «محاسبك في وعد»، وتقدّمه أنت في بوابة هيئة الزكاة والضريبة والجمارك.'],
            facts=[('المنشأة', r['name']), ('آخر موعد', r['due'])], btn=(APP + '#/mybooks', 'افتح محاسبك في وعد'),
            en=('Due soon: ' + en, ['The deadline for %s for «%s» is %s, in %d days. Waad has the figures ready in «Your accountant in Waad»; you file on ZATCA\'s portal.' % (en, r['name'], r['due'], int(r['days']))], 'Open it'))
        if mail(r['email'], subject, body, html):
            psql("select public.filing_reminder_sent('%s', '%s', '%s')" % (r['company_id'], r['kind'], r['due'])); n += 1
    print('filing reminders: sent %d of %d' % (n, len(rows)) if n else '::warning::%d filing reminder(s) due but none sent — check the e-mail secrets' % len(rows))

# ---------- 8. the Waad team exported a company's data at its owner's request → tell the owner at once (0102) ----------
def export_notices():
    rows = json.loads(psql("""select coalesce(json_agg(x), '[]') from (
      select l.id, l.company_name as name, to_char(l.at at time zone 'Asia/Riyadh', 'YYYY-MM-DD HH24:MI') as at,
             (select u.email from public.members m join auth.users u on u.id = m.user_id where m.company_id = l.company_ref and m.role = 'owner' limit 1) as email
        from public.company_exports_log l where l.notified_at is null order by l.at limit 50) x"""))
    if not rows:
        print('export notices: none due'); return
    phone, cmail = contact()
    n = 0
    for r in rows:
        if not r.get('email'):
            psql("update public.company_exports_log set notified_at = now() where id = '%s'" % r['id']); continue   # company already deleted: nobody to tell
        subject = 'إشعار: تصدير بيانات «%s»' % r['name']
        body, html = letter('صدّرنا نسخة من بيانات منشأتك', ['السلام عليكم ورحمة الله،', 'للأمانة نُبلغكم بكل تصدير لبياناتكم: صدّر فريق وعد نسخة كاملة من بيانات «%s» بتاريخ %s بتوقيت الرياض، بناء على طلبكم.' % (r['name'], r['at'])],
            box=('لم تطلبوا ذلك؟', ['إذا لم يطلبه أنت أو أحد المخوّلين في منشأتك، راسلنا فورا لنراجع الأمر معك.']), tone='warn',
            facts=[('المنشأة', r['name']), ('الوقت (الرياض)', r['at'])], btn=('https://wa.me/966%s' % phone[1:], 'راسلنا واتساب'),
            en=('We exported a copy of your company data', ['For your records: the Waad team exported a full copy of «%s» on %s (Riyadh time), at your request. If you did not ask for this, contact us right away.' % (r['name'], r['at'])], 'Message us on WhatsApp'))
        if mail(r['email'], subject, body, html):
            psql("update public.company_exports_log set notified_at = now() where id = '%s'" % r['id']); n += 1
    print('export notices: sent %d of %d' % (n, len(rows)) if n else '::warning::%d export notice(s) due but none sent — check the e-mail secrets' % len(rows))

# ---------- 8b. the Waad team asks to export a company's data → ask its owner, who approves inside Waad (0210) ----------
def export_requests():
    rows = json.loads(psql("""select coalesce(json_agg(x), '[]') from (
      select r.id, c.name, r.reason, to_char(r.requested_at at time zone 'Asia/Riyadh', 'YYYY-MM-DD HH24:MI') as at,
             (select u.email from public.members m join auth.users u on u.id = m.user_id where m.company_id = r.company_id and m.role = 'owner' limit 1) as email
        from public.export_requests r join public.companies c on c.id = r.company_id where r.notified_at is null and r.status = 'pending' order by r.requested_at limit 50) x"""))
    if not rows:
        print('export requests: none due'); return
    n = 0
    for r in rows:
        if not r.get('email'):
            psql("update public.export_requests set notified_at = now() where id = '%s'" % r['id']); continue
        subject = 'طلب موافقتك: تصدير بيانات «%s»' % r['name']
        body, html = letter('فريق وعد يطلب موافقتك على تصدير بياناتك', ['السلام عليكم ورحمة الله،', 'لا يصدّر فريق وعد بيانات أي منشأة إلا بموافقة مالكها. طلبنا تصدير نسخة من بيانات «%s» للسبب التالي:' % r['name'], r['reason'],
            'ادخل إلى وعد، ثم الإعدادات، ووافق أو ارفض. الموافقة تسمح بتصدير واحد خلال 48 ساعة.'],
            box=('لم تطلب شيئا منا؟', ['ارفض الطلب من الإعدادات وراسلنا لنراجع الأمر معك.']), tone='warn',
            facts=[('المنشأة', r['name']), ('وقت الطلب (الرياض)', r['at'])], btn=(APP + '#/settings?exp=1', 'افتح الطلب'),
            en=('The Waad team asks your approval to export your data', ['Waad never exports a company\'s data without its owner\'s approval. We asked to export a copy of «%s» for this reason: %s' % (r['name'], r['reason']),
                'Sign in, open settings, and approve or refuse. An approval allows one export within 48 hours. If you did not ask us for anything, refuse it and contact us.'], 'Open the request'))
        if mail(r['email'], subject, body, html):
            psql("update public.export_requests set notified_at = now() where id = '%s'" % r['id']); n += 1
    print('export requests: sent %d of %d' % (n, len(rows)) if n else '::warning::%d export request e-mail(s) due but none sent — check the e-mail secrets' % len(rows))

def owner_password_notices():
    """0217: HR / finance / admin issued the owner a temporary password at his request; the owner is told at once, so a reset
    he did not ask for is noticed (it still cannot open his account without his second step)."""
    rows = json.loads(psql("""select coalesce(json_agg(x), '[]') from (
      select q.id, c.name, q.handled_name as who, q.mfa, to_char(q.handled_at at time zone 'Asia/Riyadh', 'YYYY-MM-DD HH24:MI') as at, u.email
        from public.owner_password_requests q join public.companies c on c.id = q.company_id join auth.users u on u.id = q.user_id
       where q.status = 'done' and q.notified_at is null order by q.handled_at limit 50) x"""))
    if not rows:
        print('owner password notices: none due'); return
    n = 0
    for r in rows:
        if not r.get('email'):
            psql("update public.owner_password_requests set notified_at = now() where id = '%s'" % r['id']); continue
        subject = 'أُصدرت كلمة مرور مؤقتة لحسابك في «%s»' % r['name']
        body, html = letter('أُصدرت كلمة مرور مؤقتة لحسابك', ['السلام عليكم ورحمة الله،',
            'بناء على طلبك «نسيت كلمة المرور»، أصدر %s كلمة مرور مؤقتة لحسابك في «%s». ادخل بها%s، وسيُطلب منك تغييرها فورا.' % (r.get('who') or 'فريقك', r['name'], ' مع رمز التحقق بخطوتين من جوالك' if r.get('mfa') else '')],
            box=('لم تطلب ذلك؟', ['لا يستطيع أحد الدخول إلى حسابك بهذه الكلمة دون رمز جوالك. ادخل وغيّر كلمة المرور، وراجع سجل الوصول في وعد، وراسلنا.' if r.get('mfa') else
                'ادخل فورا من «نسيت كلمة المرور» وغيّر كلمة المرور، وراجع سجل الوصول في وعد، وراسلنا. ننصحك بتفعيل التحقق بخطوتين.']), tone='warn',
            facts=[('المنشأة', r['name']), ('أصدرها', r.get('who') or '—'), ('الوقت (الرياض)', r['at'])], btn=(APP, 'الدخول إلى وعد'),
            en=('A temporary password was issued for your account', ['At your «Forgot password» request, %s issued a temporary password for your account at «%s». Sign in with it%s; you will be asked to change it at once.' % (r.get('who') or 'your team', r['name'], ' and your two-step code' if r.get('mfa') else ''),
                'Did not ask for it? Nobody can sign in with it without your phone code. Sign in, change the password, check the access log and contact us.'], 'Sign in to Waad'))
        if mail(r['email'], subject, body, html):
            psql("update public.owner_password_requests set notified_at = now() where id = '%s'" % r['id']); n += 1
    print('owner password notices: sent %d of %d' % (n, len(rows)) if n else '::warning::%d owner password e-mail(s) due but none sent — check the e-mail secrets' % len(rows))

# ---------- 9. notifications on the users' devices (Web Push, 0106) ----------
def sqlq(x): return "'" + str(x).replace("'", "''") + "'"
def native_senders():
    """The store apps (0174): APNs for iPhone, FCM for Android. Each is None until its keys are in the secrets.
    A sender returns 'ok', 'gone' (the token no longer works: removed) or 'fail'."""
    apns = fcm = None
    if os.environ.get('APNS_KEY_P8') and os.environ.get('APNS_KEY_ID') and os.environ.get('APNS_TEAM_ID'):
        try:
            import jwt, httpx
            tok = jwt.encode({'iss': os.environ['APNS_TEAM_ID'], 'iat': int(time.time())}, os.environ['APNS_KEY_P8'], algorithm='ES256', headers={'kid': os.environ['APNS_KEY_ID']})
            host = 'https://api.sandbox.push.apple.com' if os.environ.get('APNS_ENV') == 'sandbox' else 'https://api.push.apple.com'
            cli = httpx.Client(http2=True, timeout=15)
            def apns(token, title, body, url, tag):
                r = cli.post('%s/3/device/%s' % (host, token), headers={'authorization': 'bearer ' + tok, 'apns-topic': 'sa.waad.app', 'apns-push-type': 'alert', 'apns-collapse-id': tag[:64]},
                             json={'aps': {'alert': {'title': title, 'body': body}, 'sound': 'default'}, 'url': url})
                return 'ok' if r.status_code == 200 else 'gone' if r.status_code == 410 or 'BadDeviceToken' in r.text or 'Unregistered' in r.text else 'fail'
        except Exception:
            print('::warning::push: the iPhone sender is not ready'); apns = None
    if os.environ.get('FCM_SERVICE_ACCOUNT'):
        try:
            import requests
            from google.oauth2 import service_account
            import google.auth.transport.requests as greq
            info = json.loads(os.environ['FCM_SERVICE_ACCOUNT'])
            cred = service_account.Credentials.from_service_account_info(info, scopes=['https://www.googleapis.com/auth/firebase.messaging']); cred.refresh(greq.Request())
            def fcm(token, title, body, url, tag):
                r = requests.post('https://fcm.googleapis.com/v1/projects/%s/messages:send' % info['project_id'], headers={'Authorization': 'Bearer ' + cred.token},
                                  json={'message': {'token': token, 'notification': {'title': title, 'body': body}, 'data': {'url': url}, 'android': {'collapse_key': tag[:64]}}}, timeout=15)
                return 'ok' if r.status_code == 200 else 'gone' if r.status_code == 404 or 'UNREGISTERED' in r.text else 'fail'
        except Exception:
            print('::warning::push: the Android sender is not ready'); fcm = None
    return {'ios': apns, 'android': fcm}

# each person's language (0247): the fixed titles and texts of a notification in it, from the app's own dictionaries;
# a text is changed only when every Arabic run in it is known, so what a person typed (a name, an announcement) stays as written
_XL = None
_AR_RUN = re.compile(r'[\u0621-\u063A\u0640-\u0652\u0670-\u06D3]+(?:[ \u00A0]+[\u0621-\u063A\u0640-\u0652\u0670-\u06D3]+)*')
def _xl_dicts():
    global _XL
    if _XL is None:
        root = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'app')
        en = {}
        try:
            for line in open(os.path.join(root, 'i18n', 'en.tsv'), encoding='utf-8'):
                if '\t' in line: k, v = line.rstrip('\n').split('\t', 1); en[k] = v
            src = open(os.path.join(root, 'src', 'i18n_xl.js'), encoding='utf-8').read()
            xl = json.JSONDecoder().raw_decode(src[src.index('const XLD = ') + len('const XLD = '):])[0]
        except Exception as e:
            print('::warning::push: dictionaries not read (%s), notifications stay in Arabic' % type(e).__name__); en, xl = {}, {}
        _XL = {'en': en, **{l: {**en, **d} for l, d in xl.items()}}
    return _XL
def in_lang(text, lang):
    if not text or lang in (None, '', 'ar'): return text
    d = _xl_dicts().get(lang) or {}
    if text.strip() in d: return d[text.strip()]
    runs = _AR_RUN.findall(text)
    if not runs or any(r not in d for r in runs): return text
    return _AR_RUN.sub(lambda m: d[m.group(0)], text)

def push_notices():
    try:
        import base64
        from pywebpush import webpush, WebPushException
        from py_vapid import Vapid01
        from cryptography.hazmat.primitives import serialization
    except ImportError:
        print('::warning::push: pywebpush is not installed'); return
    k = json.loads(psql("select coalesce((select json_build_object('pub', public_key, 'pem', private_pem) from public.push_keys where id = 1)::text, 'null')"))
    if not k:   # first run: make the key pair here; it never leaves the database (the app reads only the public half)
        v = Vapid01(); v.generate_keys()
        pub = base64.urlsafe_b64encode(v.public_key.public_bytes(serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint)).decode().rstrip('=')
        psql("insert into public.push_keys(id, public_key, private_pem) values (1, %s, %s) on conflict (id) do nothing" % (sqlq(pub), sqlq(v.private_pem().decode())))
        print('push: key pair created'); return
    vapid = Vapid01.from_pem(k['pem'].encode())
    try: psql('select public.metric_alert_scan()')   # 0347: the limits the owners set are read again before the alerts leave
    except Exception as e: print('::warning::limits not read:', type(e).__name__)
    rows = []   # each part by itself: one that fails (a function not there yet while a release runs) never stops the others
    for fn in ('push_due', 'predict_push_due', 'appr_push_due', 'it_review_push_due', 'hr5_push_due', 'absence_push_due', 'report_push_due', 'gov7_push_due', 'c21_push_due', 'adm24_push_due', 'f2_push_due', 'b75_push_due', 'w76_push_due', 'work_push_due', 'stat_push_due'):
        try: rows += json.loads(psql("select coalesce(json_agg(x), '[]') from (select * from public.%s() u where not public.push_muted(u.user_id, u.key) limit 300) x" % fn))   # 0332: muted categories and quiet hours held
        except Exception as e: part_failed('push ' + fn, e)
    rows = rows[:300]
    if not rows:
        print('push: none due'); return
    _, cmail = contact()
    subs = {}; devs = {}; native = native_senders()
    sent = gone = 0
    langs = dict((x['u'], x['l']) for x in json.loads(psql("select coalesce(json_agg(json_build_object('u', user_id, 'l', lang)), '[]') from public.user_langs")))
    for r in rows:
        uid = r['user_id']
        lg = langs.get(uid, 'ar'); r['title'] = in_lang(r['title'], lg); r['body'] = in_lang(r['body'], lg)
        if uid not in subs:
            subs[uid] = json.loads(psql("select coalesce(json_agg(json_build_object('endpoint', endpoint, 'keys', json_build_object('p256dh', p256dh, 'auth', auth))), '[]') from public.push_subscriptions where user_id = %s" % sqlq(uid)))
            devs[uid] = json.loads(psql("select coalesce(json_agg(json_build_object('platform', platform, 'token', token)), '[]') from public.push_devices where user_id = %s" % sqlq(uid)))
        ok = False
        for d in list(devs[uid]):   # the store apps (0174)
            send = native.get(d['platform'])
            if not send: continue
            try: res = send(d['token'], r['title'], r['body'] or '', r['url'] or '#/home', r['key'])
            except Exception: res = 'fail'
            if res == 'ok': ok = True
            elif res == 'gone': psql("delete from public.push_devices where token = %s" % sqlq(d['token'])); devs[uid].remove(d); gone += 1
        data = json.dumps({'title': r['title'], 'body': r['body'] or '', 'url': r['url'] or '#/home', 'tag': r['key']}, ensure_ascii=False)
        for sub in list(subs[uid]):
            try:
                webpush(subscription_info=sub, data=data, vapid_private_key=vapid, vapid_claims={'sub': 'mailto:' + cmail}, ttl=86400, timeout=15)
                ok = True
            except WebPushException as e:
                code = getattr(getattr(e, 'response', None), 'status_code', None)
                if code in (404, 410):   # the device turned it off or the browser was removed
                    psql("delete from public.push_subscriptions where endpoint = %s" % sqlq(sub['endpoint'])); subs[uid].remove(sub); gone += 1
            except Exception:
                pass
        if ok or not (subs[uid] or any(native.get(d['platform']) for d in devs[uid])):
            psql("insert into public.push_sent(user_id, key) values (%s, %s) on conflict do nothing" % (sqlq(uid), sqlq(r['key']))); sent += ok
    psql("delete from public.push_sent where at < now() - interval '30 days'")
    print('push: sent %d of %d, removed %d old device(s)' % (sent, len(rows), gone))

def contact():
    c = json.loads(psql("select coalesce((select value from public.site_content where key = 'contact'), '{}')") or '{}')
    phone = ('0' + c['phone'][3:]) if re.fullmatch(r'9665\d{8}', c.get('phone') or '') else SC['phone0']
    return phone, c.get('email') or SC['contact_email']

# ---------- 3. new support requests → the Waad team ----------
def support_team():
    rows = json.loads(psql("""select coalesce(json_agg(x), '[]') from (
      select t.id, c.name, t.kind, t.subject, left(t.body, 600) as body, (select u.email from auth.users u where u.id = t.user_id) as author
        from public.support_tickets t join public.companies c on c.id = t.company_id
       where t.notified_at is null and t.kind <> 'sales' order by t.created_at limit 20) x"""))   # sales requests: team_sales() (0302)
    if not rows: return
    kinds = {'question': 'سؤال', 'problem': 'مشكلة', 'suggestion': 'اقتراح'}
    title = 'وعد: ' + ar_n(len(rows), 'طلب دعم جديد', 'طلبا دعم جديدان', 'طلبات دعم جديدة', 'طلب دعم جديدا')
    body = title + ' — للرد افتح لوحة الإدارة ← طلبات الدعم: ' + ADMIN + '#/support'   # WhatsApp: no ticket text or author
    mtext, mhtml = letter(title.replace('وعد: ', ''), ['وصلت طلبات دعم جديدة من العملاء:'], box=('', ['[%s] %s — %s (%s): %s' % (kinds.get(r['kind'], r['kind']), r['subject'], r['name'], r['author'] or '—', r['body'][:300]) for r in rows]), tone='info',
                          btn=(ADMIN + '#/support', 'افتح طلبات الدعم'), team=True)
    sent = [n for n, ok in (('email', mail(os.environ.get('NOTIFY_EMAIL_TO', '').strip() or USER, title, mtext, mhtml)), ('whatsapp-official', wa_cloud.send(body))) if ok]
    if sent:
        psql('update public.support_tickets set notified_at = now() where id in (%s)' % ','.join("'%s'" % r['id'] for r in rows))
        print('support: told the team about %d request(s)' % len(rows))

def team_owner_pw():
    """0218: an owner asked for a new password; the team calls him on the registered phone before issuing one (admin site home)."""
    rows = json.loads(psql("""select coalesce(json_agg(x), '[]') from (
      select q.id, c.name from public.owner_password_requests q join public.companies c on c.id = q.company_id
       where q.status = 'open' and q.team_notified_at is null and q.created_at > now() - interval '24 hours' order by q.created_at limit 20) x"""))
    if not rows: return
    title = 'وعد: ' + ar_n(len(rows), 'طلب استعادة كلمة مرور مالك', 'طلبا استعادة كلمة مرور مالك', 'طلبات استعادة كلمة مرور مالك', 'طلب استعادة كلمة مرور مالك')
    body = title + ' — اتصل بالمالك على جواله المسجّل وتأكد أنه هو، ثم أصدر الكلمة من لوحة الإدارة (الرئيسية): ' + ADMIN + '#/home'   # WhatsApp: no company names
    mtext, mhtml = letter(title.replace('وعد: ', ''), ['مالك منشأة نسي كلمة مروره وطلب المساعدة. اتصل به على جواله المسجّل في المنشأة وتأكد أنه هو قبل إصدار كلمة مؤقتة. الطلب صالح 24 ساعة.'],
                          box=('', [r['name'] for r in rows]), btn=(ADMIN + '#/home', 'افتح الطلبات'), team=True)
    sent = [n for n, ok in (('email', mail(os.environ.get('NOTIFY_EMAIL_TO', '').strip() or USER, title, mtext, mhtml)), ('whatsapp-official', wa_cloud.send(body))) if ok]
    if sent:
        psql('update public.owner_password_requests set team_notified_at = now() where id in (%s)' % ','.join("'%s'" % r['id'] for r in rows))
        print('owner password: told the team about %d request(s)' % len(rows))

def team_contracts():
    """0300: a paper contract ends within 30 days → tell the Waad team once per end date (admin site home lists them too)."""
    rows = json.loads(psql("select public.contract_alerts_due()") or '[]')
    if not rows: return
    title = 'وعد: ' + ar_n(len(rows), 'عقد ينتهي خلال 30 يوما', 'عقدان ينتهيان خلال 30 يوما', 'عقود تنتهي خلال 30 يوما', 'عقدا ينتهي خلال 30 يوما')
    body = title + ' — جهّز عقود التجديد الورقية من لوحة الإدارة: ' + ADMIN + '#/home'   # WhatsApp: the count only
    mtext, mhtml = letter(title.replace('وعد: ', ''), ['هذه العقود الورقية تنتهي خلال شهر. جهّز عقد التجديد وتواصل مع العميل لتوقيعه.'],
                          box=('', ['%s — %s — %s' % (r['name'], r['contract_no'], r['ends_on']) for r in rows]), tone='warn', btn=(ADMIN + '#/home', 'افتح لوحة الإدارة'), team=True)
    sent = [n for n, ok in (('email', mail(os.environ.get('NOTIFY_EMAIL_TO', '').strip() or USER, title, mtext, mhtml)), ('whatsapp-official', wa_cloud.send(body))) if ok]
    if sent:
        for r in rows: psql("select public.contract_alert_sent('%s')" % r['id'])
        print('contracts: told the team about %d ending contract(s)' % len(rows))

def team_sales():
    """0302: a company asked to change its plan or open a section (a sales request, paper contract) → tell the team once per request."""
    rows = json.loads(psql("select public.sales_alerts_due()") or '[]')
    if not rows: return
    title = 'وعد: ' + ar_n(len(rows), 'طلب مبيعات جديد', 'طلبا مبيعات جديدان', 'طلبات مبيعات جديدة', 'طلب مبيعات جديدا')
    body = title + ' — افتح لوحة الإدارة ← طلبات الدعم (المبيعات): ' + ADMIN + '#/support'   # WhatsApp: the count only, no company names or text
    mtext, mhtml = letter(title.replace('وعد: ', ''), ['منشأة تطلب تغيير باقتها أو فتح قسم. تواصل معها لتجهيز العقد الورقي وتوقيعه، ثم عدّل الاشتراك من لوحة الإدارة.'],
                          box=('', ['%s — %s (%s): %s' % (r['name'], r['subject'], r.get('author') or '—', (r.get('body') or '')[:300]) for r in rows]), tone='info',
                          btn=(ADMIN + '#/support', 'افتح طلبات المبيعات'), team=True)
    sent = [n for n, ok in (('email', mail(os.environ.get('NOTIFY_EMAIL_TO', '').strip() or USER, title, mtext, mhtml)), ('whatsapp-official', wa_cloud.send(body))) if ok]
    if sent:
        for r in rows: psql("select public.sales_alert_sent('%s')" % r['id'])
        print('sales: told the team about %d request(s)' % len(rows))

def team_seats():
    """0426: a company grew above the headcount it pays for, or asked for more → its claim is ready; tell the team once. The customer sees it only after it is approved."""
    rows = json.loads(psql("select public.seat_bills_due()") or '[]')
    if not rows: return
    title = 'وعد: ' + ar_n(len(rows), 'مطالبة زيادة موظفين جاهزة', 'مطالبتا زيادة موظفين جاهزتان', 'مطالبات زيادة موظفين جاهزة', 'مطالبة زيادة موظفين جاهزة') + ' للاعتماد'
    mtext, mhtml = letter(title.replace('وعد: ', ''), ['جهزناها حسب سعر باقة كل منشأة والأيام المتبقية من اشتراكها، ولا تصل إلى العميل إلا بعد اعتمادك من الصفحة الرئيسية في لوحة الإدارة.'],
                          box=('', ['%s: %d موظفا فوق المسعر — %s ريال شهريا%s' % (r['name'], r['more'], money(r['month']), '، والمطلوب الآن %s ريال' % money(r['amount']) if r['mode'] == 'year' else '، وتضاف إلى الأقساط القادمة') for r in rows]), tone='info',
                          btn=(ADMIN + '#/home', 'افتح لوحة الإدارة'), team=True)
    if mail(os.environ.get('NOTIFY_EMAIL_TO', '').strip() or USER, title, mtext, mhtml):
        for r in rows: psql("select public.seat_bill_told('%s')" % r['id'])
        print('seats: told the team about %d claim(s)' % len(rows))

def team_site_requests():
    """0392: a visitor asked for a demo, a trial or a quote on the website → tell the team once per request."""
    rows = json.loads(psql("select public.site_requests_due()") or '[]')
    if not rows: return
    kinds = {'demo': 'عرض توضيحي', 'trial': 'تجربة', 'quote': 'عرض سعر'}
    title = 'وعد: ' + ar_n(len(rows), 'طلب جديد من الموقع', 'طلبان جديدان من الموقع', 'طلبات جديدة من الموقع', 'طلبا جديدا من الموقع')
    body = title + ' — افتح لوحة الإدارة ← طلبات العروض: ' + ADMIN + '#/requests'   # WhatsApp: the count only, no names or numbers
    mtext, mhtml = letter(title.replace('وعد: ', ''), ['وعدنا كل من يطلب من الموقع بالتواصل خلال يوم عمل. اتصل به ثم غيّر حالة الطلب في لوحة الإدارة.'],
                          box=('', ['%s — %s موظف — %s: %s' % (r['company'], r['size'], kinds.get(r['kind'], ''), r['name']) for r in rows]), tone='info',
                          btn=(ADMIN + '#/requests', 'افتح طلبات العروض'), team=True)
    sent = [n for n, ok in (('email', mail(os.environ.get('NOTIFY_EMAIL_TO', '').strip() or USER, title, mtext, mhtml)), ('whatsapp-official', wa_cloud.send(body))) if ok]
    if sent:
        for r in rows: psql("select public.site_request_sent('%s')" % r['id'])
        print('website: told the team about %d request(s)' % len(rows))

# ---------- 0408: quotations the Waad team sent from the admin site: a PDF with its number and last day ----------
def quote_contact():
    c = json.loads(psql("select coalesce((select value from public.site_content where key = 'contact'), '{}'::jsonb)") or '{}'); p = str(c.get('phone') or '')
    st = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'config', 'site.json'), encoding='utf-8')); p = p if re.match(r'^9665\d{8}$', p) else str(st.get('contact_phone') or '')
    return {'phone': '+966 %s %s %s' % (p[3:5], p[5:8], p[8:]) if re.match(r'^9665\d{8}$', p) else '', 'email': c.get('email') or st.get('contact_email') or ''}
def paper_logo():   # the wide logo for white paper, as on the admin site
    import base64; return 'data:image/webp;base64,' + base64.b64encode(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'site', 'img', 'logo-l.webp'), 'rb').read()).decode()
PAPER_JS = ('words.js', 'quote_doc.js', 'waad_docs.js', 'qr.js', 'waad_inv.js')
def paper_pdf(kind, d, lang=None):
    """0416, 0420: drawn by the very files the admin site shows the paper with (app/src), so what was seen is what the customer gets."""
    if not pdf_ready(): return None
    from playwright.sync_api import sync_playwright
    try:
        src = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'app', 'src'); rd = lambda f: open(os.path.join(src, f), encoding='utf-8').read()
        js = ("const esc = s => String(s == null ? '' : s).replace(/[&<>\"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '\"': '&quot;', \"'\": '&#39;' }[c])), uN = s => s, LANG = 'ar', LOGO_L = window.__logo,"
              " money = v => '\\u2066\\u20C1\\u00A0' + Number(v || 0).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 }) + '\\u2069';\n") + '\n'.join(rd(f) for f in PAPER_JS)
        ct = quote_contact(); site = re.sub(r'^https?://|/$', '', SC['site_url'])
        for a, b in (('__WAAD_SITE_HOSTPATH__', site), ('__WAAD_PHONE_INTL__', ct['phone']), ('__WAAD_EMAIL__', ct['email'])): js = js.replace(a, b)
        d = dict(d, contact=ct); land = kind == 'doc' and d.get('kind') == 'thanks'
        if kind == 'quote': d['logo'] = paper_logo()
        if kind == 'doc' and lang: d['lang'] = lang
        call = {'quote': 'quoteDoc(d)', 'doc': 'waadDoc(d, LOGO_L, d.contact)'}.get(kind, 'waadInvoiceNode(d, d.contact, lang).outerHTML')
        with sync_playwright() as p:
            b = p.chromium.launch(); pg = b.new_page(); pg.route('**/*', lambda r: r.continue_() if r.request.url.startswith(('https://fonts.googleapis.com/', 'https://fonts.gstatic.com/')) else r.abort())
            pg.set_content('<!doctype html><html dir="rtl" lang="ar"><meta charset="utf-8"><style>@font-face{font-family:WaadSAR;src:url(%s)}@page{size:A4%s;margin:%s}body{margin:0;color:#111;font:15px/1.7 WaadSAR,"IBM Plex Sans Arabic","Noto Sans Arabic",Arial,sans-serif}*{box-sizing:border-box}.num{direction:ltr;unicode-bidi:isolate;font-variant-numeric:tabular-nums}table{width:100%%;border-collapse:collapse}.small{font-size:12.5px}.winv{min-height:262mm}</style><link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=IBM+Plex+Sans+Arabic:wght@400;600;700&display=swap"><body></body></html>'
                           % (_sar_font(), ' landscape' if land else '', '12mm'), timeout=20000)
            pg.evaluate('([js, d, lang, logo]) => { window.__logo = logo; document.body.innerHTML = new Function("d", "lang", js + "\\nreturn ' + call + ';")(d, lang); return Promise.all([...document.images].map(i => i.decode().catch(() => 0)).concat(Promise.race([document.fonts.ready, new Promise(r => setTimeout(r, 6000))]))).then(() => 0); }', [js, d, lang, paper_logo()])
            out = pg.pdf(print_background=True, prefer_css_page_size=True); b.close(); return out
    except Exception as e:
        print('::warning::paper PDF not made:', type(e).__name__); return None
def quote_pdf(q): return paper_pdf('quote', q)
def quotes():
    rows = json.loads(psql("select public.quotes_due()") or '[]'); n = 0
    for q in rows:
        en = q['lang'] == 'en'; f = quote_pdf(q); ok = False
        if f:
            if en: body, html = letter('Your quotation from Waad', ['Hello %s,' % (q.get('to_name') or ''), 'Thank you for your interest in Waad. Quotation %s for %s is attached and valid until %s.' % (q['no'], q['company_name'], q['expires_on'])], tone='info',
                facts=[('Plan', q['plan_name']), ('Employees', str(q['employees'])), ('Total for the year', money(q['total']) + ' SAR')], after=['Reply to this message with any question or to go ahead.'])
            else: body, html = letter('عرض السعر من وعد', ['السلام عليكم ورحمة الله،', 'شكرا لاهتمامك بوعد. أرفقنا عرض السعر رقم %s لـ«%s»، وهو ساري حتى %s.' % (q['no'], q['company_name'], q['expires_on'])], tone='info',
                facts=[('الباقة', q['plan_name']), ('عدد الموظفين', str(q['employees'])), ('الإجمالي للسنة', money(q['total']) + ' ريال')], after=['لأي سؤال أو للموافقة على العرض، ردّ على هذه الرسالة.'])
            ok = bool(mail(q['to_email'], ('Quotation %s from Waad' if en else 'عرض سعر من وعد رقم %s') % q['no'], body, html, files=[('%s.pdf' % q['no'], f)]))
        psql("select public.quote_done('%s', %s)" % (q['id'], 'true' if ok else 'false')); n += ok
    if rows: print('quotations: sent %d of %d' % (n, len(rows)))

def papers():
    """0420: quotations, invoices, vouchers, certificates and agreement covers, each with the text and the file name its sender chose."""
    rows = json.loads(psql("select public.paper_mails_due()") or '[]'); n = 0
    for r in rows:
        f = paper_pdf(r['kind'], r['sheet'], r['lang']); ok = False
        if f:
            body, html = letter(r['subject'], [('html', ('<span dir="ltr" style="display:block;text-align:left">%s</span>' if r['lang'] == 'en' else '%s') % hesc(x.strip()).replace('\n', '<br>')) for x in re.split(r'\n\s*\n', r['body']) if x.strip()], tone='info')
            ok = bool(mail(r['to_email'], r['subject'], r['body'], html, files=[(r['file_name'], f)]))
        psql("select public.paper_mail_done('%s', %s)" % (r['id'], 'true' if ok else 'false')); n += ok
    if rows: print('papers: sent %d of %d' % (n, len(rows)))

# ---------- 4. the team's reply → the customer who asked ----------
def support_replies():
    rows = json.loads(psql("""select coalesce(json_agg(x), '[]') from (
      select t.id, c.name, t.subject, t.reply, (select u.email from auth.users u where u.id = t.user_id) as author
        from public.support_tickets t join public.companies c on c.id = t.company_id
       where t.reply is not null and t.replied_at is not null and t.reply_notified_at is null order by t.replied_at limit 30) x"""))
    n = 0
    for r in rows:
        body, html = letter('وصلك رد من فريق وعد', ['السلام عليكم ورحمة الله،', 'شكرا لتواصلك معنا بخصوص «%s». هذا ردّنا:' % r['subject']], box=('', [r['reply']]), tone='info',
            after=['إن بقي أي شيء غير واضح، اكتب لنا من «الدعم الفني» في النظام أو ردّ على هذه الرسالة.'], btn=(APP + '#/support', 'افتح الدعم الفني'),
            en=('A reply from the Waad team', ['Thank you for getting in touch about «%s». Our reply is above; you can also read it under Support in the system.' % r['subject']], 'Open support'))
        if r.get('author') and mail(r['author'], 'رد على طلبك: %s' % r['subject'], body, html):
            psql("update public.support_tickets set reply_notified_at = now() where id = '%s'" % r['id']); n += 1
    if rows: print('support: sent %d of %d replies' % (n, len(rows)))

# ---------- 5. welcome e-mail once a company is accepted ----------
def welcome():
    rows = json.loads(psql("""select coalesce(json_agg(x), '[]') from (
      select s.company_id, c.name, c.code, s.status, case when s.status = 'trial' then s.trial_ends else s.sub_ends end as ends,
             (select u.email from public.members m join auth.users u on u.id = m.user_id where m.company_id = c.id and m.role = 'owner' limit 1) as email
        from public.company_subscriptions s join public.companies c on c.id = s.company_id
       where s.status in ('trial','active') and s.welcomed_at is null limit 30) x"""))
    if not rows: return
    phone, email = contact()
    n = 0
    for r in rows:
        if not r.get('email'): continue
        until = (' حتى %s' % r['ends']) if r.get('ends') else ''
        code = r.get('code') or '—'
        body, html = letter('أهلا بك في وعد', ['السلام عليكم ورحمة الله،', 'يسعدنا انضمام «%s» إلى وعد. فعّلنا لكم %s%s، وحسابكم جاهز من الآن.' % (r['name'], 'التجربة المجانية' if r['status'] == 'trial' else 'الاشتراك', until),
                 'جهّزنا لك ثلاث خطوات تختصر عليك البداية:'],
            box=('', ['افتح «ابدأ هنا» من الصفحة الرئيسية: قائمة قصيرة بخطوات تجهيز منشأتك، تتعلّم كل خطوة تلقائيا عند إنجازها.',
                      'انقل بياناتك من «الانتقال إلى وعد» في الإعدادات: ارفع ملفات الموظفين والعملاء والأصناف كما هي من نظامك السابق أو من Excel.',
                      ('html', 'أرسل لموظفيك رمز المنشأة <b style="color:#142039;font-size:17px;letter-spacing:1px" dir="ltr">%s</b> ليدخلوا من جوالاتهم برقمهم الوظيفي.' % hesc(code))]), tone='steps',
            after=['وإذا فضّلت أن نرتّب البداية معك، ردّ على هذه الرسالة أو راسلنا واتساب، ويسعدنا ذلك.'],
            facts=[('رمز المنشأة', code)] + ([('صالح حتى', r['ends'])] if r.get('ends') else []), btn=(APP, 'ادخل إلى وعد'), btn2=(APP + '#/guide', 'دليل الاستخدام'),
            en=('Welcome to Waad', ['We are glad to have «%s» with us. Your %s is active%s and your account is ready.' % (r['name'], 'free trial' if r['status'] == 'trial' else 'subscription', (' until %s' % r['ends']) if r.get('ends') else ''),
                'Start with «Start here» on the home page, bring your data in through «Moving to Waad», and send your staff the company code %s.' % code,
                'If you would like help getting started, just reply to this e-mail.'], 'Sign in'))
        if mail(r['email'], 'أهلا بك في وعد، حسابك جاهز', body, html):
            psql("update public.company_subscriptions set welcomed_at = now() where company_id = '%s'" % r['company_id']); n += 1
    print('welcome: sent %d of %d' % (n, len(rows)))

# ---------- 5b. trial guidance: day 3, 7 and 10 of a trial, one next step picked from what the company has not done yet (0183) ----------
NURTURE = [   # (flag that must be false, Arabic, English) — the first that applies is sent
    ('has_emps', 'أضف موظفيك: من «الموظفون» أضفهم واحدا واحدا أو ارفعهم من ملف Excel دفعة واحدة. كل شيء في وعد (الحضور، الإجازات، الرواتب) يبدأ منهم.',
     'Add your employees: from «Employees» one by one or all at once from an Excel file. Attendance, leave and payroll all start from them.'),
    ('staff_in', 'أرسل لموظفيك رمز المنشأة (%(code)s): يدخلون برقمهم الوظيفي من جوالاتهم، فيسجلون الحضور ويرفعون طلباتهم وتصلك للاعتماد.',
     'Send your staff the company code (%(code)s): they sign in with their employee number from their phones, clock in and send requests for your approval.'),
    ('has_payroll', 'جرّب مسير الرواتب: من «مسير الرواتب» اختر الشهر فيحسب وعد الأجر والتأمينات والغياب والإضافي ويُخرج ملف حماية الأجور.',
     'Try payroll: in «Payroll» pick the month and Waad works out wages, GOSI, absence and overtime, then produces the wage-protection file.'),
    ('has_sales', 'أصدر أول فاتورة: فواتير المبيعات في وعد ضريبية متوافقة مع فاتورة (المرحلة الثانية) وتُرسل للعميل برابط.',
     'Issue your first invoice: Waad\'s sales invoices are VAT invoices ready for Fatoora (phase two) and go to the customer by a link.'),
]
def nurture():
    try: rows = json.loads(psql("select coalesce(json_agg(x), '[]') from public.trial_nurture_due() x"))
    except Exception: print('nurture: not available yet'); return
    phone, email = contact(); n = 0
    for r in rows:
        if not r.get('email'): continue
        tip = next((t for t in NURTURE if not r.get(t[0])), None)
        ar = tip[1] % {'code': r.get('code') or '—'} if tip else 'جرّب التقارير ولوحات التحكم: من «لوحة التحكم» ترى الموظفين والرواتب والمبيعات في صفحة واحدة.'
        en = tip[2] % {'code': r.get('code') or '—'} if tip else 'Try the dashboards: «Dashboard» shows staff, payroll and sales on one page.'
        left = (' تنتهي تجربتك في %s.' % r['ends']) if r.get('ends') else ''
        body, html = letter('خطوة واحدة تفرق معكم هذا الأسبوع', ['السلام عليكم ورحمة الله،', 'نتمنى أن تكون تجربة «%s» مع وعد كما تحب. من واقع حسابكم، هذه الخطوة هي الأنفع لكم الآن:' % r['name']],
            box=('', [ar]), tone='info', after=['تأخذ دقائق قليلة، وإن احتجت مساعدة في أي جزء منها فنحن على بُعد رسالة.'],
            facts=[('تنتهي التجربة في', r['ends'])] if r.get('ends') else (), btn=(APP, 'ادخل إلى وعد'), btn2=(APP + '#/guide', 'دليل الاستخدام'),
            en=('One step that makes a difference this week', ['We hope «%s» is getting on well with Waad. Based on your account, this is the most useful next step:' % r['name'], en, 'It takes a few minutes, and we are a message away if you need a hand.'], 'Sign in'), pre=ar[:90])
        if mail(r['email'], 'خطوتك التالية في وعد', body, html):
            psql("select public.trial_nurture_mark('%s', '%s')" % (r['company_id'], r['step'])); n += 1
    print('nurture: sent %d of %d' % (n, len(rows)))   # counts only (public log)

# ---------- 6. the monthly summary → each company's owner ----------
def money(x): return '{:,.2f}'.format(float(x or 0))
IMG = os.environ.get('WAAD_MAIL_IMG') or SITE + 'img/'   # the riyal sign and the logo (a local folder for previews)
AR_M = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر']
EN_M = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December']
def hesc(t): return str(t).replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;').replace('"', '&quot;')
def span_ar(a, b):   # 2026-11-22 .. 2026-11-28 → «22–28 نوفمبر 2026»
    y1, m1, d1 = map(int, a.split('-')); y2, m2, d2 = map(int, b.split('-'))
    if a == b: return '%d %s %d' % (d1, AR_M[m1 - 1], y1), '%d %s %d' % (d1, EN_M[m1 - 1], y1)
    if (y1, m1) == (y2, m2): return '%d–%d %s %d' % (d1, d2, AR_M[m1 - 1], y1), '%d–%d %s %d' % (d1, d2, EN_M[m1 - 1], y1)
    return '%d %s – %d %s %d' % (d1, AR_M[m1 - 1], d2, AR_M[m2 - 1], y2), '%d %s – %d %s %d' % (d1, EN_M[m1 - 1], d2, EN_M[m2 - 1], y2)
def sar(x):   # the official riyal sign (an image: mail apps have no font for U+20C1) left of the number, like the app
    v = float(x or 0)
    return ('<span style="white-space:nowrap;direction:ltr;unicode-bidi:isolate;display:inline-block"><img src="%ssar%s.png" alt="SAR" width="15" height="14" '
            'style="vertical-align:-1px;border:0;margin-inline-end:4px">%s</span>') % (IMG, '-red' if v < 0 else '', money(v))
# ---------- the designed e-mail every customer message uses (2026-12-05): logo bar, heading, text, a highlighted box, facts, buttons, English part ----------
def brand_mail(title, paras, box=None, facts=(), btn=None, btn2=None, tone='info', en=None, footer=None, pre=None, after=(), team=False):
    """title: the heading; paras: Arabic paragraphs (already escaped HTML allowed via ('html', s)); box: (heading, [lines]) shown
    in a tinted panel (numbered when tone == 'steps'); facts: [(label, value)]; btn / btn2: (url, label); en: (title, [lines], button label);
    tone: info | steps | warn | danger. Returns the HTML; the plain text is sent alongside it."""
    F = "font-family:'IBM Plex Sans Arabic','Segoe UI',Tahoma,Arial,sans-serif"
    T = {'info': ('#EEF4FC', '#C9DBF3', '#1B6CC9'), 'steps': ('#F6F8FB', '#E3E8F0', '#142039'), 'warn': ('#FBF8F1', '#EADFC3', '#8A6D1F'), 'danger': ('#FDF2F2', '#F3C9C9', '#B42318')}[tone]
    ltr = lambda t: re.sub(r'(\d{4}-\d{2}-\d{2}(?: \d{2}:\d{2})?|\d+-\d+)', r'<span dir="ltr" style="unicode-bidi:isolate">\1</span>', t)   # dates and ranges read left to right   # dates read left to right inside Arabic
    h = lambda s: s[1] if isinstance(s, tuple) and s[0] == 'html' else ltr(hesc(s).replace('\n', '<br>'))
    body = ''.join('<p style="margin:0 0 14px;color:#1F2937;font-size:15px;line-height:1.9">%s</p>' % h(p) for p in paras)
    if box:
        head, lines = box
        if tone == 'steps':
            items = ''.join('<tr><td valign="top" style="padding:8px 0;width:34px"><div style="width:26px;height:26px;border-radius:13px;background:#142039;color:#C9B27B;font-weight:700;font-size:13px;text-align:center;line-height:26px">%d</div></td>'
                            '<td style="padding:8px 0;color:#1F2937;font-size:15px;line-height:1.8">%s</td></tr>' % (i + 1, h(x)) for i, x in enumerate(lines))
        elif len(lines) == 1:
            items = '<tr><td style="padding:4px 0;color:#1F2937;font-size:15px;line-height:1.9">%s</td></tr>' % h(lines[0])
        else:
            items = ''.join('<tr><td valign="top" style="padding:6px 0;width:20px;color:%s;font-weight:700">●</td><td style="padding:6px 0;color:#1F2937;font-size:15px;line-height:1.8">%s</td></tr>' % (T[2], h(x)) for x in lines)
        body += ('<div style="background:%s;border:1px solid %s;border-radius:12px;padding:14px 18px;margin:4px 0 16px">%s<table role="presentation" width="100%%" cellspacing="0" cellpadding="0">%s</table></div>'
                 % (T[0], T[1], ('<div style="color:%s;font-weight:700;font-size:15px;margin-bottom:4px">%s</div>' % (T[2], hesc(head))) if head else '', items))
    if facts:
        body += ('<table role="presentation" width="100%%" cellspacing="0" cellpadding="0" style="border:1px solid #E6E8EC;border-radius:12px;border-collapse:separate;margin:4px 0 16px">%s</table>'
                 % ''.join('<tr><td style="padding:10px 16px;color:#6B7280;font-size:14px;%s">%s</td><td style="padding:10px 16px;color:#142039;font-size:15px;font-weight:700;%s">%s</td></tr>'
                           % ('' if i == 0 else 'border-top:1px solid #EEF0F3;', hesc(k), '' if i == 0 else 'border-top:1px solid #EEF0F3;', h(v)) for i, (k, v) in enumerate(facts)))
    body += ''.join('<p style="margin:0 0 14px;color:#1F2937;font-size:15px;line-height:1.9">%s</p>' % h(x) for x in after)
    btns = ''
    if btn: btns += '<a href="%s" style="background:#1B6CC9;color:#fff;text-decoration:none;font-weight:700;font-size:15px;padding:13px 30px;border-radius:8px;display:inline-block;margin:4px">%s</a>' % (hesc(btn[0]), hesc(btn[1]))
    if btn2: btns += '<a href="%s" style="background:#fff;color:#142039;border:1px solid #D7DCE3;text-decoration:none;font-weight:700;font-size:15px;padding:12px 24px;border-radius:8px;display:inline-block;margin:4px">%s</a>' % (hesc(btn2[0]), hesc(btn2[1]))
    if btns: body += '<div style="text-align:center;margin:20px 0 6px">%s</div>' % btns
    phone, cmail = contact()
    help_ar = ('' if team else 'مع التحية،<br><b style="color:#142039">فريق وعد</b><br>'
               '<span style="color:#9CA3AF">واتساب <a href="https://wa.me/966%s" style="color:#1B6CC9;text-decoration:none" dir="ltr">%s</a> · <a href="mailto:%s" style="color:#1B6CC9;text-decoration:none">%s</a></span>' % (phone[1:], phone, cmail, cmail))
    en_h = ''
    if en:
        et, el, eb = (list(en) + [None, None])[:3]
        en_h = ('<tr><td style="padding:18px 26px;border-top:1px solid #E6E8EC;background:#FAFBFC" dir="ltr"><div style="color:#142039;font-weight:700;font-size:15px;font-family:Inter,\'Segoe UI\',Arial,sans-serif">%s</div>%s%s</td></tr>'
                % (hesc(et), ''.join('<div style="color:#4B5563;font-size:14px;line-height:1.7;margin-top:6px;font-family:Inter,\'Segoe UI\',Arial,sans-serif">%s</div>' % hesc(x) for x in (el or [])),
                   ('<div style="margin-top:10px"><a href="%s" style="color:#1B6CC9;font-weight:700;text-decoration:none;font-family:Inter,\'Segoe UI\',Arial,sans-serif">%s →</a></div>' % (hesc(btn[0]), hesc(eb))) if eb and btn else ''))
    return ('<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="color-scheme" content="light"><title>%(t)s</title></head>'
      '<body style="margin:0;padding:0;background:#F1F3F6;%(F)s">'
      '<div style="display:none;max-height:0;overflow:hidden;opacity:0">%(pre)s</div>'
      '<table role="presentation" width="100%%" cellspacing="0" cellpadding="0" style="background:#F1F3F6"><tr><td align="center" style="padding:28px 12px">'
      '<table role="presentation" width="600" cellspacing="0" cellpadding="0" style="max-width:600px;width:100%%;background:#fff;border-radius:16px;overflow:hidden;border:1px solid #E6E8EC">'
      '<tr><td style="background:#142039;padding:20px 26px;border-bottom:3px solid #C9B27B"><table role="presentation" width="100%%"><tr>'
      '<td><img src="%(img)slogo-mail-w.png" width="104" alt="وعد Waad" style="display:block;width:104px;height:auto;border:0"></td>'
      '<td align="left" style="color:#C9B27B;font-size:12px;font-family:Inter,\'Segoe UI\',Arial,sans-serif">حلول دقيقة.. لوعد موثوق</td></tr></table></td></tr>'
      '<tr><td style="padding:28px 26px 8px" dir="rtl"><div style="color:#142039;font-size:22px;font-weight:700;line-height:1.5;margin-bottom:16px">%(title)s</div>%(body)s</td></tr>'
      '<tr><td style="padding:4px 26px 22px;color:#374151;font-size:14px;line-height:1.9" dir="rtl">%(help)s</td></tr>'
      '%(en)s'
      '<tr><td style="padding:16px 26px 22px;color:#9CA3AF;font-size:12px;line-height:1.8;border-top:1px solid #E6E8EC" dir="rtl">%(foot)sشركة وعد لتقنية المعلومات · Waad Information Technology Company</td></tr>'
      '</table></td></tr></table></body></html>') % {'t': hesc(title), 'F': F, 'pre': hesc(pre or title), 'img': IMG, 'title': ltr(hesc(title)), 'body': body, 'help': help_ar, 'en': en_h,
                                                     'foot': (hesc(footer) + '<br>') if footer else ''}

# Arabic counting: 1 طلب, 2 طلبان, 3–10 طلبات, 11+ طلبًا
def ar_n(n, one, two, few, many): return one if n == 1 else two if n == 2 else '%d %s' % (n, few) if 3 <= n % 100 <= 10 else '%d %s' % (n, many)

# one message, two forms: the designed HTML and the same words as plain text (for mail apps that show no HTML)
def _plain(x): return re.sub(r'<[^>]+>', '', x[1]) if isinstance(x, tuple) else str(x)
def letter(title, paras, box=None, facts=(), btn=None, btn2=None, tone='info', after=(), en=None, footer=None, pre=None, team=False):
    html = brand_mail(title, list(paras), box=box, facts=facts, btn=btn, btn2=btn2, tone=tone, after=list(after), en=en, footer=footer, pre=pre, team=team)
    t = [title, '']
    t += [_plain(x) + '\n' for x in paras]
    if box:
        if box[0]: t.append(box[0])
        t += [('%d. ' % (i + 1) if tone == 'steps' else '• ') + _plain(x) for i, x in enumerate(box[1])]; t.append('')
    if facts: t += ['%s: %s' % (k, _plain(v)) for k, v in facts] + ['']
    t += [_plain(x) + '\n' for x in after]
    if btn: t.append('%s: %s' % (btn[1], btn[0]))
    if btn2: t.append('%s: %s' % (btn2[1], btn2[0]))
    if btn or btn2: t.append('')
    if not team:
        phone, cmail = contact()
        t += ['مع التحية،', 'فريق وعد', 'واتساب %s · %s' % (phone, cmail)]
    if footer: t += ['', footer]
    if en:
        t += ['', '— — —', en[0]] + list(en[1] or [])
        if len(en) > 2 and en[2] and btn: t.append('%s: %s' % (en[2], btn[0]))
    return '\n'.join(t).strip() + '\n', html

def html_mail(kind_ar, kind_en, name, when_ar, when_en, cards, team, attention, note=None, team_t='فريقك هذا الأسبوع', btn=None, stop=''):
    F = "font-family:'IBM Plex Sans Arabic','Segoe UI',Tahoma,Arial,sans-serif"
    def card(c):
        lab, lab_en, val, red = c
        return ('<td width="50%%" valign="top" style="padding:6px"><div style="background:#fff;border:1px solid #E6E8EC;border-radius:12px;padding:14px 16px">'
                '<div style="color:#6B7280;font-size:13px">%s</div><div style="color:%s;font-size:20px;font-weight:700;margin-top:6px">%s</div></div></td>') % (hesc(lab), '#C62828' if red else '#142039', val)
    rows = ''.join('<tr>%s%s</tr>' % ((card(cards[i]), card(cards[i + 1])) if i + 1 < len(cards) else (card(cards[i]).replace('<td width="50%"', '<td colspan="2"'), '')) for i in range(0, len(cards), 2))
    lst = lambda xs, col: ''.join('<tr><td style="padding:5px 0;color:#1F2937;font-size:14px"><span style="color:%s;font-weight:700">●</span>&nbsp; %s</td></tr>' % (col, x) for xs1 in [xs] for x in xs1)
    team_h = ('<div style="margin:18px 6px 0"><div style="color:#142039;font-weight:700;font-size:15px;margin-bottom:6px">%s</div><table role="presentation" width="100%%">%s</table></div>' % (hesc(team_t), lst(team, '#81988C'))) if team else ''
    att_h = ('<div style="margin:18px 6px 0;background:#FBF8F1;border:1px solid #EADFC3;border-radius:12px;padding:14px 16px"><div style="color:#8A6D1F;font-weight:700;font-size:15px;margin-bottom:6px">يحتاج انتباهك</div>'
             '<table role="presentation" width="100%%">%s</table></div>' % lst(attention, '#C9B27B')) if attention else ''
    note_h = ('<div style="margin:12px 6px 0;color:#C62828;font-size:13px">%s</div>' % note) if note else ''
    en_rows = ''.join('<tr><td style="padding:3px 0;color:#4B5563">%s</td><td align="right" style="padding:3px 0;color:#142039;font-weight:600">%s</td></tr>' % (hesc(c[1]), c[2]) for c in cards)
    return ('<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>%(t)s</title></head>'
      '<body style="margin:0;padding:0;background:#F4F5F7;%(F)s"><table role="presentation" width="100%%" cellspacing="0" cellpadding="0" style="background:#F4F5F7"><tr><td align="center" style="padding:24px 12px">'
      '<table role="presentation" width="600" cellspacing="0" cellpadding="0" style="max-width:600px;width:100%%;background:#F9FAFB;border-radius:16px;overflow:hidden;border:1px solid #E6E8EC">'
      '<tr><td style="background:#142039;padding:18px 22px;border-bottom:3px solid #C9B27B"><table role="presentation" width="100%%"><tr>'
      '<td style="color:#fff;font-size:20px;font-weight:700"><img src="%(img)slogo-mail.png" width="34" height="34" alt="" style="vertical-align:middle;border:0;border-radius:8px;margin-inline-end:10px">وعد</td>'
      '<td align="left" style="color:#C9B27B;font-size:13px">%(kind)s</td></tr></table></td></tr>'
      '<tr><td style="padding:22px 22px 6px" dir="rtl"><div style="color:#142039;font-size:22px;font-weight:700">%(kind)s لمنشأة «%(name)s»</div>'
      '<div style="color:#6B7280;font-size:14px;margin-top:4px">%(when)s</div></td></tr>'
      '<tr><td style="padding:10px 16px 4px" dir="rtl"><table role="presentation" width="100%%" cellspacing="0" cellpadding="0">%(rows)s</table>%(note)s%(team)s%(att)s'
      '<div style="text-align:center;margin:24px 0 8px"><a href="%(burl)s" style="background:#1B6CC9;color:#fff;text-decoration:none;font-weight:700;padding:12px 28px;border-radius:8px;display:inline-block">%(blab)s</a></div></td></tr>'
      '<tr><td style="padding:14px 22px;border-top:1px solid #E6E8EC" dir="ltr"><div style="color:#142039;font-weight:700;font-size:14px">%(kind_en)s · %(when_en)s</div><table role="presentation" width="100%%" style="font-size:13px;margin-top:6px">%(en)s</table></td></tr>'
      '<tr><td style="padding:14px 22px 20px;color:#9CA3AF;font-size:12px;line-height:1.7" dir="rtl">%(stopl)s<br>شركة وعد لتقنية المعلومات · Waad Information Technology Company</td></tr>'
      '</table></td></tr></table></body></html>') % {'t': hesc(kind_ar), 'F': F, 'img': IMG, 'kind': hesc(kind_ar), 'kind_en': hesc(kind_en), 'name': hesc(name), 'when': hesc(when_ar), 'when_en': hesc(when_en),
        'rows': rows, 'note': note_h, 'team': team_h, 'att': att_h, 'site': SITE, 'en': en_rows,
        'burl': hesc(btn[0]) if btn and btn[0] else APP, 'blab': hesc(btn[1]) if btn else 'افتح وعد للتفاصيل',
        'stopl': ('لإيقاف هذا الملخص: إعدادات المنشأة ← «%s». <span dir="ltr">To stop it: company settings.</span>' % (stop or ('الملخص الأسبوعي بالإيميل' if 'أسبوع' in kind_ar else 'التقرير الشهري بالإيميل'))) if stop is not None
                 else 'يصلك هذا التقرير باختيار مالك المنشأة؛ لإيقافه اطلب منه. <span dir="ltr">Sent at the company owner\'s choice; ask him to stop it.</span>'}

def weekly_html(name, d, alerts=()):
    cards = []
    if d['sales_n'] or float(d['sales']): cards.append(('المبيعات (%d فاتورة)' % d['sales_n'], 'Sales (%d invoices)' % d['sales_n'], sar(d['sales']), False))
    if float(d['collected']): cards.append(('المحصّل من العملاء', 'Collected', sar(d['collected']), False))
    if float(d['paid_out']): cards.append(('المدفوع للموردين والمصروفات', 'Paid out', sar(d['paid_out']), False))
    if float(d['cash']) or cards: cards.append(('رصيد الصندوق والبنك الآن', 'Cash and bank now', sar(d['cash']), float(d['cash']) < 0))
    team = []
    if d['present_days'] or d['late']: team.append('%d يوم حضور، منها %d بتأخير' % (d['present_days'], d['late']))
    if d['on_leave']: team.append('في إجازة خلال الأسبوع: %d' % d['on_leave'])
    if d['joined'] or d['left']: team.append('انضم %d وغادر %d' % (d['joined'], d['left']))
    att = []
    if d['overdue_n']: att.append('فواتير متأخرة السداد: %d بمبلغ %s' % (d['overdue_n'], sar(d['overdue'])))
    if d['pending']: att.append('طلبات بانتظار اعتمادك: %d' % d['pending'])
    if d['contracts_due']: att.append('عقود تنتهي قريبا أو انتهت ولم تجدد: %d' % d['contracts_due'])
    if d['expiring']: att.append('مستندات موظفين تنتهي خلال 30 يوما: %d' % d['expiring'])
    att += ['🔮 ' + hesc(x['ar']) for x in alerts[:5]]
    if not (cards or team or att): return None
    note = 'الرصيد بالسالب: غالبا لم يُسجّل الرصيد الافتتاحي للصندوق أو البنك، أو سُجّلت مدفوعات أكثر من المقبوضات. راجعه من «القيود اليومية» أو «الأرصدة الافتتاحية».' if float(d['cash']) < 0 else None
    wa, we = span_ar(d['from'], d['to'])
    return html_mail('ملخصك الأسبوعي', 'Your weekly summary', name, wa, we, cards, team, att, note)

# ---- the owner's weekly digest (0168): an analysis per department, full in Arabic and in English ----
def _n(x): return float(x or 0)
def _chg(c, p):
    c, p = _n(c), _n(p)
    return None if p == 0 else round((c - p) / abs(p) * 100)
def _num(x): return '{:,.0f}'.format(_n(x)) if _n(x) == int(_n(x)) else '{:,.2f}'.format(_n(x))
PK = {  # report kind: (title AR, title EN), (previous AR, previous EN), (this AR, this EN), file name stem
  'week': (('ملخصك الأسبوعي', 'Your weekly summary'), ('الأسبوع الماضي', 'last week'), ('هذا الأسبوع', 'This week'), ('التقرير-الأسبوعي', 'Weekly-report')),
  'month': (('التقرير الشهري', 'Monthly report'), ('الشهر السابق', 'the previous month'), ('هذا الشهر', 'This month'), ('التقرير-الشهري', 'Monthly-report')),
  'quarter': (('التقرير الربعي', 'Quarterly report'), ('الربع السابق', 'the previous quarter'), ('هذا الربع', 'This quarter'), ('التقرير-الربعي', 'Quarterly-report')),
  'half': (('التقرير النصف سنوي', 'Half-year report'), ('النصف السابق', 'the previous half-year'), ('هذا النصف', 'This half-year'), ('التقرير-النصف-سنوي', 'Half-year-report')),
  'year': (('التقرير السنوي', 'Annual report'), ('السنة السابقة', 'the previous year'), ('هذه السنة', 'This year'), ('التقرير-السنوي', 'Annual-report')),
  'custom': (('تقرير الفترة', 'Period report'), ('الفترة السابقة', 'the previous period'), ('هذه الفترة', 'This period'), ('تقرير-الفترة', 'Period-report'))}
def pk(dg): return PK.get(dg.get('kind') or 'week', PK['week'])
DG = {  # label: (Arabic, English)
  'fin': ('المالية', 'Finance'), 'sales': ('المبيعات والعملاء', 'Sales and customers'), 'stock': ('المشتريات والمخزون', 'Purchasing and inventory'),
  'hr': ('الموارد البشرية', 'Human resources'), 'proj': ('المشاريع', 'Projects'), 'sum': ('الخلاصة', 'In short'), 'att': ('يحتاج انتباهك', 'Needs your attention'),
  'this': ('هذا الأسبوع', 'This week'), 'last': ('الأسبوع الماضي', 'Last week'), 'chg': ('التغير', 'Change'),
  'title': ('ملخصك الأسبوعي', 'Your weekly summary'), 'for': ('لمنشأة', 'for'), 'open': ('افتح وعد للتفاصيل', 'Open Waad for details'),
  'stop': ('لإيقاف هذا الملخص: إعدادات المنشأة ← «الملخص الأسبوعي بالإيميل».', 'To stop this summary: company settings → weekly e-mail summary.'),
  'note': ('كل الأرقام من بيانات منشأتك في وعد، والتوقعات تقديرات للتخطيط.', 'All figures come from your company\'s data in Waad; forecasts are estimates for planning.')}
def digest_sections(dg):
    c, p = dg['cur'], dg['prev']; S = []   # section: (key, rows[(ar, en, cur, prev, kind, good_up)], notes[(ar, en)])
    if 'fin' in dg:
        f = dg['fin']; pr, pp = _n(f['rev']) - _n(f['exp']), _n(f['rev_prev']) - _n(f['exp_prev']); notes = []
        if f.get('top_expense'): notes.append(('أكبر بند مصروف: %s (%s)' % (f['top_expense']['name'], '{m}' + str(f['top_expense']['amount'])), 'Largest expense: %s (%s)' % (f['top_expense']['name'], '{m}' + str(f['top_expense']['amount']))))
        if _n(f['payable_7']): notes.append(('مستحق للموردين خلال 7 أيام: {m}%s' % f['payable_7'], 'Due to suppliers within 7 days: {m}%s' % f['payable_7']))
        if f.get('low_week'): notes.append(('⚠ السيولة المتوقعة تقل عن الرواتب بعد %s أسبوع' % f['low_week'], '⚠ Expected cash falls below payroll in week %s' % f['low_week']))
        if _n(c['cash']) < 0: notes.append(('رصيد الصندوق والبنك بالسالب: غالبا لم يُسجّل الرصيد الافتتاحي أو سُجّلت مدفوعات أكثر من المقبوضات.', 'Cash and bank is negative: the opening balance is probably missing, or more was paid than received.'))
        S.append(('fin', [('الإيرادات', 'Revenue', f['rev'], f['rev_prev'], 'm', True), ('المصروفات', 'Expenses', f['exp'], f['exp_prev'], 'm', False), ('صافي الربح', 'Net profit', pr, pp, 'm', True),
            ('المحصّل من العملاء', 'Collected from customers', c['collected'], p['collected'], 'm', True), ('المدفوع', 'Paid out', c['paid_out'], p['paid_out'], 'm', False),
            ('رصيد الصندوق والبنك الآن', 'Cash and bank now', c['cash'], None, 'm', True), ('مستحق على العملاء', 'Owed by customers', f['receivable'], None, 'm', None),
            ('منها متأخر', 'Of which overdue', c['overdue'], None, 'm', False)], notes))
    if 'sales' in dg:
        x = dg['sales']; notes = []
        avg, avgp = (_n(c['sales']) / c['sales_n'] if c['sales_n'] else 0), (_n(p['sales']) / p['sales_n'] if p['sales_n'] else 0)
        if x.get('top_customer'): notes.append(('أكبر عميل هذا الأسبوع: %s ({m}%s)' % (x['top_customer']['name'], x['top_customer']['amount']), 'Top customer this week: %s ({m}%s)' % (x['top_customer']['name'], x['top_customer']['amount'])))
        if x.get('top_item'): notes.append(('الأكثر مبيعا: %s (%s وحدة)' % (x['top_item']['name'], _num(x['top_item']['qty'])), 'Best seller: %s (%s units)' % (x['top_item']['name'], _num(x['top_item']['qty']))))
        if x['stopped']: notes.append(('عملاء توقفوا عن الشراء على غير عادتهم: %d' % x['stopped'], 'Customers who stopped buying unusually: %d' % x['stopped']))
        S.append(('sales', [('المبيعات', 'Sales', c['sales'], p['sales'], 'm', True), ('عدد الفواتير', 'Invoices', c['sales_n'], p['sales_n'], 'n', True), ('متوسط الفاتورة', 'Average invoice', avg, avgp, 'm', True),
            ('عملاء جدد', 'New customers', x['new_customers'], None, 'n', True), ('عروض أسعار (المقبول)', 'Quotes (accepted)', '%d (%d)' % (x['quotes'], x['quotes_won']), None, 't', None),
            ('فرص جديدة', 'New leads', x['leads_new'], None, 'n', True), ('قيمة الفرص المفتوحة', 'Open pipeline', x['pipeline'], None, 'm', None)], notes))
    if 'stock' in dg:
        x = dg['stock']; notes = []
        if x['running_out_n']: notes.append(('تنفد خلال أسبوعين: ' + '، '.join('%s (%s يوم)' % (i['name'], i['days']) for i in x['running_out']), 'Running out within two weeks: ' + ', '.join('%s (%s days)' % (i['name'], i['days']) for i in x['running_out'])))
        if x['late_po']: notes.append(('أوامر شراء تأخر وصولها: %d' % x['late_po'], 'Purchase orders arriving late: %d' % x['late_po']))
        S.append(('stock', [('المشتريات', 'Purchases', x['purchases'], x['purchases_prev'], 'm', None), ('قيمة المخزون', 'Stock value', x['stock_value'], None, 'm', None),
            ('منها راكد', 'Of which slow-moving', x['slow_value'], None, 'm', False), ('أصناف تنفد خلال أسبوعين', 'Items running out in 2 weeks', x['running_out_n'], None, 'n', False)], notes))
    if 'hr' in dg:
        x = dg['hr']; notes = []
        if x.get('payroll'): notes.append(('مسير هذا الشهر: %s، صافي {m}%s' % ({'draft': 'مسودة لم يُعتمد', 'approved': 'معتمد', 'paid': 'مصروف'}.get(x['payroll']['status'], ''), x['payroll']['net'] or 0),
                                          'This month\'s payroll: %s, net {m}%s' % ({'draft': 'draft, not approved', 'approved': 'approved', 'paid': 'paid'}.get(x['payroll']['status'], ''), x['payroll']['net'] or 0)))
        if x['attrition_high']: notes.append(('موظفون مؤشر تركهم للعمل مرتفع: %d' % x['attrition_high'], 'Employees with a high leaving indicator: %d' % x['attrition_high']))
        if x['probation_ending']: notes.append(('فترات تجربة تنتهي خلال 30 يوما: %d' % x['probation_ending'], 'Probation periods ending within 30 days: %d' % x['probation_ending']))
        xp = x.get('expat') or {}
        if xp.get('non_saudi'): notes.append(('غير السعوديين: %d، إقامات ورخص تنتهي خلال 30 يوما أو منتهية: %d، خارج المملكة الآن: %d' % (xp['non_saudi'], xp.get('iqama_30') or 0, xp.get('abroad') or 0),
                                             'Non-Saudis: %d, iqamas / work permits expiring within 30 days or expired: %d, abroad now: %d' % (xp['non_saudi'], xp.get('iqama_30') or 0, xp.get('abroad') or 0)))
        if _n(xp.get('renewals_12m')): notes.append(('تجديد الإقامات ورخص العمل خلال 12 شهرا: {m}%s' % xp['renewals_12m'], 'Iqama and work permit renewals in the next 12 months: {m}%s' % xp['renewals_12m']))
        # 0304: Nitaqat's weighted ratio (owner_report nit_pct), the raw share only when it is missing
        sp = x.get('nit_pct') if x.get('nit_pct') is not None else (round(100 * x['saudi'] / x['staff']) if x['staff'] else 0)
        S.append(('hr', [('الموظفون على رأس العمل', 'Staff in service', x['staff'], None, 'n', None), ('نسبة نطاقات (الموزونة)', 'Nitaqat weighted ratio', '%s%%' % sp, None, 't', None),
            ('أيام حضور', 'Days present', c['present_days'], p['present_days'], 'n', True), ('حضور متأخر', 'Late arrivals', c['late'], p['late'], 'n', False),
            ('في إجازة', 'On leave', c['on_leave'], p['on_leave'], 'n', None), ('انضم / غادر', 'Joined / left', '%d / %d' % (c['joined'], c['left']), None, 't', None),
            ('وظائف شاغرة', 'Open positions', x['openings'], None, 'n', None), ('طلبات بانتظار الاعتماد', 'Requests awaiting approval', c['pending'], None, 'n', False)], notes))
    if 'proj' in dg:
        x = dg['proj']
        S.append(('proj', [('مشاريع نشطة', 'Active projects', x['active'], None, 'n', None), ('ساعات العمل المسجلة', 'Hours logged', x['hours'], x['hours_prev'], 'n', True),
            ('متوقع تأخرها', 'Likely late', x['late'], None, 'n', False), ('متوقع تجاوز ميزانيتها', 'Likely over budget', x['over'], None, 'n', False)], []))
    return S
def rv_lines(rv, L):   # 0347: one line for the targets, one for the tasks: the rest is in the file
    rv = rv or {}; out = []; g = rv.get('goals') or []; t = rv.get('tasks') or []
    if g:
        off = sum(1 for x in g if x['st'] == 'off')
        out.append(('الأهداف: %d من %d على المسار%s' % (sum(1 for x in g if x['st'] == 'ok'), len(g), '، و%d خارجه' % off if off else ''), 'Targets: %d of %d on track%s' % (sum(1 for x in g if x['st'] == 'ok'), len(g), ', %d off it' % off if off else ''))[L])
    late = sum(1 for x in t if x.get('late'))
    if late: out.append(('مهام متأخرة كُلّف بها من التقرير: %d' % late, 'Late tasks given from the report: %d' % late)[L])
    return out
def digest_insights(dg, L):   # the top lines of the summary, in language L (0 = Arabic, 1 = English)
    c, p, out = dg['cur'], dg['prev'], []
    ch = _chg(c['sales'], p['sales']); prv = pk(dg)[1]
    if not _n(c['sales']) and _n(p['sales']): out.append((('لا توجد مبيعات في هذه الفترة (%s: {m}%s)' % (prv[0], p['sales'])), ('No sales in this period (%s: {m}%s)' % (prv[1], p['sales'])))[L])
    elif ch is not None and abs(ch) >= 5: out.append((('المبيعات %s %d%% عن %s' % ('ارتفعت' if ch > 0 else 'انخفضت', abs(ch), prv[0])), ('Sales %s %d%% on %s' % ('rose' if ch > 0 else 'fell', abs(ch), prv[1])))[L])
    elif _n(c['sales']): out.append((('المبيعات قريبة من %s' % prv[0]), ('Sales were close to %s' % prv[1]))[L])
    ly = dg.get('ly')
    if ly and _n(ly['sales']):
        cy = _chg(c['sales'], ly['sales'])
        if cy is not None: out.append((('مقارنة بنفس الفترة من العام الماضي: المبيعات %s %d%%' % ('أعلى' if cy >= 0 else 'أقل', abs(cy))), ('Against the same period last year, sales are %d%% %s' % (abs(cy), 'higher' if cy >= 0 else 'lower')))[L])
    if 'fin' in dg:
        pr = _n(dg['fin']['rev']) - _n(dg['fin']['exp'])
        if _n(dg['fin']['rev']) or _n(dg['fin']['exp']): out.append((('صافي الربح {m}%s' % pr if pr >= 0 else 'الخسارة {m}%s' % -pr), ('Net profit {m}%s' % pr if pr >= 0 else 'Loss {m}%s' % -pr))[L])
    if _n(c['sales']) and _n(c['collected']): out.append((('حصّلت ما يعادل %d%% من مبيعات الفترة' % round(100 * _n(c['collected']) / _n(c['sales']))), ('You collected the equivalent of %d%% of the period\'s sales' % round(100 * _n(c['collected']) / _n(c['sales']))))[L])
    if _n(c['overdue']): out.append((('فواتير متأخرة على العملاء: %d بمبلغ {m}%s' % (c['overdue_n'], c['overdue'])), ('Overdue customer invoices: %d, {m}%s' % (c['overdue_n'], c['overdue'])))[L])
    if 'hr' in dg and (c['present_days'] or p['present_days']):
        lr = round(100 * c['late'] / c['present_days']) if c['present_days'] else 0
        out.append((('لا تأخر في الحضور: %s يوم حضور كلها في الموعد' % _num(c['present_days']), 'No late arrivals: all %s days present were on time' % _num(c['present_days'])) if not c['late'] and c['present_days']
                    else ('التأخر في الحضور %d%% من أيام الحضور (%d يوما)' % (lr, c['late']), 'Late arrivals: %d%% of days present (%d days)' % (lr, c['late'])))[L])
    return out[:6] + rv_lines(dg.get('rv'), L)
def digest_html(name, dg):
    c = dg['cur']; wa, we = span_ar(c['from'], c['to'])
    def mny(v): return sar(v)
    def fill(t): return re.sub(r'\{m\}(-?[\d.]+)', lambda m: mny(m.group(1)), hesc(t))
    def block(L):
        dirn, al = ('rtl', 'right') if L == 0 else ('ltr', 'left')
        F = "font-family:'IBM Plex Sans Arabic','Segoe UI',Tahoma,Arial,sans-serif"
        ins = digest_insights(dg, L)
        h = '<div dir="%s" style="text-align:%s;%s">' % (dirn, al, F)
        h += '<div style="color:#142039;font-size:22px;font-weight:700">%s %s «%s»</div><div style="color:#6B7280;font-size:14px;margin:4px 0 14px">%s</div>' % (pk(dg)[0][L], DG['for'][L], hesc(name), hesc((wa, we)[L]))
        if ins: h += ('<div style="background:#142039;color:#fff;border-radius:12px;padding:14px 18px;margin-bottom:14px"><div style="color:#C9B27B;font-weight:700;margin-bottom:6px">%s</div>%s</div>'
                      % (DG['sum'][L], ''.join('<div style="padding:3px 0;font-size:14px">• %s</div>' % fill(x).replace('sar.png', 'sar-white.png') for x in ins)))
        for key, rows, notes in digest_sections(dg):
            tr_ = ''
            for r in rows:
                cur, prev, kind, good = r[2], r[3], r[4], r[5]
                v = mny(cur) if kind == 'm' else hesc(cur if kind == 't' else _num(cur))
                pv = '' if prev is None else (mny(prev) if kind == 'm' else _num(prev))
                ch = None if prev is None or kind == 't' else _chg(cur, prev)
                col = '#6B7280' if ch is None or ch == 0 or good is None else ('#2E7D32' if (ch > 0) == good else '#C62828')
                chs = '' if ch is None else '<span style="color:%s;white-space:nowrap">%s %d%%</span>' % (col, '▲' if ch > 0 else '▼' if ch < 0 else '■', abs(ch))
                red = kind == 'm' and _n(cur) < 0
                tr_ += ('<tr><td style="padding:7px 8px;border-top:1px solid #EEF0F3;color:#374151">%s</td><td style="padding:7px 8px;border-top:1px solid #EEF0F3;font-weight:700;color:%s;white-space:nowrap">%s</td>'
                        '<td style="padding:7px 8px;border-top:1px solid #EEF0F3;color:#6B7280;white-space:nowrap">%s</td><td style="padding:7px 8px;border-top:1px solid #EEF0F3">%s</td></tr>') % (r[L], '#C62828' if red else '#142039', v, pv, chs)
            nt = ''.join('<div style="padding:3px 0;color:#4B5563;font-size:13px">◂ %s</div>' % fill(n[L]) if L == 0 else '<div style="padding:3px 0;color:#4B5563;font-size:13px">▸ %s</div>' % fill(n[L]) for n in notes)
            h += ('<div style="background:#fff;border:1px solid #E6E8EC;border-radius:12px;padding:12px 14px;margin-bottom:12px"><div style="color:#142039;font-weight:700;font-size:16px;border-inline-start:4px solid #C9B27B;padding-inline-start:8px;margin-bottom:6px">%s</div>'
                  '<table role="presentation" width="100%%" cellspacing="0" cellpadding="0" style="font-size:14px"><tr style="color:#9CA3AF;font-size:12px"><td style="padding:2px 8px"></td><td style="padding:2px 8px">%s</td><td style="padding:2px 8px">%s</td><td style="padding:2px 8px">%s</td></tr>%s</table>%s</div>') % (DG[key][L], pk(dg)[2][L], pk(dg)[1][L].capitalize() if L else pk(dg)[1][L], DG['chg'][L], tr_, nt)
        att = []
        if c['pending']: att.append(('طلبات بانتظار اعتمادك: %d' % c['pending'], 'Requests waiting for your approval: %d' % c['pending']))
        if c['contracts_due']: att.append(('عقود تنتهي قريبا أو انتهت ولم تجدد: %d' % c['contracts_due'], 'Contracts ending soon or not renewed: %d' % c['contracts_due']))
        if c['expiring']: att.append(('مستندات موظفين تنتهي خلال 30 يوما: %d' % c['expiring'], 'Employee documents expiring within 30 days: %d' % c['expiring']))
        att += [('🔮 ' + a['ar'], '🔮 ' + a['en']) for a in (dg.get('alerts') or [])[:5]]
        if att: h += ('<div style="background:#FBF8F1;border:1px solid #EADFC3;border-radius:12px;padding:12px 16px;margin-bottom:12px"><div style="color:#8A6D1F;font-weight:700;margin-bottom:4px">%s</div>%s</div>'
                      % (DG['att'][L], ''.join('<div style="padding:3px 0;font-size:14px">● %s</div>' % hesc(a[L]) for a in att)))
        h += '<div style="text-align:center;margin:18px 0 6px"><a href="%s" style="background:#1B6CC9;color:#fff;text-decoration:none;font-weight:700;padding:12px 28px;border-radius:8px;display:inline-block">%s</a></div>' % (APP, DG['open'][L])
        h += '<div style="color:#9CA3AF;font-size:12px;margin-top:10px">%s<br>%s</div></div>' % (DG['note'][L], DG['stop'][L])
        return h
    return ('<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>%s</title></head>'
      '<body style="margin:0;padding:0;background:#F4F5F7"><table role="presentation" width="100%%" cellspacing="0" cellpadding="0" style="background:#F4F5F7"><tr><td align="center" style="padding:24px 10px">'
      '<table role="presentation" width="640" cellspacing="0" cellpadding="0" style="max-width:640px;width:100%%;background:#F9FAFB;border-radius:16px;overflow:hidden;border:1px solid #E6E8EC">'
      '<tr><td style="background:#142039;padding:16px 22px;border-bottom:3px solid #C9B27B"><table role="presentation" width="100%%"><tr>'
      '<td dir="rtl" style="color:#fff;font-size:20px;font-weight:700;font-family:Tahoma,Arial,sans-serif"><img src="%slogo-mail.png" width="34" height="34" alt="" style="vertical-align:middle;border:0;border-radius:8px;margin-inline-end:10px">وعد · Waad</td>'
      '<td align="left" style="color:#C9B27B;font-size:13px;font-family:Tahoma,Arial,sans-serif">العربية ↓ English</td></tr></table></td></tr>'
      '<tr><td style="padding:22px 18px 8px">%s</td></tr><tr><td style="padding:0 18px"><div style="border-top:2px dashed #E6E8EC;margin:10px 0"></div></td></tr>'
      '<tr><td style="padding:14px 18px 22px">%s</td></tr>'
      '<tr><td style="padding:12px 22px;background:#142039;color:#C9B27B;font-size:12px;text-align:center;font-family:Tahoma,Arial,sans-serif">شركة وعد لتقنية المعلومات · Waad Information Technology Company</td></tr>'
      '</table></td></tr></table></body></html>') % (hesc(pk(dg)[0][0]), IMG, block(0), block(1))
def digest_text(name, dg):
    c = dg['cur']; wa, we = span_ar(c['from'], c['to']); out = []
    def fill(t, L): return re.sub(r'\{m\}(-?[\d.]+)', lambda m: ('%s ريال' if L == 0 else 'SAR %s') % money(m.group(1)), t)
    for L in (0, 1):
        out.append('%s %s «%s»، %s' % (pk(dg)[0][L], DG['for'][L], name, (wa, we)[L])); out.append('')
        ins = digest_insights(dg, L)
        if ins: out.append(DG['sum'][L] + ':'); out += ['• ' + fill(x, L) for x in ins]; out.append('')
        for key, rows, notes in digest_sections(dg):
            out.append('■ ' + DG[key][L])
            for r in rows:
                v = (fill('{m}%s' % r[2], L) if r[4] == 'm' else str(r[2] if r[4] == 't' else _num(r[2])))
                pv = '' if r[3] is None else ' (%s: %s)' % (pk(dg)[1][L], fill('{m}%s' % r[3], L) if r[4] == 'm' else _num(r[3]))
                out.append('  - %s: %s%s' % (r[L], v, pv))
            out += ['  ' + fill(n[L], L) for n in notes]; out.append('')
        out.append('%s: %s' % (DG['open'][L], APP)); out.append(DG['stop'][L]); out.append('\n— — —\n')
    return '\n'.join(out)

# ---- the weekly digest as two PDF files (Arabic, English): a summary page, then a page per department ----
_PW = None
def pdf_ready():   # Chromium only on the day a digest is due (a minute or two to install on the runner)
    global _PW
    if _PW is not None: return _PW
    try:
        subprocess.run([sys.executable, '-m', 'pip', 'install', '--break-system-packages', '-q', 'playwright==1.49.1'], check=True, capture_output=True, timeout=300)
        subprocess.run([sys.executable, '-m', 'playwright', 'install', '--with-deps', 'chromium'], check=True, capture_output=True, timeout=600)
        _PW = True
    except Exception as e:
        print('::warning::PDF engine not ready:', type(e).__name__); _PW = False
    return _PW
def _sar_font():
    try:
        css = open(os.path.join(os.path.dirname(__file__), '..', '..', 'app', 'src', 'style.css'), encoding='utf-8').read()
        i = css.index('WaadSAR'); m = re.search(r"url\(['\"]?(data:[^)'\"]+)", css[max(0, i - 300):i + 5000]); return m.group(1)
    except Exception: return ''
def _logo():
    try:
        import base64; return 'data:image/png;base64,' + base64.b64encode(open(os.path.join(os.path.dirname(__file__), '..', '..', 'site', 'app', 'icon-192.png'), 'rb').read()).decode()
    except Exception: return ''
def pdf_of(pg):   # clickable contents and links, plus bookmarks in the PDF reader's side panel (outline) when the engine offers them
    try: return pg.pdf(landscape=True, format='A4', print_background=True, prefer_css_page_size=True, outline=True, tagged=True)
    except TypeError: return pg.pdf(landscape=True, format='A4', print_background=True, prefer_css_page_size=True)
def digest_pdfs(name, dg, co=''):
    if not pdf_ready(): return []
    from playwright.sync_api import sync_playwright
    out = []
    try:
        with sync_playwright() as p:
            b = p.chromium.launch()
            for L in (0, 1):
                ins = [re.sub(r'\{m\}(-?[\d.]+)', lambda x: report_pdf.M(x.group(1)), hesc(t)) for t in digest_insights(dg, L)]
                html = report_pdf.report_html(name, dg, L, ins, _logo(), _sar_font(), time.strftime('%Y-%m-%d', time.gmtime(time.time() + 3 * 3600)), APP, co)
                pg = b.new_page(); pg.set_content(html, wait_until='networkidle', timeout=60000); pg.evaluate('document.fonts.ready')
                out.append(('%s-%s.pdf' % (pk(dg)[3][L], dg['cur']['from']), pdf_of(pg)))
            b.close()
    except Exception as e:
        print('::warning::PDF not made:', type(e).__name__); return []
    return out
def digest_mail_text(name, dg, link='', secs=None):   # the e-mail body that goes with the two PDF files
    c = dg['cur']; wa, we = span_ar(c['from'], c['to'])
    def fill(t, L): return re.sub(r'\{m\}(-?[\d.]+)', lambda m: ('%s ريال' if L == 0 else 'SAR %s') % money(m.group(1)), t)
    who = (['أرسل لك مالك المنشأة هذه الأقسام: ' + '، '.join(sec_name(x, dg)[0] for x in secs if sec_name(x, dg)[0]), ''], ['The company owner sends you these sections: ' + ', '.join(sec_name(x, dg)[1] for x in secs if sec_name(x, dg)[1]), '']) if secs else ([], [])
    kt = [report_pdf.rep_title(dg.get('kind') or 'week', report_pdf.sec_names(secs, dg.get('df')), x) for x in (0, 1)]
    fl = dg.get('filters') or {}   # 0304: a manager's report held to his branch / department says so
    scope = ([('الفرع: ' + fl['branch_name']) if fl.get('branch_name') else '', ('القسم: ' + fl['dept_name']) if fl.get('dept_name') else ''],
             [('Branch: ' + fl['branch_name']) if fl.get('branch_name') else '', ('Department: ' + fl['dept_name']) if fl.get('dept_name') else ''])
    who = (who[0] + ([' · '.join(x for x in scope[0] if x), ''] if any(scope[0]) else []), who[1] + ([' · '.join(x for x in scope[1] if x), ''] if any(scope[1]) else []))
    ar = ['السلام عليكم،', '', 'مرفق %s لمنشأة «%s» عن الفترة %s، في ملفين بالعربية والإنجليزية، بلوحة تحليل لكل قسم.' % (kt[0], name, wa), ''] + who[0] + ['باختصار:'] + ['• ' + fill(x, 0) for x in digest_insights(dg, 0)] + \
         ['', 'افتح التقرير التفاعلي (اختر الفترة والفرع والقسم): %s' % (link or APP + '#/report'), 'لإيقاف التقارير أو اختيار ما يصلك: إعدادات المنشأة ← «تقارير الإدارة بالإيميل».' if not secs else 'لإيقافه: اطلب من مالك المنشأة.', '', 'فريق وعد']
    en = ['Hello,', '', 'Attached is the %s for «%s», %s, in two files (Arabic and English) with a dashboard per department.' % (kt[1], name, we), ''] + who[1] + ['In short:'] + ['• ' + fill(x, 1) for x in digest_insights(dg, 1)] + \
         ['', 'Open the interactive report (choose the period, branch and department): %s' % (link or APP + '#/report'), 'To stop reports or choose which you receive: company settings → management reports by e-mail.' if not secs else 'To stop it, ask the company owner.', '', 'The Waad team']
    return '\n'.join(ar) + '\n\n— — —\n\n' + '\n'.join(en)

SEC_N = {'exec': ('لوحة الإدارة التنفيذية', 'Executive dashboard'), 'hr': ('الموارد البشرية', 'Human resources'), 'fin': ('المالية', 'Finance'), 'sales': ('المبيعات', 'Sales'),
         'purch': ('المشتريات', 'Purchasing'), 'stock': ('المخزون', 'Inventory'), 'proj': ('المشاريع', 'Projects'), 'forecast': ('التنبيهات التنبؤية', 'Predictive alerts'), **{k: (a, e) for k, a, e, _ in report_pdf.OTHER_DEPTS}}
def sec_name(k, dg):   # a built-in section, or a department the company added (0346)
    v = (dg.get('df') or {}).get(k) or {}
    return SEC_N.get(k) or (v.get('ar') or '', v.get('en') or v.get('ar') or '')
def zdg(dg):   # a figure left out of a manager's report (report_pick) reads as 0
    for k in ('cur', 'prev', 'ly', 'y', 'y_prev', 'mtd', 'mtd_prev'):
        if isinstance(dg.get(k), dict): dg[k] = report_pdf.Z(dg[k])
    if isinstance(dg.get('series'), list): dg['series'] = [report_pdf.Z(x) for x in dg['series']]
    return dg

# ---------- the executive daily brief (0344): the conclusion first, then the figures with what they compare to, the team in counts, what
# waits for a decision (worst first, each with its page) and the week ahead. No staff names and no amounts in the subject line.
AR_D = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد']
EN_D = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']
def cnt_ar(x, one, two, few, many):   # 1 طلب واحد · 2 طلبان · 3–10 طلبات · 11+ طلبا · 100 طلب
    x = int(x or 0); r = x % 100
    return one if x == 1 else two if x == 2 else '%s %s' % ('{:,}'.format(x), few if 3 <= r <= 10 else many if r >= 11 else one.split(' ')[0])
def en_n(x, one, many=None): x = int(x or 0); return '%s %s' % ('{:,}'.format(x), one if x == 1 else many or one + 's')
def days_ar(x): return cnt_ar(x, 'يوم واحد', 'يومان', 'أيام', 'يوما') if x else 'اليوم'
def whole(x): v = float(x or 0); return '{:,.0f}'.format(v) if abs(v) >= 1000 or v == int(v) else money(v)
def sar0(x): return sar(x).replace('>' + money(x) + '<', '>' + whole(x) + '<')
def rate(a, b): return ('%.1f' % (100.0 * a / b)).rstrip('0').rstrip('.') + '%' if b else '0%'

# the departments of the reports (0345), in the order of the page: (key, ar, en, its page, which of its figures leads)
DEPTS = [('sales', 'المبيعات', 'Sales', '#/dash/sales', 1), ('fin', 'المالية', 'Finance', '#/dash/finance', 0), ('purch', 'المشتريات', 'Purchasing', '#/porders', 0),
         ('stock', 'المخزون', 'Inventory', '#/items', 0), ('hr', 'الموارد البشرية', 'Human resources', '#/hrdash', 0), ('recruit', 'التوظيف', 'Recruitment', '#/recruit', 0), ('train', 'التدريب', 'Training', '#/training', 0), ('mfg', 'التصنيع والجودة', 'Manufacturing and quality', '#/mfg', 1), ('proj', 'المشاريع', 'Projects', '#/projects', 0), ('cs', 'خدمة العملاء', 'Customer service', '#/csdash', 2),
         ('it', 'تقنية المعلومات', 'IT', '#/it', 2), ('legal', 'الشؤون القانونية', 'Legal', '#/legal', 0), ('grc', 'الحوكمة والمخاطر', 'Governance and risk', '#/grc', 1), ('adm', 'الشؤون الإدارية', 'Administration', '#/mgroffice', 0)]
def report_groups(secs, skip=None):
    """one report for each department a manager gets, never two in one; purchasing and inventory stand under finance, so its report carries them (owner 2026-12-24).
    skip (0386): the departments the owner gave times of their own; the report of the one above leaves them to their own day"""
    if not secs or 'exec' in secs: return [secs]
    keys = [x[0] for x in DEPTS]; out, left = [], [x for x in secs if x != 'forecast']
    for top in ('fin', 'hr'):   # 0348: recruitment and training under HR, in the same way
        if top in left: g_ = [top] + [k for k, v in report_pdf.SUBS.items() if v == top and k not in (skip or ())]; out.append(g_); left = [x for x in left if x not in g_]
    out += [[x] for x in sorted(left, key=lambda x: (keys.index(x) if x in keys else 99, x))]
    if 'forecast' in secs: out = [out[0] + ['forecast']] + out[1:] if out else [['forecast']]
    return out
DAY_DEPT = {'#/bankmatch': 'fin', '#/purchases': 'fin', '#/dunning': 'fin', '#/predict/finance': 'fin', '#/predict/sales': 'sales', '#/predict/stock': 'stock', '#/predict/projects': 'proj'}   # an item without a department of its own
TODO_MAX = 8   # the owner's page keeps the first eight; the table of departments counts them all

def day_brief(name, d, secs=None):
    """everything the daily brief says, as data: used by the designed e-mail, its plain text and the subject. None when there is nothing to say"""
    ok = lambda s_: secs is None or 'exec' in secs or s_ in secs
    y, yp, mods, nx = d['y'], d['y_prev'], d.get('modules') or [], d.get('next') or {}
    m, mp = d.get('mtd') or {}, d.get('mtd_prev') or {}
    Y, M, D = map(int, str(d['day']).split('-')); wd = datetime.date(Y, M, D).weekday()
    o = dict(name=name, day=str(d['day']), wd=(AR_D[wd], EN_D[wd]), date=span_ar(str(d['day']), str(d['day'])), kpis=[], todo=[], ahead=[], say=[], att=None, still=False)
    fin_, sal_ = ok('fin'), ok('sales') and 'sales' in mods
    moved = _n(y.get('sales')) or _n(y.get('collected')) or _n(y.get('paid_out'))
    vs_ar, vs_en = 'عن %s الماضي' % o['wd'][0], 'on last %s' % o['wd'][1]
    def kpi(key, ar, en, good, sub_ar=None, sub_en=None):
        ch = _chg(y.get(key), yp.get(key)) if key != 'cash' else None
        mt = (_n(m.get(key)), _chg(m.get(key), mp.get(key))) if key in m else None
        o['kpis'].append(dict(key=key, ar=ar, en=en, v=_n(y.get(key)), ch=ch, good=good, vs=(vs_ar, vs_en), mtd=mt, sub=(sub_ar, sub_en)))
    if sal_: kpi('sales', 'المبيعات', 'Sales', True, cnt_ar(y.get('sales_n'), 'فاتورة واحدة', 'فاتورتان', 'فواتير', 'فاتورة') if y.get('sales_n') else None, en_n(y.get('sales_n'), 'invoice') if y.get('sales_n') else None)
    if fin_ or ok('sales'): kpi('collected', 'المحصّل من العملاء', 'Collected', True)
    if fin_:
        kpi('paid_out', 'المدفوع', 'Paid out', None)
        net = _n(y.get('collected')) - _n(y.get('paid_out')); kpi('cash', 'رصيد الصندوق والبنك', 'Cash and bank', None, 'صافي حركة اليوم ' if net else None, 'Net movement of the day ' if net else None); o['kpis'][-1]['net'] = net
    if o['kpis'] and not moved:
        o['still'] = True; o['kpis'] = [k for k in o['kpis'] if k['key'] == 'cash']
        o['say'].append(('لم تُسجَّل مبيعات ولا تحصيل ولا مدفوعات في هذا اليوم.', 'No sales, collections or payments were recorded.'))
    elif sal_:
        c = _chg(y.get('sales'), yp.get('sales'))
        if not _n(y.get('sales')): o['say'].append(('لم تُسجَّل مبيعات في هذا اليوم.', 'No sales were recorded.'))
        elif c is None: o['say'].append(('سُجّلت مبيعات من %s.' % cnt_ar(y['sales_n'], 'فاتورة واحدة', 'فاتورتين', 'فواتير', 'فاتورة'), 'Sales came from %s.' % en_n(y['sales_n'], 'invoice')))
        elif abs(c) < 3: o['say'].append(('المبيعات بمستوى %s الماضي.' % o['wd'][0], 'Sales were level with last %s.' % o['wd'][1]))
        else: o['say'].append(('المبيعات %s من %s الماضي بنسبة %d%%.' % ('أعلى' if c > 0 else 'أقل', o['wd'][0], abs(c)), 'Sales were %d%% %s last %s.' % (abs(c), 'above' if c > 0 else 'below', o['wd'][1])))
    # the team
    at = d.get('att'); bad_team = False
    if ok('hr') and at:
        ex, ms, lv = int(at['expected']), int(at['missing']), int(at['on_leave']); pr = max(0, ex - ms); lt = min(int(at['late']), pr)
        if not ex:
            o['att'] = dict(off=True); h = d.get('holiday')
            o['say'].append(('كان اليوم إجازة رسمية (%s).' % h, 'It was an official holiday (%s).' % h) if h else ('كان يوم راحة.', 'It was a day off.'))
        else:
            bad_team = 100.0 * ms / ex >= 10 and ms >= 2
            o['att'] = dict(off=False, ex=ex, ms=ms, lv=lv, pr=pr, lt=lt, depts=[x for x in at.get('by_dept') or []], more=max(0, int(at.get('depts_n') or 0) - len(at.get('by_dept') or [])))
            # told as it is: never against another day (owner 2026-12-24)
            if pr: o['say'].append(('نسبة الحضور %s، %s.' % (rate(pr, ex), 'ولم يغب أحد' if not ms else 'وغاب %s من %s' % ('{:,}'.format(ms), '{:,}'.format(ex))), 'Attendance was %s, %s.' % (rate(pr, ex), 'nobody absent' if not ms else '%s of %s absent' % ('{:,}'.format(ms), '{:,}'.format(ex)))))
    # what waits for a decision: (level 2 urgent / 1 follow up, title ar, detail ar, title en, detail en, page)
    T = o['todo']; dot = ' · '
    if o['att'] and not o['att']['off'] and not o['att']['pr']:
        T.append((1, 'لم يسجّل أي موظف حضوره', '%s متوقعون. تأكد من عمل البصمة أو التسجيل من الجوال' % '{:,}'.format(o['att']['ex']), 'No employee clocked in', '%s expected. Check the time clock or the phone check-in' % '{:,}'.format(o['att']['ex']), '#/att/day/' + o['day']))
    if fin_ and _n(y.get('cash')) < 0:
        T.append((2, 'رصيد الصندوق والبنك بالسالب', 'غالبا لم يُسجّل الرصيد الافتتاحي، أو سُجّلت مدفوعات أكثر من المقبوضات', 'Cash and bank is negative', 'the opening balance is probably missing, or more was paid than received', '#/bankmatch'))
    if ok('hr') and nx.get('docs_expired'):
        T.append((2, 'مستندات موظفين منتهية (%s)' % '{:,}'.format(nx['docs_expired']), 'إقامات أو جوازات أو رخص تحتاج تجديدا', 'Expired staff documents (%s)' % '{:,}'.format(nx['docs_expired']), 'residence permits, passports or licences to renew', '#/docs'))
    if fin_ and nx.get('bills_late_n'):
        T.append((2, 'مستحقات موردين متأخرة', [cnt_ar(nx['bills_late_n'], 'فاتورة واحدة', 'فاتورتان', 'فواتير', 'فاتورة'), ('m', nx['bills_late'])], 'Overdue supplier bills', [en_n(nx['bills_late_n'], 'bill'), ('m', nx['bills_late'])], '#/purchases'))
    if (fin_ or ok('sales')) and y.get('overdue_n'):
        od = int(d.get('overdue_oldest') or 0); pt = int(d.get('overdue_parties') or 0)
        T.append((2 if od > 60 else 1, 'فواتير عملاء متأخرة السداد', [cnt_ar(y['overdue_n'], 'فاتورة واحدة', 'فاتورتان', 'فواتير', 'فاتورة'), ('m', y['overdue'])] + ([cnt_ar(pt, 'عميل واحد', 'عميلان', 'عملاء', 'عميلا')] if pt else []) + (['أقدمها %s' % days_ar(od)] if od else []),
                  'Overdue customer invoices', [en_n(y['overdue_n'], 'invoice'), ('m', y['overdue'])] + ([en_n(pt, 'customer')] if pt else []) + (['oldest %s' % en_n(od, 'day')] if od else []), '#/dunning'))
    pend, pbk = int(d.get('pending') or 0), d.get('pending_by_kind') or {}
    if fin_ and not ok('hr'): pbk = {k: v for k, v in pbk.items() if k in ('advance', 'expense')}; pend = sum(pbk.values())   # finance decides the money requests, not the leaves
    if (ok('hr') or fin_) and pend:
        od = int(d.get('pending_oldest') or 0) if ok('hr') else 0; kb = sorted(pbk.items(), key=lambda x: -x[1]); rest = sum(v for _, v in kb[4:])
        ks = lambda L: ('، ' if L == 0 else ', ').join(['%s %d' % (report_pdf.REQ.get(k, (k, k))[L], v) for k, v in kb[:4]] + ([('أخرى %d' if L == 0 else 'other %d') % rest] if rest else []))
        T.append((2 if od >= 7 else 1, 'طلبات تنتظر الاعتماد (%s)' % '{:,}'.format(pend), [ks(0)] + (['أقدمها منذ %s' % days_ar(od)] if od else []), 'Requests awaiting approval (%s)' % '{:,}'.format(pend), [ks(1)] + (['oldest %s' % en_n(od, 'day')] if od else []), '#/approvals'))
    if ok('forecast') or secs is None:
        for a in d.get('alerts') or []:
            (ta, _, da), (te, _, de) = str(a['ar']).partition(': '), str(a['en']).partition(': ')
            if da.strip().isdigit(): ta, da, te, de = '%s (%s)' % (ta, da.strip()), '', '%s (%s)' % (te, da.strip()), ''   # a bare count sits in the title
            T.append((2 if a.get('lvl') == 'bad' else 1, ta, da, te, de, a.get('url') or '#/home'))
    T[:] = [x + (DAY_DEPT.get(x[5], 'hr' if ok('hr') else 'fin'),) for x in T]
    df = d.get('df') or {}; whole = secs is None or 'exec' in secs
    depts = DEPTS + [(k, v.get('ar') or '', v.get('en') or v.get('ar') or '', '#/dash/departments', 1) for k, v in sorted(df.items(), key=lambda x: str(x[1].get('ar'))) if k.startswith('d:')]   # 0346: the departments the company added
    # 0346: whoever nears or passes the absence limits of Labor Law art. 80(7) is named, with what to do about him
    o['absence'] = [x for x in d.get('absence') or [] if ok('hr') or ('d:' + str(x.get('dept_id')) in (secs or []) and (df.get('d:' + str(x.get('dept_id'))) or {}).get('camps') is None)]   # marketing's report has no attendance in it
    if ok('hr'):
        for lv, rows, ar_, en_ in ((2, [x for x in o['absence'] if x['lv'] == 2], 'غياب بلغ حد الإنذار النظامي (%d)', 'Absence that reached the legal warning limit (%d)'), (1, [x for x in o['absence'] if x['lv'] == 1 and x['level'] != 'never'], 'غياب يقترب من حد الإنذار (%d)', 'Absence nearing the warning limit (%d)'),
                                   (1, [x for x in o['absence'] if x['level'] == 'never'], 'موظفون بلا أي تسجيل حضور (%d)', 'Staff with no attendance on record (%d)')):
            if rows: T.append((lv, ar_ % len(rows), '، '.join(x['name'] for x in rows[:3]) + ('، وغيرهم' if len(rows) > 3 else ''), en_ % len(rows), ', '.join(x.get('name_en') or x['name'] for x in rows[:3]) + (' and others' if len(rows) > 3 else ''), '#/absence', 'hr'))
    for k, *_ in depts:
        if not whole and k not in secs: continue   # a manager gets his own departments only, whatever the data holds
        for i in (df.get(k) or {}).get('t') or []:
            old = int(i.get('old') or 0)
            if whole and k.startswith('d:') and i['url'] in ('#/absence', '#/docs', '#/approvals'): continue   # already in the company-wide lines
            T.append((int(i['lv']), '%s (%s)' % (i['ar'], '{:,}'.format(i['n'])), 'أقدمها منذ %s' % days_ar(old) if old else '', '%s (%s)' % (i['en'], '{:,}'.format(i['n'])), 'oldest %s' % en_n(old, 'day') if old else '', i['url'], k))
    T.sort(key=lambda x: -x[0])
    # a manager gets the cards of his departments; the owner one line for each department
    mine = [x for x in depts if whole or x[0] in secs]; o['groups'], o['table'] = [], []
    o['title'] = None if whole else report_pdf.sec_names(secs, df); o['sub'] = not whole and ('fin' in secs or 'hr' in secs)
    if not whole and len(mine) <= 3:
        for k, a_, e_, u, _ in mine:
            ks_ = [dict(key='df', ar=x['ar'], en=x['en'], v=_n(x['v']), ch=_chg(x['v'], x['p']) if x.get('p') is not None else None, good=x.get('g'), vs=(vs_ar, vs_en), mtd=None, sub=(None, None), money=bool(x.get('m'))) for x in (df.get(k) or {}).get('k') or []]
            if ks_: o['groups'].append((a_, e_, ks_, k))
    else:
        for k, a_, e_, u, lead in mine:
            its = [x for x in T if x[6] == k]; h_ = None; own = ((df.get(k) or {}).get('k') or []) if k.startswith('d:') else []
            if own and (df.get(k) or {}).get('lead') is not None: x = own[int(df[k]['lead'])]; h_ = (x['ar'], x['en'], _n(x['v']), bool(x.get('m'))); its = [(int(i['lv']),) for i in (df[k].get('t') or [])]
            elif len(own) > 1: h_ = ('حضر %d من %d' % (_n(own[1]['v']), _n(own[0]['v'])), '%d of %d present' % (_n(own[1]['v']), _n(own[0]['v'])), '', None); its = [(int(i['lv']),) for i in (df[k].get('t') or [])]
            elif k == 'sales' and sal_: h_ = ('مبيعات اليوم', 'Sales of the day', _n(y.get('sales')), True)
            elif k == 'fin' and fin_: h_ = ('المحصّل اليوم', 'Collected', _n(y.get('collected')), True)
            elif k == 'hr' and o['att'] and not o['att']['off']: h_ = ('الحضور', 'Attendance', rate(o['att']['pr'], o['att']['ex']), None)
            elif (df.get(k) or {}).get('k'): x = df[k]['k'][lead]; h_ = (x['ar'], x['en'], _n(x['v']), bool(x.get('m')))
            if h_ or its: o['table'].append(dict(sub=k in report_pdf.SUBS and any(x['k'] == report_pdf.SUBS[k] for x in o['table']), k=k, ar=a_, en=e_, url=u, head=h_, urgent=sum(1 for x in its if x[0] == 2), follow=sum(1 for x in its if x[0] == 1)))
        if len(o['table']) < 2: o['table'] = []
    # the week ahead
    if nx.get('holiday') and ok('hr'):
        h = nx['holiday']; hy = datetime.date(*map(int, str(h['day']).split('-'))); o['ahead'].append(('إجازة رسمية: %s، %s %d %s' % (h['name'], AR_D[hy.weekday()], hy.day, AR_M[hy.month - 1]), 'Official holiday: %s, %s %d %s' % (h['name'], EN_D[hy.weekday()], hy.day, EN_M[hy.month - 1])))
    if fin_ and nx.get('bills_n'): o['ahead'].append(([cnt_ar(nx['bills_n'], 'فاتورة مورد واحدة تستحق', 'فاتورتا موردين تستحقان', 'فواتير موردين تستحق', 'فاتورة مورد تستحق') + ' خلال 7 أيام', ('m', nx['bills'])], [en_n(nx['bills_n'], 'supplier bill') + ' due within 7 days', ('m', nx['bills'])]))
    if ok('hr') and nx.get('leave'): o['ahead'].append(('%s خلال 7 أيام' % cnt_ar(nx['leave'], 'إجازة واحدة تبدأ', 'إجازتان تبدآن', 'إجازات تبدأ', 'إجازة تبدأ'), '%s starting within 7 days' % en_n(nx['leave'], 'leave')))
    if ok('hr') and nx.get('docs'): o['ahead'].append(('%s خلال 30 يوما' % cnt_ar(nx['docs'], 'مستند موظف واحد ينتهي', 'مستندان لموظفين ينتهيان', 'مستندات موظفين تنتهي', 'مستند موظف ينتهي'), '%s expiring within 30 days' % en_n(nx['docs'], 'staff document')))
    rl_ = [rv_lines(d.get('rv'), x) for x in (0, 1)]; o['say'] += [(a + '.', b + '.') for a, b in zip(*rl_)] if T or moved or o['att'] else []
    if not (moved and o['kpis']) and not T and not (o['att'] and not o['att']['off']) and not any(k['v'] for g in o['groups'] for k in g[2]): return None
    urgent = sum(1 for x in T if x[0] == 2)
    o['state'] = 2 if urgent else 1 if T or bad_team else 0
    if T:
        w = cnt_ar(len(T), 'بند واحد يحتاج متابعتك', 'بندان يحتاجان متابعتك', 'بنود تحتاج متابعتك', 'بندا يحتاج متابعتك'); o['count'] = (w, en_n(len(T), 'item needs', 'items need') + ' your attention')
        o['say'].append((w + ('، منها %s.' % cnt_ar(urgent, 'بند عاجل', 'بندان عاجلان', 'بنود عاجلة', 'بندا عاجلا') if urgent and urgent < len(T) else '، وهو عاجل.' if urgent == 1 and len(T) == 1 else '، وكلها عاجلة.' if urgent else '.'), o['count'][1] + (', %d urgent.' % urgent if urgent else '.')))
    else: o['count'] = None; o['say'].append(('لا يوجد ما ينتظر قرارك.', 'Nothing waits for your decision.'))
    return o

def day_title(o, L=0): return report_pdf.rep_title('day', o.get('title'), L)
def day_subject(o): return 'وعد | ' + day_title(o) + ' · %s · %s %s%s' % (o['name'], o['wd'][0], o['date'][0], ' · ' + o['count'][0] if o['count'] else '')

def day_html(o, link='', owner=True, logo=False, files=True):
    """the e-mail is the brief: the state of the day, four figures, the three most pressing items, then the file and the interactive report"""
    NAVY, GOLD, INK, MUT, LINE, BLUE = '#142039', '#C9B27B', '#1F2937', '#6B7280', '#E6E8EC', '#1B6CC9'
    F = "font-family:'IBM Plex Sans Arabic','Segoe UI',Tahoma,Arial,sans-serif"
    ST = [('#1E7A4C', '#EAF5EF', 'الوضع مستقر', 'On track'), ('#8A6D1F', '#FBF6E9', 'يحتاج متابعة', 'Needs follow-up'), ('#B3261E', '#FCEEED', 'يحتاج تدخلك', 'Needs action')]
    sc, sb, sl, sle = ST[o['state']]
    num_ = lambda t: '<span dir="ltr" style="unicode-bidi:isolate">%s</span>' % t
    ks = (o['kpis'] + [k for g in o['groups'] for k in g[2]])[:4]; a = o['att']
    cells = []
    for k in ks:
        col = MUT if k['good'] is None or not k['ch'] else '#1E7A4C' if (k['ch'] > 0) == k['good'] else '#B3261E'
        cells.append((k['ar'], '#B3261E' if k['v'] < 0 else NAVY, sar0(k['v']) if k.get('money', True) else num_(whole(k['v'])), '' if k['ch'] is None else '<span style="color:%s;font-weight:700">%s</span>' % (col, num_('%s %d%%' % ('▲' if k['ch'] > 0 else '▼' if k['ch'] < 0 else '■', abs(k['ch']))))))
    if a and not a['off'] and a['pr'] and len(cells) < 4: cells.append(('الحضور', NAVY, num_(rate(a['pr'], a['ex'])), '<span style="color:%s">%s</span>' % (MUT, 'غياب %d' % a['ms']) if a['ms'] else ''))
    if a and not a['off'] and a['pr'] and len(cells) == 1: cells += [('لم يسجلوا حضورا', NAVY, num_('{:,}'.format(a['ms'])), ''), ('متأخرون', NAVY, num_('{:,}'.format(a['lt'])), ''), ('في إجازة', NAVY, num_('{:,}'.format(a['lv'])), '')]
    cell = lambda c, w: '<td width="%s" valign="top" style="padding:5px"><div style="background:#fff;border:1px solid %s;border-radius:10px;padding:11px 14px"><div style="color:%s;font-size:12px">%s</div><div style="color:%s;font-size:19px;font-weight:700;margin-top:3px">%s</div><div style="font-size:12px;margin-top:3px;min-height:16px">%s</div></div></td>' % (w, LINE, MUT, hesc(c[0]), c[1], c[2], c[3] or '&nbsp;')
    grid = ''.join('<tr>%s</tr>' % (''.join(cell(c, '50%') for c in cells[n:n + 2]) if n + 1 < len(cells) else cell(cells[n], '100%" colspan="2')) for n in range(0, len(cells), 2))
    top = o['todo'][:3]; more = len(o['todo']) - len(top)   # counts only: names stay in the attached report and in Waad (owner 2026-12-24)
    part = lambda x: hesc(x) if isinstance(x, str) else ' · '.join(sar0(v[1]) if isinstance(v, tuple) else hesc(v) for v in x[:2])
    items = ''.join('<tr><td width="14" valign="top" style="padding:7px 0;color:%s;font-size:12px">●</td><td style="padding:7px 0;font-size:14px;color:%s"><a href="%s" style="color:%s;text-decoration:none;font-weight:700">%s</a>%s</td></tr>' % ('#B3261E' if x[0] == 2 else '#C9973A', INK, hesc(APP + x[5]), INK, hesc(x[1]),
        ' <span style="color:%s;font-size:13px">%s</span>' % (MUT, part(x[2])) if x[2] and not isinstance(x[2], str) else '') for x in top)
    badge = co_badge(o['name'], logo)
    return ('<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>%s</title></head><body style="margin:0;padding:0;background:#F1F3F6;%s"><div style="display:none;max-height:0;overflow:hidden">%s</div>'
        '<table role="presentation" width="100%%" cellspacing="0" cellpadding="0" style="background:#F1F3F6"><tr><td align="center" style="padding:20px 8px"><table role="presentation" width="600" cellspacing="0" cellpadding="0" style="max-width:600px;width:100%%;background:#fff;border-radius:14px;overflow:hidden;border:1px solid %s">'
        % (hesc(day_title(o)), F, hesc(o['count'][0] if o['count'] else 'لا يوجد ما ينتظر قرارك'), LINE)
        + '<tr><td style="background:%s;border-bottom:3px solid %s;padding:16px 20px"><table role="presentation" width="100%%" cellspacing="0" cellpadding="0"><tr><td width="1" style="padding-left:14px"><div style="background:#fff;border-radius:10px;padding:5px">%s</div></td><td><div style="color:#fff;font-size:18px;font-weight:700">%s</div><div style="color:%s;font-size:13px;margin-top:2px">%s · %s %s</div></td><td align="left" width="96"><img src="%slogo-mail-w.png" width="84" alt="وعد Waad" style="display:block;width:84px;height:auto;border:0"></td></tr></table></td></tr>'
        % (NAVY, GOLD, badge, hesc(o['name']), GOLD, hesc(day_title(o)), o['wd'][0], o['date'][0], IMG)
        + '<tr><td dir="rtl" style="padding:18px 20px 6px"><div style="background:%s;border-radius:10px;border-right:4px solid %s;padding:12px 16px"><b style="color:%s;font-size:14px">%s</b><div style="color:%s;font-size:14px;line-height:1.8;margin-top:2px">%s</div></div>' % (sb, sc, sc, sl, INK, hesc(' '.join(x for x, _ in o['say'])))
        + ('<table role="presentation" width="100%%" cellspacing="0" cellpadding="0" style="margin-top:12px">%s</table>' % grid if grid else '')
        + ('<div style="color:%s;font-size:15px;font-weight:700;margin:18px 2px 4px">الأهم الآن</div><table role="presentation" width="100%%" cellspacing="0" cellpadding="0">%s</table>%s' % (NAVY, items, '<div style="color:%s;font-size:13px;margin:4px 2px 0">%s في %s</div>' % (MUT, cnt_ar(more, 'وبند آخر', 'وبندان آخران', 'بنود أخرى', 'بندا آخر'), 'الملف المرفق' if files else 'التقرير التفاعلي') if more > 0 else '') if top else '')
        + '<div style="text-align:center;margin:22px 0 6px"><a href="%s" style="background:%s;color:#fff;text-decoration:none;font-weight:700;font-size:15px;padding:12px 30px;border-radius:8px;display:inline-block">افتح التقرير التفاعلي</a></div>' % (hesc(link or APP), BLUE)
        + ('<div style="text-align:center;color:%s;font-size:13px;margin:10px 0 12px">📎 التحليل بالرسوم في الملف المرفق، بالعربية والإنجليزية</div>' % MUT if files else '<div style="height:10px"></div>')
        + '</td></tr><tr><td dir="ltr" style="padding:14px 20px;border-top:1px solid %s;background:#FAFBFC;font-size:13px;line-height:1.7;text-align:left;color:#4B5563"><b style="color:%s">%s · %s, %s · <span style="color:%s">%s</span></b><br>%s%s</td></tr>' % (LINE, NAVY, hesc(day_title(o, 1)), o['wd'][1], o['date'][1], sc, sle, hesc(' '.join(x for _, x in o['say'])), ' The analysis with charts is attached.' if files else '')
        + '<tr><td dir="rtl" style="padding:12px 20px 16px;color:#8A919C;font-size:12px;line-height:1.8;border-top:1px solid %s">أُعدّ هذا التقرير في منصة وعد من بيانات منشأتكم حتى وقت الإرسال.<br>%s</td></tr></table></td></tr></table></body></html>' % (LINE, 'لإيقافه: إعدادات المنشأة ← «التقرير اليومي».' if owner else 'يصلك باختيار مالك المنشأة؛ لإيقافه اطلب منه.'))

def day_text(o, link='', files=True):
    P = lambda x, L: x if isinstance(x, str) else ' · '.join((whole(v[1]) + ' ريال' if L == 0 else 'SAR ' + whole(v[1])) if isinstance(v, tuple) else v for v in x[:2])
    ch = lambda k, L: '' if k['ch'] is None else ' (%s %d%% %s)' % ('▲' if k['ch'] > 0 else '▼' if k['ch'] < 0 else '■', abs(k['ch']), k['vs'][L])
    ks = (o['kpis'] + [k for g in o['groups'] for k in g[2]])[:4]; top = o['todo'][:3]; more = len(o['todo']) - len(top)
    A = [day_title(o) + ' لمنشأة «%s»' % o['name'], '%s %s' % (o['wd'][0], o['date'][0]), '', ' '.join(a for a, _ in o['say'])]; E = [day_title(o, 1) + ' · «%s»' % o['name'], '%s, %s' % (o['wd'][1], o['date'][1]), '', ' '.join(b for _, b in o['say'])]
    if ks:
        A += [''] + ['• %s: %s%s%s' % (k['ar'], whole(k['v']), ' ريال' if k.get('money', True) else '', ch(k, 0)) for k in ks]; E += [''] + ['• %s: %s%s%s' % (k['en'], 'SAR ' if k.get('money', True) else '', whole(k['v']), ch(k, 1)) for k in ks]
    if top:
        A += ['', 'الأهم الآن'] + ['• %s%s' % (x[1], ': ' + P(x[2], 0) if x[2] and not isinstance(x[2], str) else '') for x in top] + ([cnt_ar(more, 'وبند آخر', 'وبندان آخران', 'بنود أخرى', 'بندا آخر') + ' في ' + ('الملف المرفق' if files else 'التقرير التفاعلي')] if more > 0 else [])
        E += ['', 'Most pressing'] + ['• %s%s' % (x[3], ': ' + P(x[4], 1) if x[4] and not isinstance(x[4], str) else '') for x in top]
    return '\n'.join(A + ['', 'التقرير التفاعلي: ' + (link or APP)] + (['التحليل بالرسوم في الملف المرفق، بالعربية والإنجليزية.'] if files else []) + ['', 'أُعدّ في منصة وعد', '', '— — —', ''] + E + ['', 'Interactive report: ' + (link or APP)] + (['The analysis with charts is attached, in Arabic and English.'] if files else []))

def co_badge(name, logo):   # the company's logo, or its initial when it has none
    return ('<img src="cid:cologo" height="44" alt="%s" style="display:block;max-width:120px;max-height:44px;height:44px;width:auto;border:0">' % hesc(name)) if logo else '<div style="width:44px;height:44px;line-height:44px;text-align:center;color:#142039;font-size:20px;font-weight:700">%s</div>' % hesc(name.strip()[:1])

def day_pdfs(o, d, logo=''):
    """the analysis of the day as two PDF files (Arabic, English), with the company's logo; [] when the PDF engine is not there"""
    if not pdf_ready(): return []
    from playwright.sync_api import sync_playwright
    out = []
    try:
        with sync_playwright() as p:
            b = p.chromium.launch()
            for L in (0, 1):
                pg = b.new_page(); pg.set_content(report_pdf.day_report_html(o, d, L, _logo(), logo, _sar_font(), APP, day_title(o, L)), wait_until='networkidle', timeout=60000); pg.evaluate('document.fonts.ready')
                out.append((('التقرير-اليومي-%s.pdf', 'Daily-report-%s.pdf')[L] % o['day'], pdf_of(pg))); pg.close()
            b.close()
    except Exception as e:
        print('::warning::daily PDF not made:', type(e).__name__); return []
    return out

def day_mail(name, d, secs=None, link='', cid=None):
    """the daily report, sent at 00:00 Riyadh (0296) for the day that just ended: (text, html, subject, files, pictures) or None when there is nothing to say"""
    o = day_brief(name, d, secs)
    if not o: return None
    logo = co_logo(cid); pics = logo_pic(logo); files = day_pdfs(o, d, logo)
    return day_text(o, link, bool(files)), day_html(o, link, not secs, bool(pics), bool(files)), day_subject(o), files, pics

def digest_cover_html(name, dg, link='', secs=None, logo=False):
    """the designed e-mail that carries the two PDF files: right-to-left Arabic first, the headline figures, the summary, what is attached, the interactive report; then English"""
    c, p = dg['cur'], dg['prev']; kind = dg.get('kind') or 'week'
    title = [report_pdf.rep_title(kind, report_pdf.sec_names(secs, dg.get('df')), x) for x in (0, 1)]; vs = report_pdf.VS.get(kind, report_pdf.VS['week'])
    wa, we = span_ar(c['from'], c['to']); link = link or APP + '#/report'
    ok = lambda s_: secs is None or 'exec' in secs or s_ in secs
    F = "font-family:'IBM Plex Sans Arabic','Segoe UI',Tahoma,Arial,sans-serif"
    def chg(cur, prev, good=True):
        ch = _chg(cur, prev)
        if ch is None: return ''
        col = '#6B7280' if ch == 0 else ('#2E7D32' if (ch > 0) == good else '#C62828')
        return '<div style="color:%s;font-size:12px;margin-top:4px;white-space:nowrap">%s %d%%</div>' % (col, '▲' if ch > 0 else '▼' if ch < 0 else '■', abs(ch))
    cards = []   # (ar, en, value html, change html)
    if ok('sales') or ok('fin'):
        cards.append(('المبيعات', 'Sales', sar(c['sales']), chg(c['sales'], p['sales'])))
        cards.append(('المحصّل من العملاء', 'Collected', sar(c['collected']), chg(c['collected'], p['collected'])))
    if ok('fin'):
        f = dg.get('fin') or {}
        if f: pr = _n(f.get('rev')) - _n(f.get('exp')); cards.append(('صافي الربح' if pr >= 0 else 'الخسارة', 'Net profit' if pr >= 0 else 'Loss', sar(abs(pr)), ''))
        cards.append(('رصيد الصندوق والبنك', 'Cash and bank', sar(c['cash']), ''))
    if ok('hr') and dg.get('hr'):
        cards.append(('الموظفون على رأس العمل', 'Staff in service', '<b>%s</b>' % _num(dg['hr'].get('staff')), ''))
        cards.append(('أيام الحضور', 'Days present', '<b>%s</b>' % _num(c['present_days']), chg(c['present_days'], p['present_days'])))
    if secs and 'exec' not in secs:   # 0345: a manager of another department opens on his own figures
        for k in secs:
            if len(cards) >= 6 or k in ('sales', 'hr', 'fin'): continue
            for i in ((dg.get('df') or {}).get(k) or {}).get('k') or []: cards.append((i['ar'], i['en'], sar(i['v']) if i.get('m') else '<b>%s</b>' % _num(i['v']), chg(i['v'], i['p']) if i.get('p') is not None and i.get('g') is not None else ''))
    cards = cards[:6]
    def grid(L):
        cell = lambda x: ('<td width="33%%" valign="top" style="padding:5px"><div style="background:#fff;border:1px solid #E6E8EC;border-radius:12px;padding:12px 14px;text-align:%s">'
                          '<div style="color:#6B7280;font-size:12px">%s</div><div style="color:%s;font-size:17px;font-weight:700;margin-top:6px">%s</div>%s</div></td>') % (
            ('right', 'left')[L], hesc(x[L]), '#C62828' if x[0] == 'الخسارة' else '#142039', x[2], x[3])
        rows = [cards[i:i + 3] for i in range(0, len(cards), 3)]
        return ''.join('<tr>%s%s</tr>' % (''.join(cell(x) for x in r), '<td width="33%"></td>' * (3 - len(r))) for r in rows)
    def fill(t, L): return re.sub(r'\{m\}(-?[\d.]+)', lambda m: sar(m.group(1)), hesc(t)).replace('sar.png', 'sar.png')
    def block(L):
        d, al = ('rtl', 'right') if L == 0 else ('ltr', 'left')
        ins = digest_insights(dg, L)
        who = ''
        if secs: who = '<p style="margin:0 0 12px;color:#4B5563;font-size:14px">%s</p>' % hesc(('أرسل لك مالك المنشأة هذه الأقسام: ' + '، '.join(sec_name(x, dg)[0] for x in secs if sec_name(x, dg)[0])) if L == 0
                                                                                                  else ('The company owner sends you these sections: ' + ', '.join(sec_name(x, dg)[1] for x in secs if sec_name(x, dg)[1])))
        att = ('<table role="presentation" width="100%%" cellspacing="0" cellpadding="0" style="margin-top:14px"><tr><td style="background:#F4F5F7;border-radius:10px;padding:10px 14px;font-size:13px;color:#374151;text-align:%s">'
               '📎 %s</td></tr></table>') % (al, (('مرفق ملفان: التقرير بالعربية والإنجليزية، بلوحة تحليل لكل قسم ومقارنة ب%s.' % vs[0]) if L == 0
                                                    else ('Two files attached: the report in Arabic and in English, with a dashboard per department compared with %s.' % vs[1])))
        return ('<div dir="%s" style="text-align:%s;%s">'
                '<div style="color:#142039;font-size:21px;font-weight:700">%s</div>'
                '<div style="color:#6B7280;font-size:14px;margin:4px 0 14px">%s · %s</div>%s'
                '<table role="presentation" width="100%%" cellspacing="0" cellpadding="0" dir="%s">%s</table>'
                '%s%s'
                '<div style="text-align:center;margin:20px 0 6px"><a href="%s" style="background:#1B6CC9;color:#fff;text-decoration:none;font-weight:700;padding:12px 26px;border-radius:8px;display:inline-block">%s</a></div>'
                '<div style="text-align:center;color:#6B7280;font-size:12px">%s</div></div>') % (
            d, al, F, hesc(title[L]), '<bdi>%s</bdi>' % hesc(name), '<bdi>%s</bdi>' % hesc((wa, we)[L]), who, d, grid(L),
            ('<div style="background:#142039;color:#fff;border-radius:12px;padding:14px 18px;margin-top:14px;text-align:%s"><div style="color:#C9B27B;font-weight:700;margin-bottom:6px">%s</div>%s</div>' % (
                al, ('باختصار', 'In short')[L], ''.join('<div style="padding:3px 0;font-size:14px;line-height:1.6">• %s</div>' % fill(x, L).replace('sar.png', 'sar-white.png') for x in ins))) if ins else '',
            att, hesc(link), ('افتح التقرير التفاعلي', 'Open the interactive report')[L],
            ('اختر فيه الفترة والمقارنة والفرع والقسم', 'Choose the period, comparison, branch and department')[L])
    stop = ('لإيقاف التقارير أو اختيار ما يصلك: إعدادات المنشأة ← «تقارير الإدارة بالإيميل».' if not secs else 'يصلك هذا التقرير باختيار مالك المنشأة؛ لإيقافه اطلب منه.')
    stop_en = ('To stop reports or choose which you receive: company settings → management reports by e-mail.' if not secs else 'Sent at the company owner\'s choice; ask the owner to stop it.')
    return ('<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>%(t)s</title></head>'
      '<body style="margin:0;padding:0;background:#F4F5F7;%(F)s"><table role="presentation" width="100%%" cellspacing="0" cellpadding="0" style="background:#F4F5F7"><tr><td align="center" style="padding:24px 12px">'
      '<table role="presentation" width="620" cellspacing="0" cellpadding="0" style="max-width:620px;width:100%%;background:#F9FAFB;border-radius:16px;overflow:hidden;border:1px solid #E6E8EC">'
      '<tr><td style="background:#142039;padding:18px 22px;border-bottom:3px solid #C9B27B" dir="rtl"><table role="presentation" width="100%%"><tr>'
      '<td width="1" style="padding-left:14px"><div style="background:#fff;border-radius:10px;padding:5px">%(co)s</div></td><td style="text-align:right"><div style="color:#fff;font-size:18px;font-weight:700">%(name)s</div><div style="color:#C9B27B;font-size:13px;margin-top:2px">%(t)s</div></td>'
      '<td align="left" width="96"><img src="%(img)slogo-mail-w.png" width="84" alt="وعد Waad" style="display:block;width:84px;height:auto;border:0"></td></tr></table></td></tr>'
      '<tr><td style="padding:22px 20px 18px">%(ar)s</td></tr>'
      '<tr><td style="padding:20px 20px 18px;border-top:1px solid #E6E8EC">%(en)s</td></tr>'
      '<tr><td style="padding:14px 22px 20px;color:#9CA3AF;font-size:12px;line-height:1.7;border-top:1px solid #E6E8EC;text-align:right" dir="rtl">%(stop)s<br><span dir="ltr">%(stop_en)s</span><br>شركة وعد لتقنية المعلومات · Waad Information Technology Company</td></tr>'
      '</table></td></tr></table></body></html>') % {'t': hesc(title[0]), 'name': hesc(name), 'co': co_badge(name, logo), 'F': F, 'img': IMG, 'ar': block(0), 'en': block(1), 'stop': hesc(stop), 'stop_en': hesc(stop_en)}

def monthly_html(name, d, month):
    y, m = map(int, month.split('-')[:2]); cards = []
    if d['sales_n'] or float(d['sales']): cards.append(('المبيعات (%d فاتورة)' % d['sales_n'], 'Sales (%d invoices)' % d['sales_n'], sar(d['sales']), False))
    if float(d['collected']): cards.append(('المحصّل من العملاء', 'Collected', sar(d['collected']), False))
    if float(d['purchases']): cards.append(('المشتريات', 'Purchases', sar(d['purchases']), False))
    if float(d['paid_out']): cards.append(('المدفوع للموردين والمصروفات', 'Paid out', sar(d['paid_out']), False))
    pr = d.get('payroll')
    if pr: cards.append(('صافي الرواتب (%d موظف)' % pr['n'], 'Net payroll (%d staff)' % pr['n'], sar(pr['net']), False))
    team = []
    if d['staff'] or d['joined'] or d['left']: team.append('على رأس العمل: %d%s' % (d['staff'], (' (انضم %d، غادر %d)' % (d['joined'], d['left'])) if d['joined'] or d['left'] else ''))
    att = []
    if pr and pr['status'] not in ('approved', 'paid'): att.append('مسير رواتب الشهر لم يُعتمد بعد')
    elif not pr and d['staff']: att.append('لا يوجد مسير رواتب لهذا الشهر')
    if d['overdue_n']: att.append('فواتير متأخرة السداد: %d بمبلغ %s' % (d['overdue_n'], sar(d['overdue'])))
    if d['expiring']: att.append('مستندات موظفين تنتهي خلال 30 يوما: %d' % d['expiring'])
    if not (cards or team or att): return None
    return html_mail('تقرير الشهر', 'Monthly report', name, '%s %d' % (AR_M[m - 1], y), '%s %d' % (EN_M[m - 1], y), cards, team, att)

def monthly_body(name, d):
    L, E = [], []
    if d['sales_n'] or float(d['sales']):
        L.append('• المبيعات: %s ريال (عدد الفواتير %d)' % (money(d['sales']), d['sales_n'])); E.append('Sales: %d invoices, SAR %s' % (d['sales_n'], money(d['sales'])))
    if float(d['collected']): L.append('• المحصّل من العملاء: %s ريال' % money(d['collected'])); E.append('Collected: SAR %s' % money(d['collected']))
    if float(d['purchases']): L.append('• المشتريات: %s ريال' % money(d['purchases'])); E.append('Purchases: SAR %s' % money(d['purchases']))
    if float(d['paid_out']): L.append('• المدفوع للموردين والمصروفات: %s ريال' % money(d['paid_out'])); E.append('Paid out: SAR %s' % money(d['paid_out']))
    pr = d.get('payroll')
    if pr: L.append('• الرواتب: صافي %s ريال (عدد الموظفين %d)%s' % (money(pr['net']), pr['n'], '' if pr['status'] in ('approved', 'paid') else ' (المسير لم يُعتمد بعد)')); E.append('Payroll: SAR %s net for %d employees%s' % (money(pr['net']), pr['n'], '' if pr['status'] in ('approved', 'paid') else ' (not approved yet)'))
    elif d['staff']: L.append('• الرواتب: لا يوجد مسير لهذا الشهر'); E.append('Payroll: no run for this month')
    if d['overdue_n']: L.append('• فواتير متأخرة السداد: %s ريال (عددها %d)' % (money(d['overdue']), d['overdue_n'])); E.append('Overdue invoices: %d, SAR %s' % (d['overdue_n'], money(d['overdue'])))
    if d['staff'] or d['joined'] or d['left']:
        L.append('• الموظفون على رأس العمل: %d%s' % (d['staff'], (' (انضم %d، غادر %d)' % (d['joined'], d['left'])) if d['joined'] or d['left'] else ''))
        E.append('Staff: %d%s' % (d['staff'], (' (%d joined, %d left)' % (d['joined'], d['left'])) if d['joined'] or d['left'] else ''))
    if d['expiring']: L.append('• مستندات موظفين تنتهي خلال 30 يوما: %d' % d['expiring']); E.append('Employee documents expiring within 30 days: %d' % d['expiring'])
    if d['pending']: L.append('• طلبات بانتظار الاعتماد: %d' % d['pending']); E.append('Requests waiting for approval: %d' % d['pending'])
    if d.get('applicants'): L.append('• متقدمون جدد من صفحة الوظائف: %d' % d['applicants']); E.append('New applicants from the careers page: %d' % d['applicants'])
    if d.get('survey_answers'): L.append('• إجابات الاستبيانات: %d' % d['survey_answers']); E.append('Survey answers: %d' % d['survey_answers'])
    if d.get('onb_missing'): L.append('• موظفون جدد تنقصهم بيانات (عقد أو آيبان أو إقامة): %d. راجع «التهيئة والترحيب»' % d['onb_missing']); E.append('New hires missing a contract, IBAN or iqama: %d' % d['onb_missing'])
    if d.get('hc_pending'): L.append('• طلبات وظائف بانتظار الاعتماد في خطة القوى العاملة: %d' % d['hc_pending']); E.append('Position requests waiting for approval: %d' % d['hc_pending'])
    if d['zatca_bad']: L.append('• زاتكا: مستندات مرفوضة أو لم تُرسل (عددها %d). راجعها في المبيعات' % d['zatca_bad']); E.append('ZATCA: %d document(s) rejected or not sent' % d['zatca_bad'])
    if not L: return None   # nothing happened: no e-mail
    return ('السلام عليكم،\n\nملخص شهر %s لمنشأة «%s» من نظام وعد:\n\n%s\n\nللتفاصيل: %s\n'
            'لإيقاف هذا الملخص: إعدادات المنشأة ← «الملخص الشهري بالإيميل».\n\nفريق وعد\n\n— — —\n'
            'Your Waad summary for %s, «%s»:\n%s\nDetails: %s · To stop it: company settings → monthly e-mail summary.') % (
        d['month'], name, '\n'.join(L), APP, d['month'], name, '\n'.join(E), APP)

def monthly():
    rows = json.loads(psql("select coalesce(json_agg(x), '[]') from (select * from public.monthly_report_due()) x"))
    if not rows:
        print('monthly: none due'); return
    n = skip = 0
    for r in rows:
        if not r.get('email'): continue
        d = json.loads(psql("select public.monthly_report('%s', '%s-01')" % (r['company_id'], r['month'])))
        body = monthly_body(r['name'], d)
        if body is None or mail(r['email'], 'وعد: تقرير شهر %s · %s' % (r['month'], r['name']), body, monthly_html(r['name'], d, r['month'])):
            psql("update public.companies set monthly_report_sent = '%s' where id = '%s'" % (r['month'], r['company_id']))
            n += body is not None; skip += body is None
    print('monthly: sent %d, nothing to report %d, of %d due' % (n, skip, len(rows)))

# ---------- 6b. the weekly summary → each company's owner (Sunday or Monday) ----------
def weekly_body(name, d):
    L, E = [], []
    if d['sales_n'] or float(d['sales']): L.append('• المبيعات: %s ريال (عدد الفواتير %d)' % (money(d['sales']), d['sales_n'])); E.append('Sales: %d invoices, SAR %s' % (d['sales_n'], money(d['sales'])))
    if float(d['collected']): L.append('• المحصل من العملاء: %s ريال' % money(d['collected'])); E.append('Collected: SAR %s' % money(d['collected']))
    if float(d['paid_out']): L.append('• المدفوع للموردين والمصروفات: %s ريال' % money(d['paid_out'])); E.append('Paid out: SAR %s' % money(d['paid_out']))
    if float(d['cash']): L.append('• رصيد الصندوق والبنك الآن: %s ريال' % money(d['cash'])); E.append('Cash and bank now: SAR %s' % money(d['cash']))
    if d['overdue_n']: L.append('• فواتير متأخرة السداد: %s ريال (عددها %d)' % (money(d['overdue']), d['overdue_n'])); E.append('Overdue invoices: %d, SAR %s' % (d['overdue_n'], money(d['overdue'])))
    if d['present_days'] or d['late']: L.append('• الحضور: %d يوم حضور، منها %d بتأخير' % (d['present_days'], d['late'])); E.append('Attendance: %d days present, %d late' % (d['present_days'], d['late']))
    if d['on_leave']: L.append('• موظفون في إجازة خلال الأسبوع: %d' % d['on_leave']); E.append('Staff on leave during the week: %d' % d['on_leave'])
    if d['joined'] or d['left']: L.append('• انضم %d وغادر %d' % (d['joined'], d['left'])); E.append('%d joined, %d left' % (d['joined'], d['left']))
    if d['pending']: L.append('• طلبات بانتظار الاعتماد: %d' % d['pending']); E.append('Requests waiting for approval: %d' % d['pending'])
    if d['contracts_due']: L.append('• عقود تنتهي قريبا أو انتهت ولم تجدد: %d' % d['contracts_due']); E.append('Contracts ending soon or not renewed: %d' % d['contracts_due'])
    if d['expiring']: L.append('• مستندات موظفين تنتهي خلال 30 يوما: %d' % d['expiring']); E.append('Employee documents expiring within 30 days: %d' % d['expiring'])
    if not L: return None   # a quiet week: no e-mail
    return ('السلام عليكم،\n\nملخص أسبوع %s إلى %s لمنشأة «%s» من نظام وعد:\n\n%s\n\nللتفاصيل: %s\n'
            'لإيقاف هذا الملخص: إعدادات المنشأة ← «الملخص الأسبوعي بالإيميل».\n\nفريق وعد\n\n— — —\n'
            'Your Waad week %s to %s, «%s»:\n%s\nDetails: %s · To stop it: company settings → weekly e-mail summary.') % (
        d['from'], d['to'], name, '\n'.join(L), APP, d['from'], d['to'], name, '\n'.join(E), APP)

def weekly():
    rows = json.loads(psql("select coalesce(json_agg(x), '[]') from (select * from public.weekly_report_due()) x"))
    if not rows:
        print('weekly: none due'); return
    n = skip = 0
    for r in rows:
        if not r.get('email'): continue
        d = json.loads(psql("select public.weekly_report('%s', '%s')" % (r['company_id'], r['week_from'])))
        body = weekly_body(r['name'], d)   # None = a quiet week: no e-mail
        if body is not None:   # the owner's digest (0168): every department against last week, Arabic and English in full
            dg = json.loads(psql("select public.owner_digest('%s', '%s')" % (r['company_id'], r['week_from'])))
            pdfs = digest_pdfs(r['name'], dg, co_logo(r['company_id']))
            body = digest_mail_text(r['name'], dg) if pdfs else digest_text(r['name'], dg)
        if body is None or mail(r['email'], 'وعد: ملخصك الأسبوعي · %s | Your weekly summary' % r['name'], body, digest_cover_html(r['name'], dg, logo=bool(logo_pic(co_logo(r['company_id'])))) if pdfs else digest_html(r['name'], dg), pdfs, pics=logo_pic(co_logo(r['company_id'])) if pdfs else ()):   # always a designed part: plain text has no riyal sign (owner 2026-12-15)
            psql("update public.companies set weekly_report_sent = '%s' where id = '%s'" % (r['week_from'], r['company_id']))
            n += body is not None; skip += body is None
    print('weekly: sent %d, nothing to report %d, of %d due' % (n, skip, len(rows)))

def webhooks():
    # companies' webhooks (0156): each queued event is POSTed as JSON, signed with the endpoint's secret (HMAC-SHA256)
    rows = json.loads(psql("select coalesce(json_agg(x), '[]') from (select * from public.webhooks_due()) x"))
    ok = bad = 0
    for r in rows:
        body = json.dumps(r['payload'], ensure_ascii=False, separators=(',', ':')).encode('utf-8')
        ts = str(int(time.time()))
        sig = hmac.new(r['secret'].encode(), (ts + '.').encode() + body, hashlib.sha256).hexdigest()
        # WAD-08: https only, every resolved address public, connect to the vetted address, no redirects (webhook_send.py)
        st = webhook_send.post(r['url'], body, {'Content-Type': 'application/json', 'User-Agent': 'Waad-Webhooks/1',
              'X-Waad-Event': r['event'], 'X-Waad-Timestamp': ts, 'X-Waad-Signature': 'sha256=' + sig, 'X-Waad-Delivery': str(r['id'])}, timeout=10)
        good = 200 <= st < 300
        psql("select public.webhook_mark(%d, %d, %s)" % (int(r['id']), st, 'true' if good else 'false'))
        ok += good; bad += not good
    print('webhooks: %d delivered, %d failed of %d' % (ok, bad, len(rows)))

def report_schedules():
    # scheduled custom reports (0156): a link to the report, never its data
    rows = json.loads(psql("select coalesce(json_agg(x), '[]') from (select * from public.report_schedules_due()) x"))
    n = 0
    for r in rows:
        if not r.get('email'): continue
        link = '%s#/myreports/%s' % (APP, r['id'])
        body, html = letter('تقريرك «%s» جاهز' % r['name'], ['السلام عليكم ورحمة الله،', 'تقريرك المجدول في «%s» جاهز. يُفتح الرابط بعد تسجيل دخولك، ولا نرسل أرقام التقرير في البريد حفاظا على سرّيتها.' % r['company']],
            btn=(link, 'افتح التقرير'), footer='لإيقاف هذا البريد: افتح التقرير ← تعديل ← الإرسال بالبريد: بدون.',
            en=('Your report «%s» is ready' % r['name'], ['It opens after you sign in; we never put the report\'s figures in an e-mail.'], 'Open the report'))
        if mail(r['email'], 'تقريرك «%s» جاهز' % r['name'], body, html):
            psql("select public.report_schedule_sent('%s')" % r['id']); n += 1
    print('scheduled reports: %d e-mails of %d due' % (n, len(rows)))

def retention():
    # companies' data retention rules (0165): operational personal data past its period is removed (counts only in the public log)
    n = psql("select public.retention_run_all()")
    print('retention: %s companies with rules checked' % (n or '0'))

# 0333: every report sent is kept as it was sent (report_copy_make before the e-mail, report_copy_done after); a company may send its
# members a link to the kept copy instead of the PDF, and the owner's outside recipients get a private link or a PDF locked with a password
def copy_make(r, to_kind, ref, secs=None):
    q = "select public.report_copy_make('%s', '%s', '%s', '%s', %s, %s, %s, '%s', %s)" % (r['company_id'], r['kind'], r['from_date'], r['to_date'],
        "array[%s]::text[]" % ','.join(sqlq(x) for x in secs) if secs else 'null', "'%s'" % r['branch_id'] if r.get('branch_id') else 'null',
        "'%s'" % r['dept_id'] if r.get('dept_id') else 'null', to_kind, "'%s'" % ref if ref else 'null')
    try: return json.loads(psql(q))
    except Exception as e:
        print('::warning::report copy not kept:', type(e).__name__); return None
def copy_done(c, st, delivery=None):
    if not (c and c.get('id')): return
    try: psql("select public.report_copy_done('%s', '%s', %s)" % (c['id'], st, sqlq(delivery) if delivery else 'null'))
    except Exception as e: print('::warning::report copy not marked:', type(e).__name__)
def copy_link_mail(company, kind, frm, to, url, outsider=None, expires=None):
    """the e-mail that carries only a link to the kept copy: no figure leaves Waad in the e-mail"""
    kt = ('التقرير اليومي', 'daily report') if kind == 'day' else report_pdf.KT.get(kind, report_pdf.KT['week']); wa, we = span_ar(frm, to)
    if outsider:
        ar = ['السلام عليكم%s،' % ((' ' + outsider) if outsider else ''), 'أرسلت لكم منشأة «%s» %s عن الفترة %s. يفتح الرابط التقرير دون حساب في وعد، وهو خاص بكم فلا تشاركوه.' % (company, kt[0], wa)]
        if expires: ar.append('صلاحية الرابط حتى %s.' % str(expires)[:10])
        en = ('The %s of «%s»' % (kt[1], company), ['«%s» sends you its %s for %s. The link opens it without a Waad account; it is yours alone.' % (company, kt[1], we)] + (['The link works until %s.' % str(expires)[:10]] if expires else []), 'Open the report')
        foot = 'وصلكم هذا البريد لأن المنشأة أضافتكم مستلما لتقاريرها. لإيقافه تواصلوا مع المنشأة.'
    else:
        ar = ['السلام عليكم،', '%s لمنشأة «%s» عن الفترة %s جاهز. يُفتح بعد تسجيل دخولك، ولا نرسل أرقامه في البريد حفاظا على سرّيتها.' % (kt[0], company, wa)]
        en = ('Your %s is ready' % kt[1], ['The %s of «%s» for %s is ready. It opens after you sign in; its figures are not sent by e-mail.' % (kt[1], company, we)], 'Open the report')
        foot = 'لإرفاق الملف بدل الرابط: إعدادات المنشأة ← «تقارير الإدارة بالإيميل».'
    return letter('%s · %s' % (kt[0], company), ar, btn=(url, 'افتح التقرير'), footer=foot, en=en)
_PDFLOCK = None
def pdf_lock(data, pw):
    """the PDF locked with the password the owner set (AES-256); None when it cannot be made: the e-mail then carries the link, never an open file"""
    global _PDFLOCK
    if _PDFLOCK is None:
        try:
            subprocess.run([sys.executable, '-m', 'pip', 'install', '--break-system-packages', '-q', 'pypdf[crypto]==5.1.0'], check=True, capture_output=True, timeout=300); _PDFLOCK = True
        except Exception as e:
            print('::warning::PDF lock not ready:', type(e).__name__); _PDFLOCK = False
    if not _PDFLOCK: return None
    try:
        import io, secrets
        from pypdf import PdfReader, PdfWriter
        w = PdfWriter(); w.append(PdfReader(io.BytesIO(data)))
        w.encrypt(user_password=pw, owner_password=secrets.token_hex(16), algorithm='AES-256')
        out = io.BytesIO(); w.write(out); return out.getvalue()
    except Exception as e:
        print('::warning::PDF not locked:', type(e).__name__); return None

def reports():
    # management reports (0170, 0171): the owner's and each manager's (his sections only), daily to yearly when due, and any period asked for
    rows = json.loads(psql("select coalesce(json_agg(x), '[]') from (select * from public.reports_due()) x"))
    if not rows:
        print('reports: none due'); return
    n = skip = bad = 0; done = {}
    def one(r, part, parts):   # a recipient's row is marked once, after its last department
        key = (r['company_id'], r['kind'], r['from_date'], r.get('recipient_id'), r['request_id']); done.setdefault(key, []).append(part)
        if len(done[key]) == parts: mark_row(r, any(done[key]))   # one department that failed is not a reason to send the others again
    def mark_row(r, ok): psql("select public.reports_mark('%s', '%s', '%s', %s, %s, %s)" % (r['company_id'], r['kind'], r['from_date'], "'%s'" % r['request_id'] if r['request_id'] else 'null', 'true' if ok else 'false', "'%s'" % r['recipient_id'] if r.get('recipient_id') else 'null'))
    for r, secs, parts in [(r, g, len(gs)) for r in rows for gs in [report_groups(r.get('sections'), r.get('skip'))] for g in gs]:
        rid = r.get('recipient_id'); mark = lambda ok: one(r, ok, parts)
        if not r.get('email'): mark(False); bad += 1; continue
        link = APP + '#/report' + ('' if r['kind'] == 'day' else '?k=%s&f=%s&t=%s' % (r['kind'], r['from_date'], r['to_date']))
        # 0304: one call for every row: the owner's report, a manager's sections, his branch and his department (report_for)
        q = "public.report_for('%s', '%s', '%s', '%s', %s, %s, %s)" % (r['company_id'], r['kind'], r['from_date'], r['to_date'],
            "array[%s]::text[]" % ','.join(sqlq(x) for x in secs) if secs else 'null', "'%s'" % r['branch_id'] if r.get('branch_id') else 'null', "'%s'" % r['dept_id'] if r.get('dept_id') else 'null')
        # 0333: the copy is made with the report itself (report_copy_make calls report_for); without it the report is still sent
        c = copy_make(r, 'request' if r['request_id'] else 'member' if rid else 'owner', r['request_id'] or rid, secs)
        # 0358: what the owner hid from this person is taken out in the kept copy only: without the copy nothing is sent, the row stays failed and is tried again
        if not c and (rid or r['request_id']) and psql("select exists(select 1 from public.field_privacy where company_id = '%s')" % r['company_id']).strip().startswith('t'): mark(False); bad += 1; continue
        raw = c['data'] if c else json.loads(psql("select " + q))
        if r['kind'] == 'day':
            d = zdg(raw)
            link = APP + '#/report?k=day&f=%s&t=%s' % (r['from_date'], r['from_date'])
            res = day_brief(r['name'], d, secs) and (True if c and c.get('delivery') == 'link' else day_mail(r['name'], d, secs, link, r['company_id']))   # a company that sends links only makes no file
            if not res and r['request_id']:   # 0386: a trial copy was promised: a quiet day is told, not kept silent
                nm = report_pdf.sec_names(secs, d.get('df')) or [('كل الإدارات', 'All departments')]; kt = 'التقرير اليومي · %s · %s' % ('، '.join(x[0] for x in nm), r['name'])
                res = letter(kt, ['لا يوجد ما يُذكر في هذا اليوم (%s): لا حركة ولا شيء ينتظر المتابعة في هذه الإدارات. التقرير اليومي يصل في الأيام التي فيها ما يُذكر.' % r['from_date']], btn=(link, 'افتح التقرير'),
                             en=('Daily report · %s · %s' % (', '.join(x[1] for x in nm), r['name']), ['Nothing to report for this day (%s): no activity and nothing waiting in these departments. The daily report arrives on days with something to tell.' % r['from_date']], 'Open the report'))
            if not res: mark(True); copy_done(c, 'quiet'); skip += 1; continue
            elif c and c.get('delivery') == 'link' and res is True: res = copy_link_mail(r['name'], 'day', r['from_date'], r['to_date'], APP + '#/rptsent/' + c['id'])
            ok = mail_co(r['company_id'], r['email'], res[2] if len(res) > 2 else 'وعد: التقرير اليومي · %s | %s' % (r['name'], r['from_date']), res[0], res[1], res[3] if len(res) > 3 else (), pics=res[4] if len(res) > 4 else ())
            mark(ok); copy_done(c, 'sent' if ok else 'failed'); n += ok; bad += not ok; continue
        dg = zdg(raw)
        if not r['request_id'] and not rid and weekly_body(r['name'], dg['cur']) is None: mark(True); copy_done(c, 'quiet'); skip += 1; continue   # a quiet period: no e-mail
        subject = 'وعد: %s · %s | %s' % (report_pdf.rep_title(dg.get('kind') or 'week', report_pdf.sec_names(secs, dg.get('df')), 0), r['name'], span_ar(dg['cur']['from'], dg['cur']['to'])[0])
        if c and c.get('delivery') == 'link':   # 0333: a link to the kept copy, the figures stay in Waad
            body, html = copy_link_mail(r['name'], r['kind'], r['from_date'], r['to_date'], APP + '#/rptsent/' + c['id'])
            ok = mail_co(r['company_id'], r['email'], subject, body, html)
        else:
            pdfs = digest_pdfs(r['name'], dg, co_logo(r['company_id']))
            body = digest_mail_text(r['name'], dg, link, secs) if pdfs else digest_text(r['name'], dg)
            ok = mail_co(r['company_id'], r['email'], subject, body, digest_cover_html(r['name'], dg, link, secs, bool(logo_pic(co_logo(r['company_id'])))) if pdfs else digest_html(r['name'], dg), pdfs, pics=logo_pic(co_logo(r['company_id'])) if pdfs else ())
        mark(ok); copy_done(c, 'sent' if ok else 'failed'); n += ok; bad += not ok
    print('reports: sent %d, quiet %d, failed %d, of %d due' % (n, skip, bad, len(rows)))

def report_outsiders():
    # 0333: the owner's outside recipients (board, partners, auditor…): a private link to the kept copy, or the PDF locked with a password
    rows = json.loads(psql("select coalesce(json_agg(x), '[]') from (select * from public.report_outsiders_due()) x"))
    if not rows:
        print('outside reports: none due'); return
    n = bad = held = 0; boxes = {}
    for r in rows:
        # the owner's decision (2026-12-20): a company's e-mails leave from its own mailbox. Without a tested one nothing goes from Waad's:
        # the copy is kept with its private link (held) and the owner sends it from «التقارير المرسلة» himself
        if r['company_id'] not in boxes:
            try: boxes[r['company_id']] = json.loads(psql("select coalesce(public.company_mail_sender('%s')::text, 'null')" % r['company_id']) or 'null')
            except Exception as e: print('::warning::company mailbox not read:', type(e).__name__); boxes[r['company_id']] = None
        cs = boxes[r['company_id']]
        c = copy_make(r, 'outsider', r['outsider_id'])
        if not c: bad += 1; continue
        if not cs: copy_done(c, 'held', 'link'); held += 1; continue
        cs.setdefault('reply_to', '')
        dg = zdg(c['data']); kt = report_pdf.KT.get(r['kind'], report_pdf.KT['week'])
        subject = '%s · %s | %s' % (kt[0], r['company'], span_ar(r['from_date'], r['to_date'])[0])
        url = APP + '#/rl/' + c['token']; files = []; used = 'link'
        if c.get('delivery') == 'pdf_pw' and c.get('pw'):
            locked = [(fn, pdf_lock(b, c['pw'])) for fn, b in digest_pdfs(r['company'], dg, co_logo(r['company_id']) if r.get('company_id') else '')]
            if locked and all(b for _, b in locked): files = locked; used = 'pdf_pw'
        if files:
            body, html = letter('%s · %s' % (kt[0], r['company']), ['السلام عليكم %s،' % r['name'],
                'أرسلت لكم منشأة «%s» %s عن الفترة %s في ملفين (عربي وإنجليزي) محميين بكلمة مرور تصلكم من المنشأة مباشرة، لا من وعد.' % (r['company'], kt[0], span_ar(r['from_date'], r['to_date'])[0])],
                footer='وصلكم هذا البريد لأن المنشأة أضافتكم مستلما لتقاريرها. لإيقافه تواصلوا مع المنشأة.',
                en=('The %s of «%s»' % (kt[1], r['company']), ['Two password-protected files (Arabic and English); the company gives you the password directly, not Waad.'], None))
        else:
            body, html = copy_link_mail(r['company'], r['kind'], r['from_date'], r['to_date'], url, r['name'], c.get('expires'))
        try:
            ok = mail(r['email'], subject, body, html, files, s=cs)
            if ok: psql("select public.company_mail_mark('%s', 'ok', true)" % cs['company_id'])
        except Exception as e:   # the company's mailbox failed: never Waad's instead; tried again next run (five tries a period)
            ok = False; print('::warning::company mailbox failed:', type(e).__name__); psql("select public.company_mail_mark('%s', 'error')" % cs['company_id'])
        copy_done(c, 'sent' if ok else 'failed', used); n += ok; bad += not ok
    print('outside reports: sent %d, kept for the owner %d, failed %d, of %d due' % (n, held, bad, len(rows)))

def link_mails():
    # 0238/0239: the private links a company asked Waad to e-mail — a contract to sign, a board member's portal, a partner law firm's request (only counts are printed)
    rows = json.loads(psql("select public.mail_outbox_due()"))
    n = bad = 0
    for r in rows:
        p = r['payload']
        if r['kind'] == 'csign':
            url = APP + '#/csign/' + p['token']
            subject = 'عقد بانتظار توقيعك: %s' % p.get('title', '')
            body, html = letter('عقد بانتظار توقيعك', ['السلام عليكم%s،' % ((' ' + p['name']) if p.get('name') else ''),
                'أرسلت لكم «%s» العقد التالي لمراجعته وتوقيعه إلكترونيا. يفتح الرابط العقد كاملا دون حساب، وتوقّعون باسمكم ورقم الهوية أو السجل التجاري.' % p.get('company', '')],
                facts=[('العقد', p.get('title', '')), ('رقمه', p.get('no', ''))], btn=(url, 'افتح العقد ووقّعه'),
                after=['الرابط خاص بكم وصالح 30 يوما، ولا يعمل إذا تغيّر نص العقد بعد إرساله.'],
                en=('A contract is waiting for your signature', ['«%s» sent you the contract «%s» to review and sign electronically. The link opens the full contract without an account; it is personal and valid for 30 days.' % (p.get('company', ''), p.get('title', ''))]))
        elif r['kind'] == 'lawfirm':   # 0239: a company's request (or a new message) for a partner law firm
            url = APP + '#/lf/' + p['token']
            subject = ('طلب جديد من «%s» عبر وعد' if p.get('new') else 'رسالة جديدة من «%s» عبر وعد') % p.get('company', '')
            body, html = letter('طلب جديد لمكتبكم' if p.get('new') else 'رسالة جديدة على طلب', ['السلام عليكم «%s»،' % p.get('firm', ''),
                ('أرسلت «%s» طلبا لمكتبكم بصفتكم مكتبا شريكا في وعد. يفتح الرابط الطلب كاملا، وتقبلونه أو تعتذرون عنه، وتتواصلون مع المنشأة منه.' if p.get('new')
                 else 'كتبت «%s» رسالة جديدة على طلبها لمكتبكم. افتح الرابط لقراءتها والرد.') % p.get('company', '')],
                facts=[('الموضوع', p.get('subject', ''))], btn=(url, 'افتح الطلب'),
                after=['الرابط خاص بمكتبكم لهذا الطلب، لا تشاركوه. والعقد والأتعاب بينكم وبين المنشأة مباشرة.'],
                en=('A request for your firm' if p.get('new') else 'A new message on a request', ['«%s» sent your firm a request through Waad. The private link opens it; the engagement and fees are between you and the company.' % p.get('company', '')]))
        elif r['kind'] == 'acctreq':   # 0380: a company's request to an accounting office, or something new from it; never what it is
            url = APP + '?f=' + p.get('code', '')
            subject = ('طلب جديد من «%s» عبر وعد' if p.get('new') else 'جديد من «%s» في بوابة المكاتب') % p.get('company', '')
            job = {'books': 'مسك الدفاتر', 'audit': 'مراجعة الحسابات'}.get(p.get('role'), '')
            body, html = letter('طلب جديد لمكتبكم' if p.get('new') else 'رد جديد من المنشأة', ['السلام عليكم «%s»،' % p.get('firm', ''),
                ('اختارت منشأة «%s» مكتبكم في وعد. افتحوا بوابة المكاتب لقراءة الطلب وقبوله أو الاعتذار عنه.' if p.get('new') else 'أرسلت منشأة «%s» ردا أو مستندا إلى مكتبكم. تجدونه في بوابة المكاتب.') % p.get('company', '')],
                facts=[('العمل', job)], btn=(url, 'افتح بوابة المكاتب'), after=['ادخلوا برمز مكتبكم واسم المستخدم. العقد والأتعاب بينكم وبين المنشأة مباشرة.'],
                en=('A request for your office' if p.get('new') else 'Something new from a company', ['«%s» is waiting for you in the offices portal on Waad. Sign in with your office code and username.' % p.get('company', '')]))
        elif r['kind'] == 'lawinvite' and p.get('kind') == 'acct':   # 0380: an approved accounting office
            url = APP + '#/lfsetup/' + p['token']
            subject = 'رمز مكتبكم ورابط إعداد بوابة المكاتب في وعد'
            body, html = letter('أهلا بكم في مكاتب المحاسبة والمراجعة في وعد' if not p.get('again') else 'رابط إعداد جديد لبوابة المكاتب', ['السلام عليكم «%s»،' % p.get('firm', ''),
                'اعتُمد مكتبكم في وعد. أنشئوا حساب مدير المكتب من الرابط أدناه، ثم أضيفوا موظفي المكتب من البوابة وكلفوا كل واحد بمنشآته.' if not p.get('again') else
                'هذا رابط لإنشاء حساب مدير جديد لمكتبكم. لحماية المنشآت يتوقف اطلاع المكتب على كل منشأة بعد استخدامه حتى توافق المنشأة من جديد.'],
                facts=[('رمز المكتب', p.get('code', '')), ('صفحة الدخول', APP + '?f=' + p.get('code', ''))], btn=(url, 'إعداد حساب مدير المكتب'),
                after=['رابط الإعداد يعمل مرة واحدة خلال 14 يوما. لا تشاركوه.'],
                en=('Welcome to accounting offices on Waad', ['Your office is approved. Sign in on Waad with your office code %s, then a username and password. Make the manager account from the link; it works once within 14 days.' % p.get('code', '')]))
        elif r['kind'] == 'lawapply' and p.get('kind') == 'acct':   # 0380: an accounting office confirms its application
            url = SITE + 'accountants.html#lfc=' + p['token']
            subject = 'أكّدوا طلب انضمام مكتبكم إلى وعد'
            body, html = letter('أكّدوا طلب الانضمام', ['السلام عليكم%s،' % ((' ' + p['name']) if p.get('name') else ''),
                'وصلنا طلب انضمام «%s» إلى مكاتب المحاسبة والمراجعة في وعد بهذا البريد. افتحوا الرابط أدناه لتأكيده، فيصل الطلب إلى فريق وعد للتحقق.' % p.get('firm', '')],
                btn=(url, 'تأكيد الطلب'), after=['الرابط صالح 24 ساعة. إن لم تقدّموا هذا الطلب فتجاهلوا الرسالة، ولن يُحفظ شيء.'],
                en=('Confirm your application', ['An application for «%s» to join the accounting and audit offices on Waad was sent with this address. Open the link to confirm it (valid for 24 hours); if it was not you, ignore this e-mail and nothing is kept.' % p.get('firm', '')]))
        elif r['kind'] == 'lawinvite':   # 0240: an approved firm gets its code and the set-up link of its portal
            url = APP + '#/lfsetup/' + p['token']
            subject = 'رمز مكتبكم ورابط إعداد بوابة المكاتب في وعد'
            body, html = letter('أهلا بكم في شبكة مكاتب وعد' if not p.get('again') else 'رابط إعداد جديد لبوابة المكاتب', ['السلام عليكم «%s»،' % p.get('firm', ''),
                'اعتُمد مكتبكم شريكا في وعد. ادخلوا بوابة مكاتب المحاماة من صفحة دخول وعد برمز مكتبكم، ثم باسم المستخدم وكلمة المرور. أنشئوا حساب مدير المكتب من الرابط أدناه، ثم أضيفوا محامي المكتب من البوابة.'],
                facts=[('رمز المكتب', p.get('code', '')), ('صفحة الدخول', APP + '?f=' + p.get('code', ''))], btn=(url, 'إعداد حساب مدير المكتب'),
                after=['رابط الإعداد يعمل مرة واحدة خلال 14 يوما. لا تشاركوه.'],
                en=('Welcome to the Waad law firm network', ['Your firm is a Waad partner. Sign in on Waad with your firm code %s, then a username and password. Make the manager account from the link; it works once within 14 days.' % p.get('code', '')]))
        elif r['kind'] == 'lawapply':   # 0270: a law firm confirms its own application from the address it gave (WAD-87)
            url = SITE + 'partners.html#lfc=' + p['token']
            subject = 'أكّدوا طلب انضمام مكتبكم إلى وعد'
            body, html = letter('أكّدوا طلب الانضمام', ['السلام عليكم%s،' % ((' ' + p['name']) if p.get('name') else ''),
                'وصلنا طلب انضمام «%s» إلى شبكة مكاتب المحاماة الشريكة في وعد بهذا البريد. افتحوا الرابط أدناه لتأكيده، فيصل الطلب إلى فريق وعد للتحقق.' % p.get('firm', '')],
                btn=(url, 'تأكيد الطلب'), after=['الرابط صالح 24 ساعة. إن لم تقدّموا هذا الطلب فتجاهلوا الرسالة، ولن يُحفظ شيء.'],
                en=('Confirm your application', ['An application for «%s» to join the Waad partner law firm network was sent with this address. Open the link to confirm it (valid for 24 hours); if it was not you, ignore this e-mail and nothing is kept.' % p.get('firm', '')]))
        elif r['kind'] == 'lawco':   # 0239: the firm answered a company's request
            url = APP + '#/legal?t=firms'
            dec = {'accepted': 'قبل المكتب طلبكم', 'declined': 'اعتذر المكتب عن طلبكم'}.get(p.get('decision') or '', 'رد المكتب على طلبكم')
            subject = '%s: %s' % (dec, p.get('subject', ''))
            body, html = letter(dec, ['السلام عليكم%s،' % ((' ' + p['name']) if p.get('name') else ''),
                '%s «%s». تجد الرد كاملا في وعد: الشؤون القانونية ← مكاتب المحاماة الشريكة.' % (dec, p.get('subject', ''))],
                facts=[('المكتب', p.get('firm', ''))], btn=(url, 'افتح الطلب في وعد'),
                en=('The law firm answered your request', ['«%s» answered your request «%s». Open Waad: Legal affairs, Partner law firms.' % (p.get('firm', ''), p.get('subject', ''))]))
        elif r['kind'] == 'supiban':   # 0288: a supplier's bank account change, told to the address on record (fraud control)
            st = p.get('stage') or 'requested'
            head = {'requested': 'طلب تغيير حسابكم البنكي لدى «%s»', 'approved': 'اعتُمد تغيير حسابكم البنكي لدى «%s»', 'rejected': 'رُفض طلب تغيير حسابكم البنكي لدى «%s»'}[st] % p.get('company', '')
            subject = head
            body, html = letter(head, ['السلام عليكم «%s»،' % p.get('supplier', ''),
                {'requested': 'سُجّل طلب لتغيير الحساب البنكي الذي تُحوَّل إليه دفعاتكم. لا يُعتمد إلا بعد مراجعة شخص ثانٍ، ولا تُصرف دفعات خلال ذلك.',
                 'approved': 'اعتُمد الحساب البنكي الجديد، وتُحوَّل إليه دفعاتكم من الآن.',
                 'rejected': 'لم يُعتمد الحساب الجديد، وتبقى دفعاتكم على الحساب السابق.'}[st]],
                facts=[('الحساب السابق', p.get('old') or '—'), ('الحساب الجديد', p.get('new') or '—')],
                after=['إن لم تطلبوا هذا التغيير فتواصلوا مع «%s» فورا من رقم تعرفونه، لا من هذه الرسالة.' % p.get('company', '')],
                en=('Bank account change for your payments', ['A change of the bank account «%s» pays you into was %s (old %s, new %s). If you did not ask for it, contact the company at once by a number you already know.' % (
                    p.get('company', ''), {'requested': 'requested and waits for a second approval', 'approved': 'approved', 'rejected': 'rejected'}[st], p.get('old') or '-', p.get('new') or '-')]))
        elif r['kind'] == 'supapp':   # 0288: the result of a supplier's registration
            ok_ = p.get('decision') == 'approved'
            subject = ('اعتُمد تسجيلكم موردا لدى «%s»' if ok_ else 'نتيجة طلب تسجيلكم موردا لدى «%s»') % p.get('company', '')
            body, html = letter(subject, ['السلام عليكم «%s»،' % p.get('name', ''),
                'اعتُمد طلب تسجيلكم رقم %s، وأصبحتم ضمن موردي المنشأة.' % p.get('no', '') if ok_ else 'لم يُعتمد طلب تسجيلكم رقم %s.%s' % (p.get('no', ''), (' السبب: ' + p['note']) if p.get('note') else '')],
                en=('Your supplier registration', ['Your registration %s with «%s» was %s.' % (p.get('no', ''), p.get('company', ''), 'approved' if ok_ else 'not approved')]))
        elif r['kind'] == 'supportal':   # 0288: a supplier's private portal link
            url = APP + '#/sup/' + p['token']
            subject = 'رابط بوابة الموردين الخاصة بكم لدى «%s»' % p.get('company', '')
            body, html = letter('بوابة الموردين', ['السلام عليكم «%s»،' % p.get('name', ''),
                'هذا رابطكم الخاص لدى «%s»: مستنداتكم وتواريخ انتهائها، وتأكيد أوامر الشراء ومواعيد التوريد، وطلب تغيير الحساب البنكي.' % p.get('company', '')],
                btn=(url, 'افتح البوابة'), after=['الرابط خاص بكم، لا تشاركوه.'],
                en=('Your supplier portal', ['Your private link at «%s»: documents, purchase order confirmations and delivery dates, bank account change requests. Do not share it.' % p.get('company', '')]))
        elif r['kind'] == 'govotp':   # 0338: the one-time code an external board member asked for before voting, signing or opening documents
            subject = 'رمز التحقق لبوابة المجلس: %s' % p.get('code', '')
            body, html = letter('رمز التحقق لبوابة المجلس', ['السلام عليكم %s،' % p.get('name', ''),
                'طلبتم من رابطكم الخاص لبوابة «%s» في «%s» رمزا للتحقق قبل التصويت أو التوقيع أو فتح المستندات.' % (p.get('body', ''), p.get('company', ''))],
                facts=[('رمز التحقق', p.get('code', ''))],
                after=['الرمز صالح 30 دقيقة ولمرة واحدة. لا تعطوه أحدا؛ إن لم تطلبوه فأبلغوا أمانة المجلس، فقد وصل رابطكم إلى غيركم.'],
                en=('Your board portal code', ['Your one-time code for the «%s» portal at «%s» is %s. It is valid for 30 minutes. If you did not ask for it, tell the board secretary: someone else may have your link.' % (p.get('body', ''), p.get('company', ''), p.get('code', ''))]))
        else:
            url = APP + '#/gp/' + p['token']
            subject = 'بوابة المجلس: %s' % p.get('company', '')
            body, html = letter('رابطك الخاص لبوابة المجلس', ['السلام عليكم %s،' % p.get('name', ''),
                'هذا رابطك الخاص لبوابة «%s» في «%s»: الاجتماعات ومستنداتها، والتصويت على القرارات، وإفصاح تعارض المصالح، والتقييم السنوي، دون حساب.' % (p.get('body', ''), p.get('company', ''))],
                btn=(url, 'افتح بوابة المجلس'), after=['الرابط خاص بك، لا تشاركه مع أحد. يتوقف عند انتهاء عضويتك أو عند إلغائه.'],
                en=('Your private link to the board portal', ['This is your private link to the «%s» portal at «%s»: meetings and their documents, voting, disclosures and the annual evaluation, without an account. Do not share it.' % (p.get('body', ''), p.get('company', ''))]))
        ok = False; cs = json.loads(psql("select coalesce(public.mail_outbox_sender('%s')::text, 'null')" % r['id']) or 'null')   # 0332: the company's own mailbox when it has a tested one
        if cs:
            cs.setdefault('reply_to', '')
            try: ok = mail(r['to'], subject, body, html, s=cs); psql("select public.company_mail_mark('%s', 'ok', true)" % cs['company_id']) if ok else None
            except Exception as e: ok = False; print('::warning::company mailbox failed:', type(e).__name__); psql("select public.company_mail_mark('%s', 'error')" % cs['company_id'])
        if not ok: ok = mail(r['to'], subject, body, html)
        psql("select public.mail_outbox_mark('%s', %s)" % (r['id'], 'true' if ok else 'false'))
        n += ok; bad += not ok
    print('link e-mails: sent %d, failed %d, of %d due' % (n, bad, len(rows)))

def company_mail_tests():
    # 0332: a company's own outgoing mailbox, saved or changed: one test message to the person who set it; the result is all that is kept
    import smtplib
    rows = json.loads(psql("select public.company_mail_tests_due()") or '[]'); n = 0
    for b in rows:
        b.setdefault('reply_to', ''); st = 'ok'
        try:
            body, html = letter('بريد منشأتكم يعمل مع وعد', ['السلام عليكم،', 'هذه رسالة اختبار: الرسائل التي ترسلها وعد باسم منشأتكم إلى العملاء والموردين وأعضاء المجلس تخرج الآن من هذا البريد.'],
                en=('Your mailbox works with Waad', ['This is a test: e-mails Waad sends for your company to outside parties now leave from this address.']))
            mail(b['to'], 'وعد: اختبار بريد المنشأة', body, html, s=b)
        except smtplib.SMTPAuthenticationError: st = 'auth'
        except (OSError, smtplib.SMTPConnectError, smtplib.SMTPServerDisconnected): st = 'connect'
        except Exception: st = 'error'
        psql("select public.company_mail_mark('%s', '%s')" % (b['company_id'], st)); n += st == 'ok'
    if rows: print('company mailboxes: %d tested, %d working' % (len(rows), n))

PS_ADD = [('basic', 'الراتب الأساسي', 'Basic salary'), ('housing', 'بدل السكن', 'Housing'), ('transport', 'بدل النقل', 'Transport'), ('allowances', 'بدلات أخرى', 'Other allowances'),
          ('arrears', 'مستحقات الشهر السابق', 'Previous month dues'), ('overtime', 'العمل الإضافي', 'Overtime'), ('bonus', 'مكافأة', 'Bonus'), ('leave_paid', 'أجر إجازة مقدم', 'Leave pay in advance'),
          ('housing_paid', 'سكن مقدم', 'Housing in advance'), ('carry_in', 'مستحق من الشهر السابق', 'Carried from last month')]
PS_DED = [('gosi', 'التأمينات الاجتماعية', 'Social insurance (GOSI)'), ('absence', 'إجازة بدون أجر', 'Unpaid leave'), ('att_absence', 'الغياب', 'Absence'), ('late_deduction', 'التأخير', 'Lateness'),
          ('sick_deduction', 'حسم الإجازة المرضية', 'Sick leave deduction'), ('deductions', 'غرامات', 'Fines'), ('penalty_fine', 'الجزاءات', 'Penalties'), ('damages', 'التلفيات', 'Damages'), ('advance', 'سلفة', 'Advance')]
def payslip_html(r):
    """one payslip as a printable A4 page (Arabic first, the English line under each label)"""
    l = r.get('line') or {}; f = lambda k: float(l.get(k) or 0)
    rows = lambda items, sign: ''.join('<tr><td>%s<br><small>%s</small></td><td class="n">%s%s</td></tr>' % (hesc(a), hesc(e), sign, money(f(k))) for k, a, e in items if f(k))
    add = sum(f(k) for k, _, _ in PS_ADD); ded = sum(f(k) for k, _, _ in PS_DED); net = f('net'); other = round(add - ded - net, 2)
    logo = r.get('logo') if str(r.get('logo') or '').startswith('data:image/') else ''
    return ('<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">'
        '<link href="https://fonts.googleapis.com/css2?family=IBM+Plex+Sans+Arabic:wght@400;600;700&display=block" rel="stylesheet"><style>'
        '@font-face{font-family:WaadSAR;src:url(%s);unicode-range:U+20C1}@page{size:A4;margin:14mm}body{font-family:WaadSAR,"IBM Plex Sans Arabic",Tahoma,sans-serif;color:#1F2937;font-size:11pt}'
        'header{display:flex;align-items:center;gap:12px;border-bottom:3px solid #C9B27B;padding-bottom:8px}header img{width:54px;height:54px;object-fit:contain}h1{font-size:15pt;margin:0}'
        'table{width:100%%;border-collapse:collapse;margin-top:10px}td,th{border-bottom:1px solid #e2e8f0;padding:6px 4px;text-align:start}td.n{text-align:end;font-variant-numeric:tabular-nums;white-space:nowrap}'
        'small{color:#6B7280}tfoot td{font-weight:700;border-top:2px solid #142039}.m{color:#6B7280;font-size:9.5pt}</style></head><body>'
        '<header>%s<div><h1>%s</h1><div class="m">%s %s/%s · Payslip %s/%s</div></div></header>'
        '<p><b>%s</b> · %s %s<br><small>%s</small></p>'
        '<table><tbody>%s%s%s</tbody><tfoot><tr><td>الصافي <small>Net pay</small></td><td class="n">%s</td></tr></tfoot></table>'
        '<p class="m">قسيمة صادرة من نظام وعد لمنشأتكم، والقسيمة كاملة في وعد: قسائم الراتب. · Issued by the company through Waad.</p></body></html>') % (
        _sar_font(), ('<img src="%s" alt="">' % hesc(logo)) if logo else '', hesc(r.get('company') or ''), 'قسيمة راتب', r['month'], r['year'], r['month'], r['year'],
        hesc(r.get('name') or ''), 'الرقم الوظيفي', hesc(r.get('emp_no') or ''), hesc(r.get('job') or ''),
        rows(PS_ADD, ''), rows(PS_DED, '−'), ('<tr><td>حسميات أخرى<br><small>Other deductions</small></td><td class="n">−%s</td></tr>' % money(other)) if other > 0.005 else '', money(net))

def payslip_mails():
    # 0337: payslips queued by HR or on the payroll's approval, sent from the company's own tested mailbox only (never Waad's), each
    # with its PDF. The public log shows counts only.
    try: rows = json.loads(psql("select public.payslip_mail_due()") or '[]')
    except Exception: print('payslips: not available yet'); return
    if not rows: return
    pdfs = {}
    if pdf_ready():
        try:
            from playwright.sync_api import sync_playwright
            with sync_playwright() as p:
                b = p.chromium.launch()
                for r in rows:
                    pg = b.new_page(); pg.set_content(payslip_html(r), wait_until='networkidle', timeout=60000); pg.evaluate('document.fonts.ready')
                    pdfs[r['id']] = pg.pdf(format='A4', print_background=True, prefer_css_page_size=True); pg.close()
                b.close()
        except Exception as e: print('::warning::payslip PDF not made:', type(e).__name__)
    n = bad = 0
    for r in rows:
        if r['id'] not in pdfs: continue   # no PDF this run: tried again on the next one (the PDF is part of the promise)
        cs = r.get('sender') or None
        if not cs: continue
        cs.setdefault('reply_to', '')
        subject = 'قسيمة راتب %s/%s · %s' % (r['month'], r['year'], r.get('company') or '')
        body = 'السلام عليكم %s،\n\nمرفقة قسيمة راتبك لشهر %s/%s، والصافي %s ريال.\nالقسيمة كاملة في وعد: قسائم الراتب.\n\n%s\n\nYour payslip for %s/%s is attached.' % (
            r.get('name') or '', r['month'], r['year'], money((r.get('line') or {}).get('net')), r.get('company') or '', r['month'], r['year'])
        try:
            ok = mail(r['to'], subject, body, None, [('payslip-%s-%s-%s.pdf' % (r.get('emp_no') or 'x', r['year'], r['month']), pdfs[r['id']])], s=cs)
            if ok: psql("select public.company_mail_mark('%s', 'ok', true)" % cs['company_id'])
        except Exception as e:
            ok = False; print('::warning::company mailbox failed:', type(e).__name__); psql("select public.company_mail_mark('%s', 'error')" % cs['company_id'])
        psql("select public.payslip_mail_done('%s', %s)" % (r['id'], 'true' if ok else 'false'))
        n += ok; bad += not ok
    print('payslips: sent %d, failed %d, of %d due' % (n, bad, len(rows)))

def marketing_mails():
    # 0355: the companies' marketing e-mail, each from its own tested mailbox only (never Waad's), within its daily limit; counts only in the log
    try:
        import mkt_mail
        mkt_mail.run(psql, APP)
    except Exception as e: print('marketing e-mail failed:', type(e).__name__)

def purges():
    # 0270: Rasheed's unanswered questions past 90 days (the privacy policy's period) and unconfirmed law firm applications past a day
    a = psql("select public.assistant_misses_purge()"); b = psql("select public.law_firm_apply_expire()")
    psql("select public.login_events_purge()")   # 0332: the sign-in log keeps 400 days
    psql("select public.driver_pings_purge()")   # 0331: drivers' positions kept the company's days (30 by default)
    try: print('contracts renewed for their agreed term: %d' % int(psql("select public.agreements_renew_due()") or 0))   # 0376
    except Exception as e: part_failed('contract renewals', e)
    psql("select public.field_sweep()")   # 0356: today's planned visits, and the sales representatives' positions past the company's days
    print('purge: %s old questions, %s unconfirmed applications' % (a or '0', b or '0'))

def cs_sweep():
    # 0290: customer tickets — escalation rules and automatic closing, every company (counts only in the public log)
    try:
        r = json.loads(psql("select public.cs_sweep()") or '{}')
        print('customer service: %s companies, %s escalated, %s closed' % (r.get('companies', 0), r.get('escalated', 0), r.get('closed', 0)))
    except Exception as e:
        print('customer service sweep failed: %s' % type(e).__name__)

def approval_reminders():
    # requests waiting at an approver's step longer than the company's deadline (3 days by default): one e-mail per approver and company
    rows = json.loads(psql("select coalesce(json_agg(x), '[]') from (select * from public.approval_reminders_due() limit 500) x"))
    n = 0
    for r in rows:
        if not r.get('email'): continue
        lines = ['• ' + x for x in r['lines']]
        body, html = letter(ar_n(len(lines), 'طلب بانتظار قرارك', 'طلبان بانتظار قرارك', 'طلبات بانتظار قرارك', 'طلبا بانتظار قرارك'), ['السلام عليكم ورحمة الله،', 'هذه الطلبات في «%s» تنتظر اعتمادك منذ أيام، وأصحابها بانتظار ردّك:' % r['company']],
            box=('', list(r['lines'])), tone='warn', after=['يكفي فتح «الاعتمادات» للموافقة أو الرفض، وإن كنت في إجازة تستطيع تفويض زميل من الصفحة نفسها.'],
            btn=(APP + '#/approvals', 'افتح الاعتمادات'),
            en=(('1 request is' if len(lines) == 1 else '%d requests are' % len(lines)) + ' waiting for your decision', ['These requests at «%s» have been waiting for your approval for some days:' % r['company']] + list(r['lines'])[:5], 'Open approvals'))
        if mail(r['email'], ar_n(len(lines), 'طلب بانتظار قرارك', 'طلبان بانتظار قرارك', 'طلبات بانتظار قرارك', 'طلبا بانتظار قرارك') + ' في وعد', body, html):
            psql("select public.approval_reminders_mark('%s', array[%s]::text[])" % (r['user_id'], ','.join(sqlq(k) for k in r['keys'])))
            n += 1
    print('approval reminders: %d e-mails of %d due' % (n, len(rows)))

def appr_mails():
    # 0339: financial documents waiting for approval → the approver's e-mail, only from the company's own tested mailbox (owner 2026-12-20:
    # a company's e-mails leave from its own mailbox; without one the phone alert of 0303 stays the only outside alert). No figures beyond
    # the document's number, type and amount; the decision is taken inside Waad after signing in.
    rows = json.loads(psql("select coalesce(json_agg(x), '[]') from (select * from public.appr_mail_due() limit 300) x"))
    n = 0
    for r in rows:
        cs = co_box(r['company_id'])
        if not cs or not r.get('email'): continue
        lines = list(r['lines'])
        t = ar_n(len(lines), 'مستند مالي بانتظار اعتمادك', 'مستندان ماليان بانتظار اعتمادك', 'مستندات مالية بانتظار اعتمادك', 'مستندا ماليا بانتظار اعتمادك')
        body, html = letter(t, ['السلام عليكم %s،' % r['name'], 'هذه المستندات في «%s» %s:' % (r['company'], 'تجاوز بعضها مهلة الاعتماد' if r.get('late') else 'تنتظر قرارك')],
            box=('', lines[:20]), tone='warn' if r.get('late') else 'info', after=['يُفتح كل مستند بعد تسجيل دخولك، والاعتماد أو الرفض من داخل وعد.'],
            btn=(APP + '#/docappr', 'افتح الاعتمادات'),
            en=(('1 financial document is' if len(lines) == 1 else '%d financial documents are' % len(lines)) + ' waiting for your approval', ['At «%s»:' % r['company']] + lines[:5], 'Open approvals'))
        try: ok = mail(r['email'], t + ' — ' + r['company'], body, html, s=cs)
        except Exception as e:   # never from Waad's sender instead: the phone alert still reaches the approver
            print('::warning::company mailbox failed:', type(e).__name__); psql("select public.company_mail_mark('%s', 'error')" % r['company_id']); CO_BOX[r['company_id']] = None; continue
        if ok:
            psql("select public.company_mail_mark('%s', 'ok', true)" % r['company_id'])
            psql("select public.appr_mail_mark('%s', array[%s]::text[])" % (r['user_id'], ','.join(sqlq(k) for k in r['keys']))); n += 1
    print('approval e-mails: %d of %d due' % (n, len(rows)))

# ---------- 0292. renewal: yearly reminders (R1), the year in review (R3), grace / read-only (R2), ideas built (R10), usage drops (R4) ----------
RN_ITEMS = [('payslips', 'قسيمة راتب صدرت'), ('payroll_runs', 'مسير رواتب معتمد'), ('requests', 'طلب بُتّ فيه إلكترونيا'), ('attendance', 'يوم حضور سُجّل'),
            ('invoices', 'فاتورة مبيعات'), ('einvoices', 'فاتورة أُبلغت لهيئة الزكاة')]
def renew_notices():
    rows = json.loads(psql("select public.renew_notices_due()") or '[]')
    if not rows:
        print('renewal notices: none due'); return
    phone, cmail = contact(); n = 0
    for r in rows:
        k, name, ends = r['kind'], r['name'], r['ends']
        trial, what = r['status'] == 'trial', ('تجربتك المجانية' if r['status'] == 'trial' else 'اشتراككم')
        if k == 'renew':
            subject = 'اشتراك «%s» في وعد ينتهي بعد %s' % (name, ar_n(int(r['days']), 'يوم', 'يومين', 'أيام', 'يوما')) if r['days'] else 'اشتراك «%s» في وعد ينتهي اليوم' % name
            body, html = letter(subject, ['السلام عليكم ورحمة الله،', 'ينتهي الاشتراك السنوي لمنشأة «%s» في وعد بتاريخ %s.' % (name, ends)],
                box=('إذا لم يُجدَّد قبل هذا التاريخ', ['تبدأ فترة سماح بكامل الصلاحيات، ثم يصبح النظام للقراءة فقط حتى التجديد.',
                     'يتوقف إعداد المسير وملفات حماية الأجور وإبلاغ الفواتير لهيئة الزكاة حتى التجديد.', 'بياناتكم محفوظة كما هي، ولا يُحذف شيء.']),
                facts=[('المنشأة', name), ('تاريخ الانتهاء', ends)], tone='warn', btn=(APP + '#/yearreview', 'حصاد السنة والتجديد'), btn2=('https://wa.me/966%s' % phone[1:], 'راسلنا واتساب'),
                en=('Your Waad subscription ends on %s' % ends, ['The yearly subscription for «%s» ends on %s. If it is not renewed, a grace period with full access starts, then the system becomes read-only until renewal. Your data stays as it is.' % (name, ends)], 'Open Waad'))
        elif k == 'value':
            f = r.get('facts') or {}
            lines = ['%s: %s' % (t, f.get(key)) for key, t in RN_ITEMS if (f.get(key) or 0) > 0]
            subject = 'حصاد سنة «%s» في وعد' % name
            body, html = letter(subject, ['السلام عليكم ورحمة الله،', 'هذه أرقام سنتكم في وعد من سجلات منشأتكم، وفي النظام تفاصيلها ووقت تقديري وفّره وعد مع طريقة حسابه.'],
                box=('في آخر 12 شهرا', lines or ['افتحوا «حصاد السنة» في النظام لتروا التفاصيل.']), tone='info', facts=[('تاريخ التجديد', ends)],
                btn=(APP + '#/yearreview', 'افتح حصاد السنة'),
                en=('Your year on Waad', ['Your year in numbers from your own records is ready in Waad, with an estimate of the time saved and how it is calculated.'], 'Open the year in review'))
        elif k in ('grace', 'readonly') and r.get('inst'):   # 0351: a late instalment, not an ended subscription
            g = k == 'grace'
            subject = ('قسط اشتراككم في وعد متأخر: المهلة حتى %s' % r['grace_until']) if g else '«%s» في وعد للقراءة فقط حتى سداد القسط' % name
            body, html = letter(subject, ['السلام عليكم ورحمة الله،', 'القسط الشهري لمنشأة «%s» المستحق في %s لم يصلنا بعد.' % (name, ends)],
                box=('ماذا يعني ذلك', (['يستمر العمل بكامل الصلاحيات حتى %s، ثم يصبح النظام للقراءة فقط حتى السداد.' % r['grace_until']] if g else ['العرض والتصدير والطباعة متاحة، والحفظ متوقف حتى سداد القسط.']) + ['بياناتكم محفوظة كاملة.']),
                tone='warn' if g else 'danger', facts=[('المنشأة', name), ('تاريخ الاستحقاق', ends)], btn=(APP + '#/settings?tab=sub', 'الأقساط في النظام'), btn2=('https://wa.me/966%s' % phone[1:], 'راسلنا واتساب'),
                en=('A Waad instalment is overdue', ['The monthly instalment for «%s» due on %s has not reached us. Your data is kept.' % (name, ends)], 'Open Waad'))
        elif k == 'grace':
            subject = 'انتهت %s في وعد: فترة سماح حتى %s' % (what, r['grace_until'])
            body, html = letter(subject, ['السلام عليكم ورحمة الله،', 'انتهت %s لمنشأة «%s» بتاريخ %s.' % (what, name, ends)],
                box=('لا شيء توقف الآن', ['يستمر العمل بكامل الصلاحيات حتى %s.' % r['grace_until'],
                     'بعدها يصبح النظام للقراءة فقط: العرض والتصدير والطباعة متاحة، والحفظ متوقف حتى التجديد.' if r.get('after_grace') != 'closed' else 'بعدها تتوقف الأقسام حتى التجديد.',
                     'بياناتكم محفوظة كاملة.']), tone='warn', facts=[('المنشأة', name), ('نهاية فترة السماح', r['grace_until'])],
                btn=(APP, 'ادخل إلى وعد'), btn2=('https://wa.me/966%s' % phone[1:], 'راسلنا واتساب'),
                en=('Grace period until %s' % r['grace_until'], ['The %s for «%s» ended on %s. Everything keeps working until %s, then the system becomes read-only until renewal. Your data is kept.' % ('trial' if trial else 'subscription', name, ends, r['grace_until'])], 'Open Waad'))
        else:
            subject = '«%s» في وعد أصبحت للقراءة فقط' % name
            body, html = letter(subject, ['السلام عليكم ورحمة الله،', 'انتهت فترة السماح لمنشأة «%s». بياناتكم محفوظة كاملة، ويستطيع الجميع العرض والتصدير والطباعة، ويرى الموظفون قسائمهم ومستنداتهم.' % name,
                     'الحفظ متوقف حتى التجديد.'], tone='danger', btn=(APP, 'ادخل إلى وعد'), btn2=('https://wa.me/966%s' % phone[1:], 'جدّد الاشتراك'),
                en=('Your company is read-only', ['The grace period for «%s» is over. Your data is kept; everyone can still view, export and print, and saving resumes once you renew.' % name], 'Open Waad'))
        if mail(r['email'], subject, body, html):
            psql("select public.renew_notice_sent('%s', '%s', '%s', %d)" % (r['company_id'], ends, k, int(r['stage']))); n += 1
    print('renewal notices: sent %d of %d' % (n, len(rows)))

def idea_done_mails():
    rows = json.loads(psql("select public.idea_done_due()") or '[]'); n = 0
    for r in rows:
        subject = 'نفّذنا اقتراحكم في وعد'
        body, html = letter(subject, ['السلام عليكم ورحمة الله،', 'شكرا لاقتراحكم «%s». يسعدنا إبلاغكم بأنه أصبح في وعد.' % r['title']] + ([r['reply']] if r.get('reply') else []),
            tone='info', btn=(APP + '#/ideas', 'اقتراحات وعد'), en=('Your suggestion is in Waad', ['Thank you for suggesting «%s». It is now part of Waad.' % r['title']], 'Open'))
        if mail(r['email'], subject, body, html):
            psql("select public.idea_done_mark('%s')" % r['id']); n += 1
    print('ideas built: e-mailed %d of %d' % (n, len(rows)))

def health_watch():
    r = json.loads(psql("select public.health_snapshot()") or '{}')
    print('health snapshot: %s new, %s dropped' % (r.get('inserted', 0), r.get('dropped', 0)))
    if r.get('inserted') and r.get('dropped'):   # first run of the week: tell the team how many fell by 20 points (the count only)
        title = 'وعد: %s' % ar_n(int(r['dropped']), 'منشأة هبط استعمالها', 'منشأتان هبط استعمالهما', 'منشآت هبط استعمالها', 'منشأة هبط استعمالها')
        mtext, mhtml = letter(title.replace('وعد: ', ''), ['هبطت درجة صحة هذه المنشآت 20 نقطة أو أكثر عن الأسبوع الماضي. التفاصيل في لوحة الإدارة ← التجديد وصحة العملاء.'], tone='warn',
                              btn=(ADMIN + '#/renewals', 'افتح لوحة الإدارة'), team=True)
        mail(os.environ.get('NOTIFY_EMAIL_TO', '').strip() or USER, title, mtext, mhtml)

def renewal_jobs():
    for f in (renew_notices, idea_done_mails, health_watch):
        try: f()
        except Exception as e: print('%s failed: %s' % (f.__name__, type(e).__name__))

def housekeeping():
    # 0303: sessions left idle beyond a company's limit end on the server; expired shared-document copies are cleared;
    # scheduled access reviews start when due (idempotent: a company gets one per interval). Counts only (public logs).
    for name, q in (('idle sessions ended', 'select public.idle_sessions_end()'), ('shared copies cleared', 'select public.doc_shares_sweep()'),
                    ('access reviews started', 'select public.it_reviews_auto()')):
        try: print('%s: %s' % (name, int(psql(q) or 0)))
        except Exception as e: print('%s failed: %s' % (name, type(e).__name__))
    # 0297/0315: the daily HR run — scheduled job changes on their day, recurring surveys, expired job offers (idempotent: each run
    # takes only what is due, so the first run after 00:00 Riyadh does the day's work); 0289: IT escalations and ended temporary access
    # 0321: the month's demand forecast kept once per company (forecast accuracy), counts only
    for name, q in (('hr daily', 'select public.hr4_daily()'), ('it jobs', 'select public.it_jobs_run()'), ('supply daily', 'select public.supply_daily()')):
        try: print('%s: %s' % (name, ', '.join('%s %s' % (k, int(v or 0)) for k, v in sorted(json.loads(psql(q) or '{}').items()))))
        except Exception as e: print('%s failed: %s' % (name, type(e).__name__))

def run_part(f):
    try: f()
    except Exception as e: part_failed(f.__name__, e)

run_part(team)
if not TEST:
    for part in (group_started, follow_up, purges, company_mail_tests, payslip_mails, link_mails, remind, support_team, team_sales, team_seats, team_site_requests, quotes, papers, support_replies, welcome, nurture, reports, report_outsiders, purge_notices, filing_reminders, export_notices, export_requests, owner_password_notices, team_owner_pw, team_contracts, housekeeping, push_notices, cs_sweep, renewal_jobs, approval_reminders, appr_mails, webhooks, report_schedules, retention, marketing_mails):
        run_part(part)
if FAILED:   # the rest has run: now the run says it, by the names of the parts only (the log is public)
    print('::error::parts that failed: %d (%s)' % (len(FAILED), ', '.join(FAILED))); sys.exit(1)
