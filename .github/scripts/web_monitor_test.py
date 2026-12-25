"""Tests for web_monitor.py without a network (a fake resolver and a fake connection).
Run: python3 .github/scripts/web_monitor_test.py   (must end with "0 failed")"""
import os, socket, ssl, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import web_monitor as M
passed = failed = 0
def ok(c, name):
    global passed, failed
    passed += bool(c); failed += not c; print(('PASS ' if c else 'FAIL ') + name)
def bad(f, *a, **k):
    try: f(*a, **k)
    except M.Bad as e: return str(e)
def res(table):
    def g(host, port, type=0):
        if host not in table: raise socket.gaierror('x')
        return [(socket.AF_INET, socket.SOCK_STREAM, 6, '', (a, port)) for a in table[host]]
    return g
seen = []
class Fake:
    pages = {}
    def __init__(self, scheme, host, port, ip, timeout): self.k = scheme + '://' + host; self.ip = ip; self.cert = {'notAfter': 'Jan  5 09:00:00 2027 GMT'} if scheme == 'https' else None
    def request(self, m, path, headers=None): seen.append((self.k, self.ip, path))
    def getresponse(self):
        p = Fake.pages[self.k]
        if isinstance(p, Exception): raise p
        class R: status = p[0]; getheader = staticmethod(lambda n: p[1] if len(p) > 1 else None)
        return R()
    def close(self): pass
G = res({'ok.com': ['93.184.216.34'], 'in.com': ['10.0.0.5'], 'mix.com': ['93.184.216.34', '127.0.0.1'], 'meta.com': ['169.254.169.254'], 'six.com': ['64:ff9b::a9fe:a9fe'], 'six4.com': ['2002:7f00:1::'], 'map.com': ['::ffff:10.0.0.1'], 'cgn.com': ['100.64.1.1']})
for h, w in [('in.com', 'private'), ('mix.com', 'private'), ('meta.com', 'private'), ('six.com', 'private'), ('six4.com', 'private'), ('map.com', 'private'), ('cgn.com', 'private'), ('none.com', 'dns')]:
    ok(bad(M.resolve, h, 443, G) == w, 'resolve: %s is %s' % (h, w))
ok(M.resolve('ok.com', 443, G) == '93.184.216.34', 'resolve: a public name')
for u, w in [('http://127.0.0.1/', 'private'), ('http://2130706433/', 'private'), ('http://0x7f.0.0.1/', 'private'), ('http://localhost/', 'private'), ('http://[::1]/', 'private'), ('https://a:b@ok.com/', 'redirect'), ('ftp://ok.com/', 'redirect'), ('https://ok.com:8443/', 'redirect'), ('https://ok.com:x/', 'redirect'), ('file:///etc/passwd', 'redirect')]:
    ok(bad(M.parse, u) == w, 'address refused: ' + u)
Fake.pages = {'https://ok.com': (200,)}
ok(M.fetch('https://ok.com/a', G, Fake) == (200, '2027-01-05') and seen[-1] == ('https://ok.com', '93.184.216.34', '/a'), 'a page: its status, its certificate, the vetted address')
for loc, w in [('http://in.com/', 'private'), ('http://169.254.169.254/latest', 'private'), ('https://ok.com:22/', 'redirect'), ('gopher://ok.com/', 'redirect'), ('/again', 'redirect')]:
    Fake.pages = {'https://ok.com': (302, loc)}; n = len(seen)
    ok(bad(M.fetch, 'https://ok.com/', G, Fake) == w and all(s[1] == '93.184.216.34' for s in seen[n:]), 'redirect to %s: refused, never reached' % loc)
Fake.pages = {'http://ok.com': (301, 'https://ok.com/'), 'https://ok.com': (200,)}
ok(M.fetch('http://ok.com/', G, Fake)[0] == 200, 'an ordinary redirect to https is followed')
for e, w in [(ssl.SSLCertVerificationError('x'), 'cert'), (socket.timeout(), 'timeout'), (ConnectionResetError(), 'conn')]:
    Fake.pages = {'https://ok.com': e}; ok(bad(M.fetch, 'https://ok.com/', G, Fake) == w, 'failure: ' + w)
m = {'id': '1', 'url': 'https://ok.com/'}; calls = []
def seq(*a):
    it = iter(a)
    def f(u):
        x = next(it); calls.append(1)
        if isinstance(x, Exception): raise x
        return x
    return f
ok(M.check(m, seq(M.Bad('timeout'), (200, None)), lambda s: 0)['ok'], 'one lost answer, then a page: up')
r = M.check(m, seq((503, None), (503, None)), lambda s: 0); ok(not r['ok'] and r['err'] == 'http' and r['code'] == 503, 'two errors: down')
calls.clear(); r = M.check(m, seq(M.Bad('private')), lambda s: 0); ok(not r['ok'] and r['err'] == 'private' and len(calls) == 1, 'an internal address is not tried again')
ok(M.up(401) and M.up(403) and not M.up(404) and not M.up(500), 'what counts as working')
ok(set(r) == {'id', 'url', 'ok', 'ms', 'code', 'err', 'cert'}, 'nothing of the page is kept')
ok(M.quote('a$w$b').startswith('$ww$'), 'the json cannot leave its quote')
print('%d passed, %d failed' % (passed, failed)); sys.exit(1 if failed else 0)
