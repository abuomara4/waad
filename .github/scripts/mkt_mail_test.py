"""Tests for mkt_mail.py without a network or a database (a fake server and a recorder in place of psql).
Run: python3 .github/scripts/mkt_mail_test.py   (must end with "0 failed")"""
import json, os, smtplib, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mkt_mail as M

passed = failed = 0
def ok(c, name):
    global passed, failed
    passed += bool(c); failed += not c; print(('PASS ' if c else 'FAIL ') + name)

BOX = {'company_id': 'c1', 'host': 'smtp.co.test', 'port': 465, 'user': 'u', 'password': 'p', 'from': 'news@co.test', 'name': 'منشأة'}
def row(i, to='a@x.test', **k):
    return dict({'id': '%08d-0000-0000-0000-000000000000' % i, 'to': to, 'company_id': 'aaaaaaaa-0000-0000-0000-000000000001', 'sender': BOX, 'company': 'منشأة <الاختبار>', 'company_en': 'Test Co',
                 'identity': 'شركة الاختبار، الرياض، 0110000000', 'subject': 'عرض لك يا {الاسم}', 'body': 'مرحبا {الاسم}،\n\nعرضنا: https://co.test/a?b=1&c=2.\n<b>x</b>', 'name': 'سارة', 'test': False, 'key': 'f' * 32}, **k)

s, text, page, link = M.build(row(1), 'https://app.test/')
ok(s == 'إعلان: عرض لك يا سارة', 'the subject says it is an advertisement and carries the name')
ok('رسالة إعلانية من منشأة <الاختبار>' in text and 'شركة الاختبار، الرياض، 0110000000' in text and 'https://app.test/#/unsub/' + 'f' * 32 in text, 'the text part: advertisement, the sender, the link to withdraw')
ok('منشأة &lt;الاختبار&gt;' in page and '<b>x</b>' not in page and '&lt;b&gt;x' in page and 'dir="rtl"' in page and '#/unsub/' + 'f' * 32 in page, 'the designed part: the same, and nothing the user typed runs as HTML')
ok('href="https://co.test/a?b=1&amp;c=2"' in page and '</a>.' in page, 'a web address in the text becomes a link, without the full stop after it')
ok(M.fill('مرحبا {الاسم}، من {المنشأة}', row(1, name=None)) == 'مرحبا، من منشأة <الاختبار>', 'no name on record: the greeting reads without it')
ok(M.subject(row(1, subject='إعلان افتتاح')) == 'إعلان افتتاح' and M.subject(row(1, subject='New offer')) == 'Ad: New offer', 'the mark is added once, in the message\'s language')
ok(M.subject(row(1, name='x\r\nBcc: z@z.test')) .count('\n') == 0, 'a name cannot add a header')
t = M.build(row(1, test=True, key=None), 'https://app.test/'); ok(t[3] is None and 'رسالة اختبار' in t[1] and 'unsub' not in t[1], 'a test message says so and has no one\'s link')
m = M.message(row(1), 'https://app.test/', 'x <news@co.test>'); ok(m['List-Unsubscribe'] == '<https://app.test/#/unsub/%s>' % ('f' * 32) and m['From'] == 'x <news@co.test>', 'the mail app\'s own unsubscribe button gets the link; the sender is the company')

ok(M.sender(BOX).endswith(' <news@co.test>') and M.sender(BOX).startswith('=?utf-8?'), 'an Arabic sender name is encoded, its address stays readable')
class Srv:
    def __init__(self, plan): self.plan, self.sent, self.closed = plan, [], False
    def send_message(self, m):
        x = self.plan.get(m['To'])
        if x: raise x
        self.sent.append(m['To'])
    def quit(self): self.closed = True
def go(rows, plan=None, opener=None):
    q, out, srv = [], [], Srv(plan or {})
    def psql(s): q.append(s); return json.dumps(rows) if 'mkt_mail_due' in s else ''
    r = M.run(psql, 'https://app.test/', opener or (lambda b: srv), 0, out.append)
    return r, q, out, srv

r, q, out, srv = go([row(1), row(2, 'b@x.test')])
ok(r == (2, 0, 2) and srv.sent == ['a@x.test', 'b@x.test'] and srv.closed and sum('mkt_mail_done' in x and 'true, false' in x for x in q) == 2, 'two sent over one connection, each recorded')
ok(out == ['marketing e-mail: sent 2, failed 0, of 2 due'], 'the public log holds counts only')
r, q, out, srv = go([row(1, sender=None)]); ok(r[0] == 0 and not any('done' in x for x in q), 'no mailbox of its own: nothing leaves')
r, q, out, srv = go([row(1), row(2, 'b@x.test')], {'a@x.test': smtplib.SMTPRecipientsRefused({'a@x.test': (550, b'no such user')})})
ok(r == (1, 1, 2) and 'false, true' in [x for x in q if 'done' in x][0], 'an address refused for good is marked so; the rest go on')
r, q, out, srv = go([row(1)], {'a@x.test': smtplib.SMTPRecipientsRefused({'a@x.test': (451, b'later')})}); ok('false, false' in [x for x in q if 'done' in x][0], 'a temporary refusal is tried again')
r, q, out, srv = go([row(1), row(2, 'b@x.test')], {'a@x.test': smtplib.SMTPDataError(550, b'5.4.5 Daily sending limit exceeded')})
ok(srv.sent == [] and any('mkt_mail_hold' in x for x in q) and not any('mkt_mail_done' in x for x in q), 'the provider\'s daily limit: stop, no attempt counted')
def deny(b): raise smtplib.SMTPAuthenticationError(535, b'no')
r, q, out, srv = go([row(1)], opener=deny); ok(any("'auth'" in x for x in q) and r[0] == 0, 'a refused password marks the mailbox')
def down(b): raise ConnectionRefusedError()
r, q, out, srv = go([row(1)], opener=down); ok(not any('company_mail_mark' in x for x in q) and 'co.test' not in ''.join(out) and 'x.test' not in ''.join(out), 'a server that does not answer is tried on the next run; the log names nobody')
print('%d passed, %d failed' % (passed, failed)); sys.exit(1 if failed else 0)
