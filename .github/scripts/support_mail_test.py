"""Tests for support_mail.py without a network or a database (a fake mail server and a recorder in place of psql).
Run: python3 .github/scripts/support_mail_test.py   (must end with "0 failed")"""
import os, sys, re, email as E
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import support_mail as SM
from email.message import EmailMessage

passed = failed = 0
def ok(c, name):
    global passed, failed
    passed += bool(c); failed += not c; print(('PASS ' if c else 'FAIL ') + name)

def message(frm, subject, body, mid, html=None, extra=None):
    m = EmailMessage(); m['From'] = frm; m['To'] = 'support@company.com'; m['Subject'] = subject; m['Message-ID'] = mid
    for k, v in (extra or {}).items(): m[k] = v
    m.set_content(body)
    if html: m.add_alternative(html, subtype='html')
    return m.as_bytes()

msgs = [
    message('"سارة" <sara@client.com>', 'الفاتورة لا تظهر', 'السلام عليكم\nالفاتورة لا تظهر في البوابة', '<s1@mail>'),
    message('Sara <sara@client.com>', 'Re: [TK-0003] الفاتورة لا تظهر', 'ما زالت المشكلة\n\nOn Tue, 1 Dec 2026 Waad Support wrote:\n> تم الحل', '<s2@mail>'),
    message('MAILER-DAEMON <mailer-daemon@mail.com>', 'Undelivered', 'failed', '<s3@mail>'),
    message('Bot <bot@x.com>', 'Out of office', 'away', '<s4@mail>', extra={'Auto-Submitted': 'auto-replied'}),
]
html_only = EmailMessage(); html_only['From'] = 'a@b.com'; html_only['Subject'] = 'x'; html_only['Message-ID'] = '<h@m>'
html_only.set_content('<p>مرحبا<br>عندي سؤال</p><script>x()</script>', subtype='html')

ok(SM.plain(E.message_from_bytes(msgs[1])) == 'ما زالت المشكلة', 'parsing: the quoted earlier message is cut from a reply')
ok(SM.plain(E.message_from_bytes(html_only.as_bytes())).split() == ['مرحبا', 'عندي', 'سؤال'], 'parsing: an HTML-only message is read as text, scripts dropped')

class FakeIMAP:
    def __init__(self, raw, password='app-pass'): self.raw, self.pw, self.calls, self.readonly = raw, password, [], None
    def login(self, u, p):
        if p != self.pw: raise SM.imaplib.IMAP4.error('AUTHENTICATIONFAILED')
    def select(self, box, readonly=False): self.readonly = readonly; return 'OK', [b'4']
    def uid(self, cmd, *a):
        self.calls.append((cmd, a))
        if cmd == 'search': return 'OK', [b' '.join(str(i + 1).encode() for i in range(len(self.raw)))]
        if cmd == 'fetch':
            i = int(a[0]) - 1; what = a[1]
            if 'BODY.PEEK' not in what: raise AssertionError('a fetch that would mark the message as read')
            if 'HEADER.FIELDS' in what:
                mid = re.search(rb'Message-ID: (<[^>]+>)', self.raw[i]).group(1)
                return 'OK', [(b'%d (RFC822.SIZE %d BODY[HEADER.FIELDS (MESSAGE-ID)] {40}' % (i + 1, len(self.raw[i])), b'Message-ID: ' + mid + b'\r\n\r\n'), b')']
            return 'OK', [(b'%d (BODY[] {%d}' % (i + 1, len(self.raw[i])), self.raw[i]), b')']
        raise AssertionError('a command that would change the mailbox: ' + cmd)
    def logout(self): pass

sqls = []
def fake_psql(q, inp=None):
    s = q if q is not None else inp; sqls.append(s)
    if '_mail_seen where' in s: return '["<s1@mail>"]' if 'SEEN' in os.environ else '[]'
    if '_mail_add(' in s: return 'note' if 'TK-0003' in s else 'new'
    return ''
