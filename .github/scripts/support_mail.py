"""Customer e-mails from each company's own support mailbox → service tickets (0188). Run by notify.yml every 10 minutes with DB set.
READ-ONLY like the recruitment mailbox: EXAMINE + BODY.PEEK, nothing is marked as read, moved, deleted or sent. A message whose subject
carries a ticket number (TK-0001) from the same sender becomes a customer note on that ticket, any other message a new ticket
(support_mail_add). Every message looked at is remembered (support_mail_seen). The Actions log is public: counts only.
0289: the IT department's own mailbox (it_mailboxes) is read the same way: a staff member's e-mail becomes an IT ticket, a reply naming
IT-0001 a note on it (it_mail_add / it_mail_skip / it_mail_seen / it_mailboxes_due / it_mailbox_result).
0323: the sales mailbox (sales_mailboxes) the same way: a customer's mail lands on its record, a salesperson's mail with the mailbox in
Bcc on the recipient's (sales_mail_add also receives the To and Cc addresses, and auth_of(): whether the receiving server authenticated
the sender's domain — only then is a member's address filed as the company's outgoing mail; a forged From stays incoming).
Tests: python3 .github/scripts/support_mail_test.py"""
import email, html, imaplib, json, os, re, socket, ssl, sys
from datetime import datetime
from email.utils import parseaddr
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import recruit_mail as RM   # the same database call, quoting and header decoding

MAX_MSG = 10 * 1048576
PER_RUN = 60

def psql(q, inp=None): return RM.psql(q, inp)

def plain(msg):
    """the readable text of a message: the plain part, else the HTML part without tags; the quoted earlier message is cut"""
    txt, htm = '', ''
    for part in msg.walk():
        if part.is_multipart() or part.get_filename(): continue
        ct = part.get_content_type()
        try: s = (part.get_payload(decode=True) or b'').decode(part.get_content_charset() or 'utf-8', 'replace')
        except Exception: s = ''
        if ct == 'text/plain' and not txt: txt = s
        elif ct == 'text/html' and not htm: htm = s
    if not txt and htm:
        h = re.sub(r'(?is)<(script|style).*?</\1>', ' ', htm)
        h = re.sub(r'(?i)<br\s*/?>|</p>|</div>', '\n', h)
        txt = html.unescape(re.sub(r'<[^>]+>', ' ', h))
    out = []
    for line in txt.replace('\r', '').split('\n'):
        l = line.strip()
        if l.startswith('>'): continue
        if re.match(r'^(On .{4,200} wrote:|في .{4,200} كتب.*:|-----\s*Original Message|From:\s.+@)', l): break   # the earlier message quoted below
        out.append(line.rstrip())
    return re.sub(r'\n{3,}', '\n\n', '\n'.join(out)).strip()[:5000]

def auth_of(msg, addr):
    """'pass' when the receiving mail server authenticated the From domain: DMARC pass for it, or a DKIM signature / SPF pass of the same
    domain. Only the topmost Authentication-Results header counts (the one our own mailbox provider added; lower ones may be the sender's)."""
    dom = (addr or '').rsplit('@', 1)[-1].lower() if '@' in (addr or '') else ''
    ar = msg.get_all('Authentication-Results') or []
    if not dom or not ar: return 'none'
    h = re.sub(r'\s+', ' ', str(ar[0])).lower()
    same = lambda d: d == dom or d.endswith('.' + dom)   # the From domain itself or one of its own subdomains
    for m in re.finditer(r'\bdmarc=pass\b[^;]*?header\.from=([a-z0-9.-]+)', h):
        if m.group(1) == dom: return 'pass'
    for m in re.finditer(r'\bdkim=pass\b[^;]*?header\.(?:d|i)=@?([a-z0-9.-]+)', h):
        if same(m.group(1)): return 'pass'
    for m in re.finditer(r'\bspf=pass\b[^;]*?smtp\.mailfrom=(?:[^@; ]*@)?([a-z0-9.-]+)', h):
        if same(m.group(1)): return 'pass'
    return 'fail'

