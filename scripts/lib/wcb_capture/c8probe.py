"""No-login HTTPS/WebSocket probe for the C8 capture."""
import base64
import http.client
import ipaddress
import os
import socket
import ssl
from urllib.parse import urlsplit


def _context():
    return ssl.create_default_context()


class _PinnedHTTPSConnection(http.client.HTTPSConnection):
    """HTTPS to a given address, with the hostname as SNI and for certificate checks."""

    def __init__(self, host, address, port=443, *, timeout, context):
        super().__init__(host, port, timeout=timeout, context=context)
        self._pinned_address = str(ipaddress.ip_address(address))
        self._pinned_context = context

    def connect(self):
        sock = socket.create_connection((self._pinned_address, self.port), self.timeout)
        self.sock = self._pinned_context.wrap_socket(sock, server_hostname=self.host)


def probe(hostname, jwt=None, connect=None, timeout=15, address=None):
    conn = None
    if connect is None and address is not None:
        connect = lambda host, port, **kw: _PinnedHTTPSConnection(host, address, port, **kw)
    result = {'status': None, 'access_login_redirect': False, 'cf_ray_present': False}
    try:
        conn = (connect or http.client.HTTPSConnection)(hostname, 443, timeout=timeout,
                                                        context=_context())
        conn.putrequest('GET', '/', skip_accept_encoding=True)
        headers = [('Host', hostname), ('Upgrade', 'websocket'), ('Connection', 'Upgrade'),
                   ('Sec-WebSocket-Version', '13'),
                   ('Sec-WebSocket-Key', base64.b64encode(os.urandom(16)).decode('ascii')),
                   ('User-Agent', 'k3dm-wcb-capture-c8')]
        if jwt is not None:
            headers.append(('Cf-Access-Jwt-Assertion', jwt))
        for name, value in headers:
            conn.putheader(name, value)
        conn.endheaders()
        response = conn.getresponse()
        result['status'] = response.status
        result['cf_ray_present'] = response.getheader('cf-ray') is not None
        location = response.getheader('Location')
        target = urlsplit(location).hostname if location else None
        result['access_login_redirect'] = bool(response.status in range(300, 400) and target and
                                                target.lower().endswith('.cloudflareaccess.com'))
    except Exception as exc:
        result['error'] = type(exc).__name__
    finally:
        if conn is not None:
            conn.close()
    return result
