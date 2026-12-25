#!/usr/bin/env python3
"""0357: the companies' public websites (every notify run, about every 10 minutes) and the periodic sanctions re-check inside the database.
A company chooses the address, so every connection is guarded (server-side request forgery):
  - http/https on ports 80/443 only, a host name (never a bare IP), no user:password;
  - the name is resolved once and EVERY address must be public (webhook_send.addr_ok: no private, loopback, link-local, metadata…), nor an
    IPv6 form that carries an IPv4 address inside (NAT64, 6to4, Teredo);
  - the connection goes to the vetted address itself (a second DNS answer cannot move it); a redirect goes through the same checks again;
  - 8 seconds per connection; only the status line and headers are read, never the page's content.
The Actions log is public: counts only, never a name, an address or an error's text. Tests: web_monitor_test.py (no network)."""
import concurrent.futures, datetime, http.client, ipaddress, json, os, re, socket, ssl, subprocess, sys, time, urllib.parse
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import webhook_send as W

TIMEOUT, HOPS, TOTAL = 8, 3, 150   # seconds a connection, redirects followed, seconds for the whole run
TUNNEL = [ipaddress.ip_network(n) for n in ('64:ff9b::/96', '64:ff9b:1::/48', '2002::/16', '2001::/32', '::/96')]

class Bad(Exception):
    """a short code only: dns, private, cert, timeout, conn, http, redirect"""

def parse(url):
    try:
        u = urllib.parse.urlsplit(url); port = u.port or (443 if u.scheme == 'https' else 80)
    except ValueError:
        raise Bad('redirect')
    if u.scheme not in ('http', 'https') or not u.hostname or u.username is not None or u.password is not None or port not in (80, 443): raise Bad('redirect')
    h = u.hostname.rstrip('.')
    if '.' not in h or re.search(r'(^|\.)[0-9x]+$', h, re.I) or ':' in h: raise Bad('private')   # a bare IP in any writing
    return u.scheme, h, port, (u.path or '/') + ('?' + u.query if u.query else '')

def resolve(host, port, getaddrinfo=socket.getaddrinfo):
    try:
        ip = W.resolve(host, port, getaddrinfo)
        for i in getaddrinfo(host, port, type=socket.SOCK_STREAM):
            a = ipaddress.ip_address(i[4][0].split('%')[0])
            if not W.addr_ok(i[4][0]) or (a.version == 6 and any(a in n for n in TUNNEL)): raise Bad('private')
        return ip   # the address vetted by webhook_send; the second answer is only a further check
    except W.Refused as e:
        raise Bad('dns' if str(e) == 'dns' else 'private')
    except (socket.gaierror, OSError, UnicodeError, ValueError):
        raise Bad('dns')

class Conn(http.client.HTTPConnection):
    def __init__(self, scheme, host, port, ip, timeout):
        super().__init__(host, port, timeout=timeout); self.ip, self.scheme, self.cert = ip, scheme, None
    def connect(self):
        s = socket.create_connection((self.ip, self.port), self.timeout)
        if self.scheme == 'https':
            s = ssl.create_default_context().wrap_socket(s, server_hostname=self.host); self.cert = s.getpeercert()
        self.sock = s

def fetch(url, getaddrinfo=socket.getaddrinfo, conn=Conn, timeout=TIMEOUT):
    """(status, certificate's last day of the first https address); raises Bad"""
    cert = None
    for hop in range(HOPS + 1):
        scheme, host, port, path = parse(url); ip = resolve(host, port, getaddrinfo); c = conn(scheme, host, port, ip, timeout)
        try:
            c.request('GET', path, headers={'User-Agent': 'WaadSiteCheck/1.0', 'Accept': '*/*', 'Connection': 'close'})
            r = c.getresponse(); st, loc = r.status, r.getheader('Location')
            if hop == 0 and c.cert and c.cert.get('notAfter'): cert = datetime.datetime.fromtimestamp(ssl.cert_time_to_seconds(c.cert['notAfter']), datetime.timezone.utc).date().isoformat()
        except ssl.SSLCertVerificationError: raise Bad('cert')
        except (socket.timeout, TimeoutError): raise Bad('timeout')
        except Exception: raise Bad('conn')
        finally: c.close()
        if st in (301, 302, 303, 307, 308) and loc: url = urllib.parse.urljoin(url, loc); continue
        return st, cert
    raise Bad('redirect')

# a page, or a refusal that still shows a working server (sign-in needed, too many requests); 404 and 5xx are what a visitor meets as broken
def up(st): return 200 <= st < 400 or st in (401, 403, 405, 429)

def check(m, get=fetch, sleep=time.sleep):
    out = {'id': m['id'], 'url': m['url'], 'ok': False, 'ms': None, 'code': None, 'err': None, 'cert': None}
    for attempt in range(2):   # one lost answer is not an outage
        t = time.monotonic()
        try:
            st, cert = get(m['url']); out.update(ms=int((time.monotonic() - t) * 1000), code=st, cert=cert or out['cert'], ok=up(st), err=None if up(st) else 'http')
        except Bad as e: out.update(ok=False, code=None, err=str(e))
        except Exception: out.update(ok=False, code=None, err='conn')
        if out['ok'] or out['err'] == 'private': break
        if not attempt: sleep(4)
    return out

def sql(db, q, stdin=None):
    r = subprocess.run(['psql', '-X', '-q', '-At', '-v', 'ON_ERROR_STOP=1', '-d', db] + (['-f', '-'] if stdin is not None else ['-c', q]), input=stdin, capture_output=True, text=True, timeout=90)
    if r.returncode: raise RuntimeError('sql')
    return r.stdout.strip()

def quote(js):   # a dollar quote whose tag is not in the text
    tag = 'w'
    while '$' + tag + '$' in js: tag += 'w'
    return '$' + tag + '$' + js + '$' + tag + '$'

def main():
    db = re.sub(r'\s', '', os.environ.get('DB', ''))
    if not db.startswith(('postgres://', 'postgresql://')): return print('websites: no database')
    t0 = time.monotonic()
    try:
        due = json.loads(sql(db, "select coalesce(json_agg(d), '[]') from public.web_due(200) d")); done = []
        ex = concurrent.futures.ThreadPoolExecutor(16); fs = [ex.submit(check, m) for m in due]
        try:
            for f in concurrent.futures.as_completed(fs, timeout=max(1, TOTAL - (time.monotonic() - t0))): done.append(f.result())
        except concurrent.futures.TimeoutError: pass   # what was not reached is first next time
        ex.shutdown(wait=False, cancel_futures=True)
        if done: sql(db, None, 'select public.web_record(%s::jsonb);' % quote(json.dumps(done)))
        print('websites: %d checked, %d down' % (len(done), sum(not d['ok'] for d in done)))
    except Exception: print('::warning::website checks skipped')
    try:
        r = json.loads(sql(db, 'select public.sanction_jobs_run(40)')); print('screening: %d parties, %d failed' % (r['screened'], r['failed']))
    except Exception: print('::warning::screening skipped')
    sys.stdout.flush(); os._exit(0)   # a thread still waiting for a slow site does not hold the job

if __name__ == '__main__': main()
