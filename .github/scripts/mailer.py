"""Waad's own outgoing e-mail (the notify job: customer and team letters, link e-mails from mail_outbox, reports; the uptime alerts).
Moving to the own domain's mailbox is adding repository secrets (Settings → Secrets and variables → Actions), no code change:

  MAIL_SMTP_HOST       the provider's SMTP server                     (default smtp.gmail.com)
  MAIL_SMTP_PORT       465 = SSL/TLS from the start, 587 = STARTTLS   (default 465)
  MAIL_SMTP_USER       the mailbox login                              (default NOTIFY_GMAIL_USER)
  MAIL_SMTP_PASSWORD   its password or app password                   (default NOTIFY_GMAIL_APP_PASSWORD)
  MAIL_FROM            the sender address shown to customers          (default config/site.json mail_from, else the login)
  MAIL_REPLY_TO        where replies go (optional)
The sender's name is config/site.json mail_from_name («وعد»). With none of the MAIL_* secrets set it works exactly as before
(Gmail with the NOTIFY_GMAIL_* secrets). The values never reach the log (the Actions logs are public)."""
from email.utils import formataddr
import os, re, smtplib, ssl, sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'tools'))
import siteconf


def settings(env=None):
    env = os.environ if env is None else env
    g = lambda k: (env.get(k) or '').strip()
    sc = siteconf.load()
    user = g('MAIL_SMTP_USER') or g('NOTIFY_GMAIL_USER')
    pw = g('MAIL_SMTP_PASSWORD') if g('MAIL_SMTP_USER') or g('MAIL_SMTP_PASSWORD') else re.sub(r'\s', '', env.get('NOTIFY_GMAIL_APP_PASSWORD') or '')   # a Google app password is shown with spaces
    port = g('MAIL_SMTP_PORT') or '465'
    return {'host': g('MAIL_SMTP_HOST') or 'smtp.gmail.com', 'port': int(port) if port.isdigit() else 465, 'user': user, 'password': pw,
            'from': g('MAIL_FROM') or sc['mail_from'] or user, 'name': sc['mail_from_name'], 'reply_to': g('MAIL_REPLY_TO')}


S = settings()
SENDER = S['from']   # also where the team's notices go when NOTIFY_EMAIL_TO is not set


def ready():
    return bool(S['user'] and S['password'] and S['from'])


def from_header(s=None):
    s = s or S
    return formataddr((' '.join(str(s['name'] or '').split()), s['from']))   # only an Arabic name is encoded, never the address: strict servers refuse an encoded address


def send(msg, s=None, smtp=None):
    """msg: an email.message with Subject and To set; adds From (and Reply-To); True when the server accepted it"""
    s = s or S
    if str(msg['To'] or '').strip().rstrip('>').lower().endswith('.invalid'): return True   # an emptied account (0363): there is nobody to write to
    msg['From'] = from_header(s)
    if s['reply_to'] and 'Reply-To' not in msg: msg['Reply-To'] = s['reply_to']
    if smtp is not None:   # the tests' stand-in
        smtp(s, msg); return True
    if s['port'] == 465:
        with smtplib.SMTP_SSL(s['host'], 465, timeout=30, context=ssl.create_default_context()) as c:   # the server's certificate is checked (a company's password goes to it)
            c.login(s['user'], s['password']); c.send_message(msg)
    else:
        with smtplib.SMTP(s['host'], s['port'], timeout=30) as c:
            c.starttls(context=ssl.create_default_context()); c.login(s['user'], s['password']); c.send_message(msg)
    return True
