"""Tests for recruit_mail.py without a network or a database: a fake mail server and a recorder in place of psql.
Run: python3 .github/scripts/recruit_mail_test.py   (must end with "0 failed")"""
import os, sys, re
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import recruit_mail as RM
from email.message import EmailMessage

passed = failed = 0
def ok(c, name):
    global passed, failed
    passed += bool(c); failed += not c; print(('PASS ' if c else 'FAIL ') + name)

def message(frm, subject, body, files, mid):
    m = EmailMessage(); m['From'] = frm; m['To'] = 'jobs@company.com'; m['Subject'] = subject; m['Message-ID'] = mid; m['Date'] = 'Tue, 01 Dec 2026 09:30:00 +0300'
    m.set_content(body)
    for name, maintype, subtype, data in files: m.add_attachment(data, maintype=maintype, subtype=subtype, filename=name)
    return m.as_bytes()

PDF = b'%PDF-1.4 sample cv'
msgs = [
    message('"فهد العتيبي" <fahad@mail.com>', 'التقديم على وظيفة محاسب', 'جوالي 0551234567', [('Fahad CV.pdf', 'application', 'pdf', PDF)], '<a1@mail>'),
    message('Sara <sara@mail.com>', '=?utf-8?b?2LPZitix2KrZiiDYp9mE2LDYp9iq2YrYqQ==?=', 'Regards', [('sara.docx', 'application', 'vnd.openxmlformats-officedocument.wordprocessingml.document', b'PK\x03\x04docx'), ('photo.png', 'image', 'png', b'\x89PNG data')], '<a2@mail>'),
    message('Shop <offers@shop.com>', 'Big sale', 'no attachment here', [], '<a3@mail>'),
    message('Bob <bob@mail.com>', 'Invoice', 'see attached', [('invoice.zip', 'application', 'zip', b'PK zip')], '<a4@mail>'),
    message('Big <big@mail.com>', 'CV', 'large', [('big.pdf', 'application', 'pdf', b'x' * (RM.MAX_FILE + 1))], '<a5@mail>'),
]

# ---- parsing ----
import email as E
p = RM.cv_parts(E.message_from_bytes(msgs[0]))
ok(len(p) == 1 and p[0][0] == 'Fahad CV.pdf' and p[0][1] == 'application/pdf' and p[0][2] == PDF, 'parsing: a PDF CV is taken with its name and bytes')
p = RM.cv_parts(E.message_from_bytes(msgs[1]))
ok([x[1] for x in p] == ['application/vnd.openxmlformats-officedocument.wordprocessingml.document', 'image/png'], 'parsing: a Word CV and a picture are both taken')
ok(RM.text_of(E.message_from_bytes(msgs[1]).get('Subject')) == 'سيرتي الذاتية', 'parsing: an encoded Arabic subject is decoded')
ok(RM.cv_parts(E.message_from_bytes(msgs[2])) == [] and RM.cv_parts(E.message_from_bytes(msgs[3])) == [] and RM.cv_parts(E.message_from_bytes(msgs[4])) == [],
   'parsing: no attachment, a ZIP and a file over 3 MB are not CVs')
ok('0551234567' in RM.body_text(E.message_from_bytes(msgs[0])), 'parsing: the plain-text body is read (for a phone number)')

# ---- a fake mail server: answers searches and fetches, and fails the test on anything that would change the mailbox ----
class FakeIMAP:
    def __init__(self, raw, password='app-pass'):
        self.raw, self.pw, self.calls, self.readonly = raw, password, [], None
    def login(self, u, p):
        if p != self.pw: raise RM.imaplib.IMAP4.error('AUTHENTICATIONFAILED')
    def select(self, box, readonly=False): self.readonly = readonly; return 'OK', [b'5']
    def uid(self, cmd, *a):
        self.calls.append((cmd, a))
        if cmd == 'search': return 'OK', [b' '.join(str(i + 1).encode() for i in range(len(self.raw)))]
        if cmd == 'fetch':
            i = int(a[0]) - 1; what = a[1]
            if 'BODY.PEEK' not in what: raise AssertionError('a fetch that would mark the message as read: ' + what)
            if 'HEADER.FIELDS' in what:
                mid = re.search(rb'Message-ID: (<[^>]+>)', self.raw[i]).group(1)
                return 'OK', [(b'%d (RFC822.SIZE %d BODY[HEADER.FIELDS (MESSAGE-ID)] {40}' % (i + 1, len(self.raw[i])), b'Message-ID: ' + mid + b'\r\n\r\n'), b')']
            return 'OK', [(b'%d (BODY[] {%d}' % (i + 1, len(self.raw[i])), self.raw[i]), b')']
        raise AssertionError('a command that would change the mailbox: ' + cmd)
    def store(self, *a): raise AssertionError('store')
    def expunge(self, *a): raise AssertionError('expunge')
    def logout(self): pass