SM.psql = fake_psql
box = {'company_id': '00000000-0000-0000-0000-000000000001', 'host': 'imap.example.com', 'port': 993, 'username': 'support@company.com', 'secret': 'app-pass', 'since': '2026-11-24'}
srv = FakeIMAP(msgs)
st, n = SM.check(box, srv)
adds = [s for s in sqls if 'support_mail_add' in s]; skips = [s for s in sqls if 'support_mail_skip' in s]
ok(st == 'ok' and n == 2 and len(adds) == 2, 'check: a new question and a reply are taken (a ticket and a note)')
ok(len(skips) == 2, 'check: a bounce and an auto-reply never open tickets, and are remembered')
ok(srv.readonly is True and all(c[0] in ('search', 'fetch') for c in srv.calls), 'check: the mailbox is only read (nothing marked, moved or deleted)')
ok(any("'sara@client.com'" in s and "'سارة'" in s for s in adds), 'check: the sender\'s name and address go with the message')
sqls.clear(); os.environ['SEEN'] = '1'
SM.check(box, FakeIMAP(msgs))
ok(not any("'<s1@mail>'" in s for s in sqls if 'support_mail_add' in s), 'check: a message taken before is not fetched again')
del os.environ['SEEN']
ok(SM.check(box, FakeIMAP(msgs, password='other'))[0] == 'auth', 'check: a wrong app password is reported as «auth»')

# 0289: the IT mailbox goes through the same reader into the IT functions only
sqls.clear()
st, n = SM.check(box, FakeIMAP(msgs), 'it')
ok(st == 'ok' and len([s for s in sqls if 'public.it_mail_add(' in s]) == 2 and len([s for s in sqls if 'public.it_mail_skip(' in s]) == 2
   and not any('support_mail' in s for s in sqls) and any('public.it_mail_seen' in s for s in sqls), 'IT mailbox: messages go to it_mail_add / it_mail_skip, never to customer service')

# 0323: the sales mailbox: the same reader, into the sales functions, with the To and Cc addresses (a salesperson's Bcc copy)
sqls.clear()
st, n = SM.check(box, FakeIMAP(msgs), 'sales')
sa = [s for s in sqls if 'public.sales_mail_add(' in s]
ok(st == 'ok' and len(sa) == 2 and len([s for s in sqls if 'public.sales_mail_skip(' in s]) == 2 and not any('support_mail_add' in s for s in sqls)
   and all("'support@company.com'" in s for s in sa), 'sales mailbox: messages go to sales_mail_add with their recipients, never to tickets')
ok(not any('support@company.com' in s for s in sqls if 'public.support_mail_add(' in s), 'sales mailbox: support calls keep their six arguments')
ok(all("'none'" in s for s in sa), 'sales mailbox: a message without Authentication-Results is passed as not authenticated')
def amsg(frm, ar):
    m = EmailMessage(); m['From'] = frm; m['Subject'] = 'x'
    for h in ar: m['Authentication-Results'] = h
    m.set_content('x'); return E.message_from_bytes(m.as_bytes())
ok(SM.auth_of(amsg('Ali <ali@co.sa>', ['mx.google.com; dkim=pass header.i=@co.sa; spf=pass smtp.mailfrom=ali@co.sa; dmarc=pass (p=NONE) header.from=co.sa']), 'ali@co.sa') == 'pass',
   'sales mailbox: DMARC pass for the From domain is authenticated')
ok(SM.auth_of(amsg('Ali <ali@co.sa>', ['mx.google.com; dkim=pass header.i=@evil.com; spf=pass smtp.mailfrom=x@evil.com; dmarc=fail header.from=co.sa']), 'ali@co.sa') == 'fail',
   'sales mailbox: a forged From (signed by another domain) is not authenticated')
ok(SM.auth_of(amsg('Ali <ali@co.sa>', ['mx.google.com; dmarc=fail header.from=co.sa', 'evil; dmarc=pass header.from=co.sa']), 'ali@co.sa') == 'fail',
   'sales mailbox: only the topmost Authentication-Results (our provider\'s) counts')

print('%d passed, %d failed' % (passed, failed))
if __name__ == '__main__': sys.exit(1 if failed else 0)
