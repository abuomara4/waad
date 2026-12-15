"""Deliver one company webhook safely (security review WAD-08: server-side request forgery).
A company chooses the address, so before anything is sent:
  - only https, no user:password in the address;
  - the host is resolved once and EVERY address it resolves to must be a public one (no loopback, private, link-local,
    carrier-grade NAT, unique-local, multicast, reserved or unspecified address);
  - the connection goes to the vetted address itself (the name is used only for TLS: SNI + certificate check), so a second
    DNS answer cannot point the request somewhere else (DNS rebinding);
  - redirects are never followed: a 3xx answer is a failed delivery.
Used by notify_new_companies.py webhooks(); tests: webhook_send_test.py (no network)."""
import http.client, ipaddress, socket, ssl, urllib.parse

class Refused(Exception):
    pass

def addr_ok(a):
    """True only for a public (globally routable, unicast) address."""
    try:
        ip = ipaddress.ip_address(a.split('%')[0])
    except ValueError:
        return False
    if isinstance(ip, ipaddress.IPv6Address) and ip.ipv4_mapped:
        ip = ip.ipv4_mapped
    return ip.is_global and not (ip.is_multicast or ip.is_reserved or ip.is_loopback or ip.is_link_local or ip.is_private or ip.is_unspecified)

def parse(url):
    """(host, port, path) of an https address, or Refused."""
    u = urllib.parse.urlsplit((url or '').strip())
    if u.scheme != 'https':
        raise Refused('scheme')
    if u.username is not None or u.password is not None or not u.hostname:
        raise Refused('host')
    try:
        port = u.port or 443
    except ValueError:
        raise Refused('port')
    path = (u.path or '/') + ('?' + u.query if u.query else '')
    return u.hostname, port, path

def resolve(host, port, getaddrinfo=socket.getaddrinfo):
    """The one address to connect to; Refused when the name does not resolve or ANY of its addresses is not public."""
    try:
        infos = getaddrinfo(host, port, type=socket.SOCK_STREAM)
    except (socket.gaierror, UnicodeError, OSError):
        raise Refused('dns')
    addrs = [i[4][0] for i in infos]
    if not addrs:
        raise Refused('dns')
    if not all(addr_ok(a) for a in addrs):
        raise Refused('private')
    return addrs[0]

class _PinnedHTTPS(http.client.HTTPSConnection):
    """HTTPS to a fixed IP while checking the certificate against the original host name."""
    def __init__(self, host, port, ip, timeout):
        super().__init__(host, port, timeout=timeout, context=ssl.create_default_context())
        self._ip = ip
    def connect(self):
        sock = socket.create_connection((self._ip, self.port), self.timeout)
        self.sock = self._context.wrap_socket(sock, server_hostname=self.host)

def post(url, body, headers, timeout=10, getaddrinfo=socket.getaddrinfo, conn_cls=_PinnedHTTPS):
    """POST and return the HTTP status (redirects are not followed: the 3xx code itself is returned).
    Returns 0 when the address is refused or the connection fails, as before."""
    try:
        host, port, path = parse(url)
        ip = resolve(host, port, getaddrinfo)
    except Refused:
        return 0
    c = conn_cls(host, port, ip, timeout)
    try:
        c.request('POST', path, body=body, headers=headers)
        return c.getresponse().status
    except Exception:
        return 0
    finally:
        c.close()