sqls = []
def fake_psql(q, inp=None):
    s = q if q is not None else inp; sqls.append(s)
    if 'recruit_mail_seen where' in s: return '["<a1@mail>|Fahad CV.pdf"]' if 'SEEN' in os.environ else '[]'
    if 'mail_application_add' in s: return 'candidate' if 'محاسب' in s else 'inbox'
    return ''
RM.psql = fake_psql
box = {'company_id': '00000000-0000-0000-0000-000000000001', 'host': 'imap.example.com', 'port': 993, 'username': 'jobs@company.com', 'secret': 'app-pass', 'since': '2026-11-24'}
srv = FakeIMAP(msgs)
st, n = RM.check(box, srv)
adds = [s for s in sqls if 'mail_application_add' in s]; skips = [s for s in sqls if 'recruit_mail_skip' in s]
ok(st == 'ok' and n == 3 and len(adds) == 3, 'check: 3 CVs taken from 2 applications (Fahad\'s PDF; Sara\'s Word file and picture)')
ok(len(skips) == 3, 'check: the 3 messages without a CV are remembered so they are not fetched again')
ok(srv.readonly is True and all(c[0] in ('search', 'fetch') for c in srv.calls), 'check: the mailbox is opened read-only and only searched and read (nothing marked, moved or deleted)')
ok(any("'جوالي 0551234567" in s or 'جوالي 0551234567' in s for s in adds) and any("'فهد العتيبي'" in s for s in adds), 'check: the sender\'s name and the message text go with the CV')
ok(all("'<a1@mail>'" in s or "'<a2@mail>'" in s for s in adds), 'check: each CV carries its message\'s Message-ID (taken once)')
sqls.clear(); os.environ['SEEN'] = '1'
st, n = RM.check(box, FakeIMAP(msgs))
ok(not any("'<a1@mail>'" in s for s in sqls if 'mail_application_add' in s), 'check: a message taken before is not fetched again')
del os.environ['SEEN']
ok(RM.check(box, FakeIMAP(msgs, password='other'))[0] == 'auth', 'check: a wrong app password is reported as «auth» (shown to HR), nothing taken')

# ---- Microsoft 365 (0337): a refresh token for a short-lived one, XOAUTH2, the same read-only reading ----
class FakeMS(FakeIMAP):
    def __init__(self, raw, token='tok-1'):
        super().__init__(raw); self.token, self.auth = token, None
    def login(self, u, p): raise AssertionError('a password login to Microsoft')
    def authenticate(self, mech, cb):
        self.auth = (mech, cb(b''))
        if mech != 'XOAUTH2' or self.auth[1] != RM.xoauth2('jobs@co.sa', self.token): raise RM.imaplib.IMAP4.error('AUTHENTICATE failed')
ok(RM.xoauth2('a@b.sa', 'T') == b'user=a@b.sa\x01auth=Bearer T\x01\x01', 'microsoft: the XOAUTH2 answer has the user and the bearer token')
posts = []
def fake_post(url, data): posts.append((url, data.decode())); return {'access_token': 'tok-1', 'refresh_token': 'refresh-2'}
msbox = {'company_id': '00000000-0000-0000-0000-000000000002', 'host': 'outlook.office365.com', 'port': 993, 'username': 'jobs@co.sa', 'client_id': 'cid-1', 'refresh': 'refresh-1', 'since': '2026-11-24'}
sqls.clear(); ms = FakeMS(msgs)
st, n = RM.check(msbox, ms, fake_post)
ok(st == 'ok' and n == 3 and ms.auth[0] == 'XOAUTH2' and ms.readonly is True and all(c[0] in ('search', 'fetch') for c in ms.calls), 'microsoft: signed in with XOAUTH2 and read read-only like the others')
ok(posts and posts[0][0] == RM.MS_TOKEN and 'grant_type=refresh_token' in posts[0][1] and 'refresh_token=refresh-1' in posts[0][1] and 'client_id=cid-1' in posts[0][1], 'microsoft: the kept refresh token is traded at Microsoft''s token address')
ok(any('recruit_mailbox_ms_token' in s and "'refresh-2'" in s for s in sqls), 'microsoft: the new refresh token Microsoft returns is kept for the next run')
ok(RM.check(msbox, FakeMS(msgs), lambda u, d: {})[0] == 'auth', 'microsoft: a revoked link is reported as «auth», nothing taken')

print('%d passed, %d failed' % (passed, failed))
if __name__ == '__main__': sys.exit(1 if failed else 0)
