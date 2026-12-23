"""CVs from each company's recruitment e-mail (0178). Run by notify.yml every 10 minutes with DB = the database URL.
READ-ONLY: the mailbox is opened with EXAMINE (no flags change) and messages are fetched with BODY.PEEK, so nothing is marked as read,
moved, deleted or sent. Only attachments that are CVs (PDF, Word, picture, up to 3 MB) are taken; each one goes to
mail_application_add, which makes a candidate (subject names an open opening) or an inbox line for HR. Every message looked at is
remembered (recruit_mail_seen) so it is fetched once. The Actions log is public: it prints counts only, never an address or a name.
Microsoft 365 / Outlook (0337): no app passwords there, so the company links the mailbox with Microsoft sign-in (server function
«msmail»); each run trades the kept refresh token for a short-lived one at Microsoft and signs in with XOAUTH2, same read-only reading.
Tests: python3 .github/scripts/recruit_mail_test.py (a fake mail server, the real parsing)."""
import base64, email, imaplib, json, os, re, socket, ssl, subprocess, sys, urllib.error, urllib.parse, urllib.request
from datetime import date, datetime, timedelta, timezone
from email.header import decode_header, make_header
from email.utils import parseaddr, parsedate_to_datetime

CV_MIME = {'pdf': 'application/pdf', 'doc': 'application/msword', 'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
           'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'webp': 'image/webp'}
MAX_FILE = 3 * 1048576          # the same limit as a CV uploaded in the app
MAX_MSG = 20 * 1048576          # a bigger message is skipped without being fetched
PER_RUN = 40                    # messages per mailbox per run (the next run continues)

MS_TOKEN = 'https://login.microsoftonline.com/organizations/oauth2/v2.0/token'
MS_SCOPE = 'offline_access https://outlook.office.com/IMAP.AccessAsUser.All'

class DbError(Exception): pass   # carries no command and no output: the database URL is in the command, and the log is public

def psql(q, inp=None):
    db = re.sub(r'\s', '', os.environ.get('DB', ''))
    args = ['psql', '-X', '-q', '-At', '-v', 'ON_ERROR_STOP=1', '-d', db]
    r = subprocess.run(args + (['-f', '-'] if inp is not None else ['-c', q]), input=inp if inp is not None else None, capture_output=True, text=True)
    if r.returncode: raise DbError('database call failed')
    return r.stdout.strip()

def lit(x):   # a SQL string literal (or null)
    return 'null' if x is None else "'" + str(x).replace("'", "''") + "'"

def text_of(h):   # a header as readable text (=?utf-8?b?…?= decoded)
    try: return str(make_header(decode_header(h or ''))).strip()
    except Exception: return (h or '').strip()

def cv_parts(msg):
    """the CV attachments of a message: [(file name, mime, bytes)] — by the file's extension, else its declared type"""
    out = []
    for part in msg.walk():
        if part.is_multipart(): continue
        name = text_of(part.get_filename() or '')
        ext = name.rsplit('.', 1)[-1].lower() if '.' in name else ''
        mime = CV_MIME.get(ext) or (part.get_content_type() if part.get_content_type() in CV_MIME.values() else None)
        if not mime or not (name or part.get('Content-Disposition', '').lower().startswith('attachment')): continue
        data = part.get_payload(decode=True) or b''
        if 0 < len(data) <= MAX_FILE: out.append((name or 'cv.' + (ext or 'pdf'), mime, data))
    return out

def body_text(msg):   # the plain text of the message (for a phone number), first 4,000 characters
    for part in msg.walk():
        if part.get_content_type() == 'text/plain' and not part.get_filename():
            try: return (part.get_payload(decode=True) or b'').decode(part.get_content_charset() or 'utf-8', 'replace')[:4000]
            except Exception: return ''
    return ''

def import_message(company, key, raw):
    """one fetched message → its CVs into Waad. Returns the results ('candidate' / 'inbox' / 'attached' / 'seen' / 'skipped')"""
    msg = email.message_from_bytes(raw)
    name, addr = parseaddr(text_of(msg.get('From')))
    subj = text_of(msg.get('Subject'))
    try: when = parsedate_to_datetime(msg.get('Date')).astimezone(timezone.utc).isoformat()
    except Exception: when = None
    parts = cv_parts(msg)
    if not parts:
        psql("select public.recruit_mail_skip(%s, %s)" % (lit(company), lit(key))); return []
    res, body = [], body_text(msg)
    for fname, mime, data in parts:
        q = "select public.mail_application_add(%s, %s, %s, %s, %s, %s, %s, %s, %s, %s);" % (lit(company), lit(key), lit(name), lit(addr), lit(subj), lit(body),
              lit(fname[:120]), lit(mime), lit(base64.b64encode(data).decode()), lit(when) + '::timestamptz' if when else 'null')
        res.append(psql(None, q))   # through stdin: a CV is too long for a command-line argument
    return res

def xoauth2(user, token):   # the IMAP XOAUTH2 initial answer (RFC 7628 style, as Microsoft documents it)
    return ('user=%s\x01auth=Bearer %s\x01\x01' % (user, token)).encode()

def _post(url, data):
    try:
        with urllib.request.urlopen(urllib.request.Request(url, data=data, headers={'Content-Type': 'application/x-www-form-urlencoded'}), timeout=30) as r: return json.loads(r.read().decode())
    except urllib.error.HTTPError: return {}   # 400 invalid_grant: the link was revoked or expired; reported as «auth»

def ms_access(box, post=None):
    """a short-lived token from the kept refresh token; Microsoft answers with a new refresh token, kept for the next run"""
    j = (post or _post)(MS_TOKEN, urllib.parse.urlencode({'client_id': box['client_id'], 'grant_type': 'refresh_token', 'refresh_token': box['refresh'], 'scope': MS_SCOPE}).encode())
    if j.get('refresh_token') and j['refresh_token'] != box['refresh']:
        psql(None, "select public.recruit_mailbox_ms_token(%s, %s);" % (lit(box['company_id']), lit(j['refresh_token'])))   # through stdin, never on a command line
    return j.get('access_token')

def check(box, imap=None, post=None):
    """one company's mailbox: returns (status, number of CVs taken)"""
    seen = set(json.loads(psql("select coalesce(json_agg(k), '[]') from public.recruit_mail_seen where company_id = %s" % lit(box['company_id']))))
    taken = 0
    try:
        M = imap or imaplib.IMAP4_SSL(box['host'], box['port'], ssl_context=ssl.create_default_context(), timeout=40)
        if box.get('client_id'):   # Microsoft 365 (0337)
            tok = ms_access(box, post)
            if not tok: return 'auth', taken
            M.authenticate('XOAUTH2', lambda _: xoauth2(box['username'], tok))
        else: M.login(box['username'], box['secret'])
        M.select('INBOX', readonly=True)                       # EXAMINE: read-only
        since = datetime.strptime(box['since'], '%Y-%m-%d').strftime('%d-%b-%Y')
        typ, data = M.uid('search', None, 'SINCE', since)
        uids = (data[0] or b'').split()[-400:]
        done = 0
        for uid in uids:
            typ, h = M.uid('fetch', uid, '(RFC822.SIZE BODY.PEEK[HEADER.FIELDS (MESSAGE-ID)])')
            head = b''.join(x[1] for x in h if isinstance(x, tuple))
            mid = text_of(email.message_from_bytes(head).get('Message-ID')) or 'uid:' + uid.decode()
            size = int((re.search(rb'RFC822\.SIZE (\d+)', b''.join(x[0] if isinstance(x, tuple) else x for x in h)) or [0, b'0'])[1])
            if mid in seen or any(k.startswith(mid + '|') for k in seen): continue
            if size > MAX_MSG:
                psql("select public.recruit_mail_skip(%s, %s)" % (lit(box['company_id']), lit(mid))); continue
            if done >= PER_RUN: break
            typ, d = M.uid('fetch', uid, '(BODY.PEEK[])')
            raw = b''.join(x[1] for x in d if isinstance(x, tuple))
            taken += sum(r in ('candidate', 'inbox', 'attached') for r in import_message(box['company_id'], mid, raw))
            done += 1
        try: M.logout()
        except Exception: pass
        return 'ok', taken
    except imaplib.IMAP4.error:
        return 'auth', taken
    except (socket.error, ssl.SSLError, OSError):
        return 'connect', taken
    except Exception:
        return 'error', taken

def main():
    try: boxes = json.loads(psql("select coalesce(json_agg(x), '[]') from public.recruit_mailboxes_due() x"))
    except DbError: print('recruitment mail: not available yet (database not updated)'); return   # e.g. the minutes before migration 0178 is applied
    try: boxes += json.loads(psql("select coalesce(json_agg(x), '[]') from public.recruit_mailboxes_ms_due() x"))   # 0337: Microsoft 365 mailboxes
    except DbError: pass
    tot, bad = 0, 0
    for box in boxes:
        try:
            status, n = check(box)
            psql("select public.recruit_mailbox_result(%s, %s, %d)" % (lit(box['company_id']), lit(status), n))
        except DbError: status, n = 'error', 0   # one company's problem never stops the others (nor fails the job)
        tot += n; bad += status != 'ok'
    print('recruitment mail: %d mailboxes, %d CVs taken, %d not reachable' % (len(boxes), tot, bad))   # counts only (public log)

if __name__ == '__main__':
    if not re.sub(r'\s', '', os.environ.get('DB', '')).startswith(('postgres://', 'postgresql://')): print('recruitment mail: no database'); sys.exit(0)
    main()