def import_message(company, key, raw, pre='support'):
    msg = email.message_from_bytes(raw)
    name, addr = parseaddr(RM.text_of(msg.get('From')))
    if re.search(r'(?i)^(mailer-daemon|postmaster|no-?reply)', addr or '') or (msg.get('Auto-Submitted', 'no').lower() != 'no'):
        psql("select public.%s_mail_skip(%s, %s)" % (pre, RM.lit(company), RM.lit(key))); return 'skipped'   # bounces and auto-replies never open tickets
    q = "select public." + pre + "_mail_add(%s, %s, %s, %s, %s, %s" % (RM.lit(company), RM.lit(key), RM.lit(name), RM.lit(addr), RM.lit(RM.text_of(msg.get('Subject'))), RM.lit(plain(msg)))
    if pre == 'sales': q += ", %s, %s" % (RM.lit(', '.join(x for x in (RM.text_of(msg.get('To')), RM.text_of(msg.get('Cc'))) if x)[:1000]), RM.lit(auth_of(msg, addr)))   # 0323: whom a salesperson wrote to; authenticated?
    q += ");"
    return psql(None, q)

def check(box, imap=None, pre='support'):
    seen = set(json.loads(psql("select coalesce(json_agg(k), '[]') from public.%s_mail_seen where company_id = %s" % (pre, RM.lit(box['company_id'])))))
    taken = 0
    try:
        M = imap or imaplib.IMAP4_SSL(box['host'], box['port'], ssl_context=ssl.create_default_context(), timeout=40)
        M.login(box['username'], box['secret'])
        M.select('INBOX', readonly=True)
        since = datetime.strptime(box['since'], '%Y-%m-%d').strftime('%d-%b-%Y')
        typ, data = M.uid('search', None, 'SINCE', since)
        done = 0
        for uid in (data[0] or b'').split()[-400:]:
            typ, h = M.uid('fetch', uid, '(RFC822.SIZE BODY.PEEK[HEADER.FIELDS (MESSAGE-ID)])')
            head = b''.join(x[1] for x in h if isinstance(x, tuple))
            mid = RM.text_of(email.message_from_bytes(head).get('Message-ID')) or 'uid:' + uid.decode()
            size = int((re.search(rb'RFC822\.SIZE (\d+)', b''.join(x[0] if isinstance(x, tuple) else x for x in h)) or [0, b'0'])[1])
            if mid in seen: continue
            if size > MAX_MSG:
                psql("select public.%s_mail_skip(%s, %s)" % (pre, RM.lit(box['company_id']), RM.lit(mid))); continue
            if done >= PER_RUN: break
            typ, d = M.uid('fetch', uid, '(BODY.PEEK[])')
            raw = b''.join(x[1] for x in d if isinstance(x, tuple))
            taken += import_message(box['company_id'], mid, raw, pre) in ('new', 'note')
            done += 1
        try: M.logout()
        except Exception: pass
        return 'ok', taken
    except imaplib.IMAP4.error: return 'auth', taken
    except (socket.error, ssl.SSLError, OSError): return 'connect', taken
    except Exception: return 'error', taken

def run(pre, label):
    try: boxes = json.loads(psql("select coalesce(json_agg(x), '[]') from public.%s_mailboxes_due() x" % pre))
    except RM.DbError: print('%s: not available yet (database not updated)' % label); return
    tot, bad = 0, 0
    for box in boxes:
        try:
            status, n = check(box, None, pre)
            psql("select public.%s_mailbox_result(%s, %s, %d)" % (pre, RM.lit(box['company_id']), RM.lit(status), n))
        except RM.DbError: status, n = 'error', 0
        tot += n; bad += status != 'ok'
    print('%s: %d mailboxes, %d messages taken, %d not reachable' % (label, len(boxes), tot, bad))   # counts only (public log)

def main():
    run('support', 'support mail')
    run('it', 'IT mail')   # 0289
    run('sales', 'sales mail')   # 0323

if __name__ == '__main__':
    if not re.sub(r'\s', '', os.environ.get('DB', '')).startswith(('postgres://', 'postgresql://')): print('support mail: no database'); sys.exit(0)
    main()
