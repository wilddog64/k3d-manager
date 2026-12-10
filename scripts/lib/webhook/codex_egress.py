"""Per-job CONNECT proxy for sandboxed Codex runs."""

import ipaddress
import select
import socket
import threading
import time

from webhook.log import get_logger

_LOG = get_logger("webhook.codex_egress")
_HEADER_MAX = 8192
_CONNECT_TIMEOUT = 15


def _safe_target(host, port):
    value = f"{host}:{port}"
    return "".join(ch for ch in value if ord(ch) >= 32 and ord(ch) != 127)[:255]


class Proxy:
    def __init__(self, listener, allow_hosts, header_timeout, idle_timeout, max_conns, connect):
        self._listener = listener
        self.port = listener.getsockname()[1]
        self._allow_hosts = {host.lower() for host in allow_hosts}
        self._header_timeout = header_timeout
        self._idle_timeout = idle_timeout
        self._max_conns = max_conns
        self._connect = connect
        self._lock = threading.Lock()
        self._stopped = False
        self._sockets = {listener}
        self._workers = 0
        self._thread = threading.Thread(target=self._accept, daemon=True)
        self._thread.start()

    @staticmethod
    def _connect_socket(addr, port, timeout=_CONNECT_TIMEOUT):
        family = socket.AF_INET6 if ":" in addr else socket.AF_INET
        sock = socket.socket(family, socket.SOCK_STREAM)
        sock.settimeout(timeout)
        sock.connect((addr, port))
        return sock

    def _register(self, sock):
        with self._lock:
            if self._stopped:
                return False
            self._sockets.add(sock)
            return True

    def _close(self, sock):
        with self._lock:
            self._sockets.discard(sock)
        try:
            sock.close()
        except OSError:
            pass

    def _accept(self):
        while True:
            try:
                client, _ = self._listener.accept()
            except OSError:
                return
            with self._lock:
                if self._stopped:
                    client.close()
                    return
                if self._workers >= self._max_conns:
                    over = True
                else:
                    over = False
                    self._workers += 1
                    self._sockets.add(client)
            if over:
                try:
                    client.settimeout(.5)
                    client.sendall(b"HTTP/1.1 503 Service Unavailable\r\n\r\n")
                except OSError:
                    pass
                client.close()
            else:
                threading.Thread(target=self._serve, args=(client,), daemon=True).start()

    def _refuse(self, client, code, host="", port=""):
        if host:
            _LOG.warning("DENY %s", _safe_target(host, port))
        _LOG.warning("REFUSE %d", code)
        try:
            client.sendall(f"HTTP/1.1 {code} Refused\r\nConnection: close\r\n\r\n".encode("ascii"))
        except OSError:
            pass

    def _header(self, client):
        deadline = time.monotonic() + self._header_timeout
        data = bytearray()
        while True:
            marker = data.find(b"\r\n\r\n")
            if marker >= 0:
                return bytes(data[:marker + 4]), bytes(data[marker + 4:])
            if len(data) >= _HEADER_MAX:
                self._refuse(client, 431)
                return None, b""
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                self._refuse(client, 408)
                return None, b""
            client.settimeout(remaining)
            try:
                chunk = client.recv(min(4096, _HEADER_MAX + 1 - len(data)))
            except socket.timeout:
                self._refuse(client, 408)
                return None, b""
            if not chunk:
                return None, b""
            data.extend(chunk)

    @staticmethod
    def _parse(header):
        line = header.split(b"\r\n", 1)[0]
        try:
            text = line.decode("ascii")
        except UnicodeDecodeError:
            return 400, "", ""
        if not line.endswith(b"\r") and b"\n" in line:
            return 400, "", ""
        if any(ord(ch) < 32 or ord(ch) == 127 for ch in text):
            return 400, "", ""
        parts = text.split(" ")
        if len(parts) != 3 or not all(parts):
            return 400, "", ""
        method, target, version = parts
        if method != "CONNECT":
            return 405, "", ""
        if version not in ("HTTP/1.0", "HTTP/1.1"):
            return 400, "", ""
        if not target.isascii() or any(ch.isspace() for ch in target) or any(ch in target for ch in "@/?#"):
            return 400, "", ""
        if target.startswith("["):
            close = target.find("]")
            if close < 0 or target[close + 1:close + 2] != ":":
                return 400, "", ""
            host, port = target[1:close], target[close + 2:]
            try:
                ipaddress.IPv6Address(host)
            except ValueError:
                return 400, "", ""
        else:
            if ":" not in target:
                return 400, "", ""
            host, port = target.rsplit(":", 1)
        if not host or not port or host.startswith(".") or host.endswith(".") or ".." in host:
            return 400, "", ""
        return 0, host.lower(), port

    def _upstream(self, host):
        deadline = time.monotonic() + _CONNECT_TIMEOUT
        try:
            results = socket.getaddrinfo(host, 443, type=socket.SOCK_STREAM)
        except OSError:
            return None
        seen = set()
        for family, socktype, proto, _, sockaddr in results:
            address = sockaddr[0]
            try:
                ip = ipaddress.ip_address(address.split("%", 1)[0])
            except ValueError:
                continue
            if isinstance(ip, ipaddress.IPv6Address) and ip.ipv4_mapped:
                ip = ip.ipv4_mapped
            if not ip.is_global or ip.is_multicast or ip.is_reserved or str(ip) in seen:
                continue
            seen.add(str(ip))
            if time.monotonic() >= deadline:
                break
            try:
                remaining = max(.001, deadline - time.monotonic())
                sock = (self._connect(str(ip), 443) if self._connect is not None
                        else self._connect_socket(str(ip), 443, remaining))
                sock.settimeout(self._idle_timeout)
                return sock
            except OSError:
                continue
        return None

    def _pipe(self, client, upstream, initial):
        if initial:
            upstream.sendall(initial)
        peers = [client, upstream]
        last = time.monotonic()
        while True:
            readable, _, _ = select.select(peers, [], [], min(1, self._idle_timeout))
            if not readable:
                if time.monotonic() - last >= self._idle_timeout:
                    return
                continue
            for source in readable:
                data = source.recv(65536)
                if not data:
                    return
                (upstream if source is client else client).sendall(data)
                last = time.monotonic()

    def _serve(self, client):
        upstream = None
        try:
            header, initial = self._header(client)
            if header is None:
                return
            code, host, port = self._parse(header)
            if code:
                self._refuse(client, code)
                return
            if host not in self._allow_hosts or port != "443":
                self._refuse(client, 403, host, port)
                return
            upstream = self._upstream(host)
            if upstream is None:
                self._refuse(client, 502)
                return
            _LOG.info("ALLOW %s", _safe_target(host, port))
            client.sendall(b"HTTP/1.1 200 Connection established\r\n\r\n")
            if not self._register(upstream):
                return
            self._pipe(client, upstream, initial)
        except (OSError, ValueError):
            pass
        finally:
            if upstream is not None:
                self._close(upstream)
            self._close(client)
            with self._lock:
                self._workers -= 1

    def stop(self):
        with self._lock:
            if self._stopped:
                return
            self._stopped = True
            sockets = list(self._sockets)
            self._sockets.clear()
        for sock in sockets:
            try:
                sock.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            try:
                sock.close()
            except OSError:
                pass
        self._thread.join(timeout=1)

    def __enter__(self):
        return self

    def __exit__(self, *_exc):
        self.stop()


def start(allow_hosts=("chatgpt.com",), header_timeout=10, idle_timeout=120, max_conns=32, connect=None):
    listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try:
        listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        listener.bind(("127.0.0.1", 0))
        listener.listen()
        return Proxy(listener, allow_hosts, header_timeout, idle_timeout, max_conns, connect)
    except Exception:
        listener.close()
        raise
