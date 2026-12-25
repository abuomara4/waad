"""Marketing e-mail of the companies (0355), sent by the notify job from each company's OWN tested mailbox and never from Waad's sender.
The database releases what the company's daily limit allows and checks every consent again first (mkt_mail_due); here each message is
written (the word «advertisement», who is writing, a private link to withdraw) and sent, one connection per company.
The Actions log is public: counts only, never a company, an address or a subject. Tests: mkt_mail_test.py"""
import html as H, json, random, re, smtplib, ssl, time
from email.mime.multipart import MIMEMultipart
from email.mime.text import MIMEText
from email.utils import formataddr

URL = re.compile(r'https?://[^\s<>"\']+')


def fill(t, r):
    """{الاسم} / {name} = the person, {المنشأة} / {company} = the sender"""
    name = (r.get('name') or '').strip(); co = r.get('company') or ''
    t = re.sub(r'\{\s*(?:المنشأة|company)\s*\}', lambda m: co, t)
    if name: return re.sub(r'\{\s*(?:الاسم|name)\s*\}', lambda m: name, t)
    return re.sub(r'[ \u00a0]*\{\s*(?:الاسم|name)\s*\}', '', t)   # no name on record: the greeting reads without it


def one_line(t): return re.sub(r'\s+', ' ', t).strip()
def is_ar(t): return bool(re.search(r'[\u0621-\u064a]', t))


def subject(r):
    s = one_line(fill(r['subject'], r)); ar = is_ar(s)
    if re.match(r'\s*(إعلان|Ad\b|Advertisement\b)', s): return s
    return ('إعلان: ' if ar else 'Ad: ') + s


def linked(line):
    out, last = [], 0
    for m in URL.finditer(line):
        u = m.group(0).rstrip('.,،؛:)!؟?'); out += [H.escape(line[last:m.start()]), '<a href="%s" style="color:#1D5FBF">%s</a>' % (H.escape(u, True), H.escape(u))]; last = m.start() + len(u)
    return ''.join(out) + H.escape(line[last:])


def build(r, app):
    """(subject, text, html, link to withdraw or None for a test)"""
    ar = is_ar(r['body']); body = fill(r['body'], r).strip(); link = None if r.get('test') else '%s#/unsub/%s' % (app, r['key'])
    ad = 'رسالة إعلانية من %s' % r['company'] if ar else 'Advertisement from %s' % (r.get('company_en') or r['company'])
    why = 'تصلك هذه الرسالة لأنك وافقت على الرسائل التسويقية من هذه المنشأة.' if ar else 'You receive this because you agreed to marketing messages from this company.'
    out = 'إلغاء الاشتراك' if ar else 'Unsubscribe'
    test = ('هذه رسالة اختبار: رابط إلغاء الاشتراك الخاص بكل مستلم يظهر هنا.' if ar else 'This is a test: each recipient\'s own unsubscribe link appears here.')
    ident = r.get('identity') or ''
    text = '%s\n\n%s\n\n--\n%s\n%s\n%s' % (ad, body, ident, why, '%s: %s' % (out, link) if link else test)
    paras = ''.join('<p style="margin:0 0 14px">%s</p>' % '<br>'.join(linked(x) for x in p.split('\n')) for p in re.split(r'\n\s*\n', body))
    page = ('<!doctype html><html lang="%s" dir="%s"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"></head>'
            '<body style="margin:0;background:#f4f5f7;font-family:Tahoma,Arial,sans-serif;color:#1F2937;font-size:16px;line-height:1.7">'
            '<div style="max-width:600px;margin:0 auto;padding:16px"><p style="margin:0 0 8px;color:#6B7280;font-size:13px">%s</p>'
            '<div style="background:#fff;border-radius:10px;padding:24px">%s</div>'
            '<div style="padding:14px 4px;color:#6B7280;font-size:13px"><p style="margin:0 0 6px;white-space:pre-line">%s</p><p style="margin:0 0 6px">%s</p><p style="margin:0">%s</p></div></div></body></html>') % (
        'ar' if ar else 'en', 'rtl' if ar else 'ltr', H.escape(ad), paras, H.escape(ident), why,
        '<a href="%s" style="color:#1D5FBF">%s</a>' % (H.escape(link, True), out) if link else test)
    return subject(r), text, page, link


def message(r, app, frm):
    s, text, page, link = build(r, app); m = MIMEMultipart('alternative')
    m.attach(MIMEText(text, 'plain', 'utf-8')); m.attach(MIMEText(page, 'html', 'utf-8'))
    m['Subject'] = s; m['From'] = frm; m['To'] = r['to']
    if link: m['List-Unsubscribe'] = '<%s>' % link
    return m


def connect(box):
    if int(box['port']) == 465: c = smtplib.SMTP_SSL(box['host'], 465, timeout=30, context=ssl.create_default_context())
    else:
        c = smtplib.SMTP(box['host'], int(box['port']), timeout=30); c.starttls(context=ssl.create_default_context())
    c.login(box['user'], box['password']); return c


def sender(box): return formataddr((one_line(box.get('name') or ''), box['from']))   # only the name is encoded, never the address
def lit(v): return "'%s'" % re.sub(r'[^0-9a-f-]', '', str(v))   # ids only


def run(psql, app, opener=connect, pause=1.0, log=print, budget=240):
    """psql(query) -> text; opener(box) -> a connection with send_message and quit; budget: seconds, the rest waits for the next run"""
    end = time.monotonic() + budget
    try: rows = json.loads(psql('select public.mkt_mail_due()') or '[]')
    except Exception: log('marketing e-mail: not available yet'); return 0, 0, 0
    if not rows: return 0, 0, 0
    n = bad = 0; by = {}
    for r in rows: by.setdefault(r['company_id'], []).append(r)
    done = lambda r, ok, hard=False: psql('select public.mkt_mail_done(%s, %s, %s)' % (lit(r['id']), 'true' if ok else 'false', 'true' if hard else 'false'))
    cos = list(by.items()); random.shuffle(cos)   # no company is always last when the time runs out
    for cid, rs in cos:
        if time.monotonic() > end: break
        box = rs[0].get('sender')
        if not box: continue   # no tested mailbox of its own: nothing leaves, ever
        try: c = opener(box)
        except smtplib.SMTPAuthenticationError: psql("select public.company_mail_mark(%s, 'auth')" % lit(cid)); continue
        except Exception as e: log('::warning::marketing e-mail: a company mailbox did not answer: ' + type(e).__name__); continue   # tried again on the next run
        try:
            for r in rs:
                if time.monotonic() > end: break
                try: m = message(r, app, sender(box))
                except Exception: done(r, False, False); bad += 1; continue
                try: c.send_message(m)
                except smtplib.SMTPRecipientsRefused as e:
                    code = max([v[0] for v in e.recipients.values()] or [450]); hard = 550 <= code <= 554 or code == 501
                    done(r, False, hard); bad += 1
                except (smtplib.SMTPSenderRefused, smtplib.SMTPDataError):   # the provider's own limit or a refusal of the sender: stop for today
                    psql('select public.mkt_mail_hold(%s)' % lit(cid)); break
                except (smtplib.SMTPServerDisconnected, OSError): break   # not counted: the rest goes on the next run
                else:
                    done(r, True); n += 1; psql("select public.company_mail_mark(%s, 'ok', true)" % lit(cid))
                if pause: time.sleep(pause)
        finally:
            try: c.quit()
            except Exception: pass
    log('marketing e-mail: sent %d, failed %d, of %d due' % (n, bad, len(rows)))
    return n, bad, len(rows)
