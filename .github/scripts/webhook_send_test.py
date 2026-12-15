"""Tests for webhook_send.py without a network (a fake resolver and a fake connection).
Run: python3 .github/scripts/webhook_send_test.py   (must end with "0 failed")"""
import os, socket, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import webhook_send as W

passed = failed = 0
def ok(c, name):
    global passed, failed
    passed += bool(c); failed += not c; print(('PASS ' if c else 'FAIL ') + name)

def resolver(*addrs):
    def g(host, port, type=0):
        if not addrs: raise socket.gaierror('no such name')
        return [(socket.AF_INET6 if ':' in a else socket.AF_INET, socket.SOCK_STREAM, 6, '', (a, port)) for a in addrs]
    return g

sent = []
class FakeConn:
    status = 200
    def __init__(self, host, port, ip, timeout): self.args = (host, port, ip)
    def request(self, m, path, body=None, headers=None): sent.append((self.args, m, path, body))
    def getresponse(self):
        s = FakeConn.status
        class R: status = s
        return R()
    def close(self): pass

for a in ['127.0.0.1', '10.1.2.3', '172.16.0.1', '192.168.1.1', '169.254.169.254', '100.64.0.1', '0.0.0.0', '224.0.0.1', '240.0.0.1',
          '::1', 'fe80::1', 'fc00::1', 'ff02::1', '::ffff:127.0.0.1', '::ffff:169.254.169.254', '::', '198.18.0.1', 'not-an-ip']:
    ok(not W.addr_ok(a), 'address refused: ' + a)
for a in ['8.8.8.8', '1.1.1.1', '2606:4700:4700::1111']:
    ok(W.addr_ok(a), 'public address allowed: ' + a)

for u in ['http://example.com/hook', 'ftp://example.com', 'https://user:pw@example.com/', 'https:///x', 'https://example.com:99999/', '']:
    try:
        W.parse(u); ok(False, 'parse refuses ' + u)
    except W.Refused:
        ok(True, 'parse refuses ' + repr(u))
ok(W.parse('https://Example.com:8443/a/b?x=1') == ('example.com', 8443, '/a/b?x=1'), 'parse keeps host, port, path and query')

# a name with one private address among public ones is refused (every address is checked)
st = W.post('https://hook.example.com/x', b'{}', {}, getaddrinfo=resolver('93.184.216.34', '10.0.0.5'), conn_cls=FakeConn)
ok(st == 0 and not sent, 'a name resolving to a private address is never contacted')
st = W.post('https://localhost/x', b'{}', {}, getaddrinfo=resolver('127.0.0.1'), conn_cls=FakeConn)
ok(st == 0 and not sent, 'localhost is never contacted')
st = W.post('https://[::1]/x', b'{}', {}, getaddrinfo=resolver('::1'), conn_cls=FakeConn)
ok(st == 0 and not sent, 'an IPv6 loopback literal is never contacted')
st = W.post('https://nx.example/x', b'{}', {}, getaddrinfo=resolver(), conn_cls=FakeConn)
ok(st == 0 and not sent, 'a name that does not resolve fails without a request')
st = W.post('http://hook.example.com/x', b'{}', {}, getaddrinfo=resolver('93.184.216.34'), conn_cls=FakeConn)
ok(st == 0 and not sent, 'plain http is refused')

st = W.post('https://hook.example.com/in?k=1', b'{"a":1}', {'X': '1'}, getaddrinfo=resolver('93.184.216.34'), conn_cls=FakeConn)
ok(st == 200 and sent and sent[-1][0] == ('hook.example.com', 443, '93.184.216.34') and sent[-1][2] == '/in?k=1',
   'a public host is posted to the vetted address, the name kept for TLS')
FakeConn.status = 302
st = W.post('https://hook.example.com/in', b'{}', {}, getaddrinfo=resolver('93.184.216.34'), conn_cls=FakeConn)
ok(st == 302 and not (200 <= st < 300), 'a redirect is returned as its code (a failed delivery), never followed')

print('%d passed, %d failed' % (passed, failed))
sys.exit(1 if failed else 0)
