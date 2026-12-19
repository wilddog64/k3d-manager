"""Behavioural tests for the per-job Codex egress boundary."""

import errno
import fcntl
import hashlib
import json
import os
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
from webhook import agent, codex_egress


def _echo_factory(peers):
    def connect(_address, _port):
        upstream, peer = socket.socketpair()
        peers.append(peer)

        def echo():
            try:
                while True:
                    data = peer.recv(65536)
                    if not data:
                        return
                    peer.sendall(data)
            except OSError:
                return

        threading.Thread(target=echo, daemon=True).start()
        return upstream
    return connect


def _resolver(monkeypatch, mapping):
    real_getaddrinfo = socket.getaddrinfo

    def resolve(host, *args, **kwargs):
        if host in mapping:
            return [
                (socket.AF_INET6 if ":" in address else socket.AF_INET,
                 socket.SOCK_STREAM, socket.IPPROTO_TCP, "", (address, port))
                for address, port in mapping[host]
            ]
        return real_getaddrinfo(host, *args, **kwargs)

    monkeypatch.setattr(socket, "getaddrinfo", resolve)


def _read_headers(sock, timeout=3):
    sock.settimeout(timeout)
    data = bytearray()
    while b"\r\n\r\n" not in data:
        chunk = sock.recv(4096)
        if not chunk:
            break
        data.extend(chunk)
    marker = data.find(b"\r\n\r\n")
    if marker < 0:
        return bytes(data), b""
    return bytes(data[:marker + 4]), bytes(data[marker + 4:])


def _wire(proxy, payload, timeout=3):
    client = socket.create_connection(("127.0.0.1", proxy.port), timeout=timeout)
    client.sendall(payload)
    headers, initial = _read_headers(client, timeout)
    return client, headers, initial


def _status(proxy, request_line, headers=b"Host: chatgpt.com\r\n", body=b""):
    client, response, _ = _wire(proxy, request_line + b"\r\n" + headers + b"\r\n" + body)
    client.close()
    return response


def _profile_env(tmp_path, monkeypatch, kube_text="server: https://127.0.0.1:53245\n"):
    home = tmp_path / "home"
    home.mkdir()
    codex_home = home / ".codex"
    codex_home.mkdir()
    repo = tmp_path / "repo"
    repo.mkdir()
    root = tmp_path / "codex-root"
    (root / "tmp").mkdir(parents=True)
    kube = tmp_path / "ask-kubeconfig"
    kube.write_text(kube_text)
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setenv("CODEX_HOME", str(codex_home))
    monkeypatch.setattr(agent, "REPO_ROOT", str(repo))
    assert home.is_dir() and repo.is_dir() and root.is_dir() and kube.is_file()
    profile = agent._codex_sandbox_profile(root, kube, 18181)
    assert profile
    return home, codex_home, repo, root, kube, profile


def _sandbox(profile, code, *args, timeout=15):
    return subprocess.run(
        ["/usr/bin/sandbox-exec", "-p", profile, sys.executable, "-c", code, *map(str, args)],
        capture_output=True, text=True, timeout=timeout,
    )


def _listener():
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    sock.bind(("127.0.0.1", 0))
    sock.listen(8)
    sock.settimeout(3)
    return sock


def _ask_run(monkeypatch, tmp_path, name, *, sandbox=True, spawn=None, proxy_factory=None,
             profile="(version 1)(allow default)", finish=None):
    home = tmp_path / f"home-{name}"
    home.mkdir()
    source = home / ".codex"
    source.mkdir()
    assert source.parent == home and home.parent == tmp_path
    (source / "auth.json").write_text('{"access_token":"fixture"}')
    (source / "config.toml").write_text("model = 'fixture'\n")
    kube = tmp_path / f"kube-{name}"
    kube.write_text("server: https://127.0.0.1:53245\n")
    jobs = tmp_path / f"jobs-{name}"
    jobs.mkdir()
    (jobs / name).mkdir()
    repo = tmp_path / f"repo-{name}"
    repo.mkdir()
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setenv("CODEX_HOME", str(source))
    monkeypatch.setenv("K3DM_ASK_KUBECONFIG", str(kube))
    monkeypatch.setattr(agent, "REPO_ROOT", str(repo))
    monkeypatch.setattr(agent, "JOB_DIR", jobs)
    monkeypatch.setattr(agent, "_notify_job", finish or (lambda *_args: None))
    monkeypatch.setattr(agent, "_spawn_capture_text", lambda *_args, **_kwargs: (1, "", False))
    monkeypatch.setattr(agent, "_ensure_ask_kubeconfig", lambda: str(kube))
    monkeypatch.setattr(agent, "_ask_os_sandbox_enabled", lambda: sandbox)
    real_access = agent.os.access
    monkeypatch.setattr(agent.os, "access", lambda path, mode, *a, **k:
                        True if str(path) == "/usr/bin/sandbox-exec" else real_access(path, mode, *a, **k))
    monkeypatch.setattr(agent, "_codex_sandbox_profile", lambda *_args: profile)
    if proxy_factory is not None:
        monkeypatch.setattr(agent.codex_egress, "start", proxy_factory)
    captured = []
    if spawn is None:
        spawn = lambda *_args, **_kwargs: ("ANSWER:\nok", False)

    def capture(cmd, *args, **kwargs):
        captured.append((cmd, kwargs))
        return spawn(cmd, *args, **kwargs)

    monkeypatch.setattr(agent, "_posix_spawn_capture", capture)
    agent._run_cluster_ask(name, "codex", "how many pods are running?", "", role="operator")
    return captured, jobs / name / "output", home, repo


class _FakeProxy:
    port = 45678

    def stop(self):
        pass


def _fake_proxy(*_args, **_kwargs):
    return _FakeProxy()


def test_codex_job_proxy_allows_chatgpt_and_auth_only(monkeypatch, tmp_path):
    seen = []
    real_start = codex_egress.start
    def start(*_args, **kwargs):
        seen.append(kwargs["allow_hosts"])
        return _FakeProxy()
    _ask_run(monkeypatch, tmp_path, "hosts", proxy_factory=start)
    assert seen == [("chatgpt.com", "auth.openai.com")]
    assert all(host in seen[0] for host in ("chatgpt.com", "auth.openai.com"))
    assert all(host not in seen[0] for host in ("openai.com", "api.openai.com", "xauth.openai.com",
                                                "sub.auth.openai.com", "auth.openai.com.evil.test"))
    peers = []
    _resolver(monkeypatch, {host: [("8.8.8.8", 443)] for host in seen[0]})
    proxy = real_start(allow_hosts=seen[0], connect=_echo_factory(peers))
    try:
        for host in seen[0]:
            assert _status(proxy, f"CONNECT {host}:443 HTTP/1.1".encode()).startswith(b"HTTP/1.1 200")
        for target in ("openai.com:443", "api.openai.com:443", "xauth.openai.com:443",
                       "sub.auth.openai.com:443", "auth.openai.com.evil.test:443", "auth.openai.com:80"):
            assert _status(proxy, f"CONNECT {target} HTTP/1.1".encode()).startswith(b"HTTP/1.1 403")
    finally:
        proxy.stop()
        for peer in peers:
            peer.close()


def test_refreshed_login_is_written_back(monkeypatch, tmp_path):
    data = b'{"access_token":"refreshed"}'
    def spawn(_cmd, *_args, **kwargs):
        Path(kwargs["env"]["CODEX_HOME"], "auth.json").write_bytes(data)
        return "ANSWER:\nok", False
    _, _, home, _ = _ask_run(monkeypatch, tmp_path, "refresh", spawn=spawn, proxy_factory=_fake_proxy)
    path = home / ".codex/auth.json"
    assert path.read_bytes() == data and path.is_file() and not path.is_symlink()
    assert path.stat().st_mode & 0o777 == 0o600


@pytest.mark.parametrize("failure", ["timeout", "exception"])
def test_written_back_on_failure_too(monkeypatch, tmp_path, failure):
    data = b'{"refresh_token":"renewed"}'
    def spawn(_cmd, *_args, **kwargs):
        Path(kwargs["env"]["CODEX_HOME"], "auth.json").write_bytes(data)
        if failure == "exception":
            raise RuntimeError("fixture")
        return "", True
    _, _, home, _ = _ask_run(monkeypatch, tmp_path, failure, spawn=spawn, proxy_factory=_fake_proxy)
    assert (home / ".codex/auth.json").read_bytes() == data


def test_newer_host_login_is_kept(monkeypatch, tmp_path):
    newer = b'{"access_token":"newer"}'
    def spawn(_cmd, *_args, **kwargs):
        Path(kwargs["env"]["CODEX_HOME"], "auth.json").write_bytes(b'{"access_token":"job"}')
        Path(os.environ["CODEX_HOME"], "auth.json").write_bytes(newer)
        return "ANSWER:\nok", False
    _, _, home, _ = _ask_run(monkeypatch, tmp_path, "newer", spawn=spawn, proxy_factory=_fake_proxy)
    assert (home / ".codex/auth.json").read_bytes() == newer


def test_unchanged_login_is_not_rewritten(monkeypatch, tmp_path):
    before = []
    def spawn(_cmd, *_args, **_kwargs):
        path = Path(os.environ["CODEX_HOME"], "auth.json")
        before.append((path.read_bytes(), path.stat().st_mtime_ns, path.stat().st_ino))
        return "ANSWER:\nok", False
    _, _, home, _ = _ask_run(monkeypatch, tmp_path, "unchanged", spawn=spawn, proxy_factory=_fake_proxy)
    path = home / ".codex/auth.json"
    assert (path.read_bytes(), path.stat().st_mtime_ns, path.stat().st_ino) == before[0]


@pytest.mark.parametrize("kind,reason", [("symlink", "symlink"), ("fifo", "not-regular"),
    ("large", "too-large"), ("invalid", "invalid-json"), ("null", "invalid-json"),
    ("array", "invalid-json"), ("empty", "invalid-json"), ("nan", "invalid-json"),
    ("deleted", "host-missing")])
def test_write_back_refuses_unsafe_or_empty_copies(monkeypatch, tmp_path, caplog, kind, reason):
    logger = agent._LOG
    logger.addHandler(caplog.handler)
    caplog.set_level("INFO", logger=logger.name)
    def spawn(_cmd, *_args, **kwargs):
        path = Path(kwargs["env"]["CODEX_HOME"], "auth.json")
        if kind in ("symlink", "fifo"):
            path.unlink()
            if kind == "symlink":
                path.symlink_to(Path(os.environ["CODEX_HOME"], "auth.json"))
            else:
                os.mkfifo(path)
        else:
            path.write_bytes({"large": b'x' * 65537, "invalid": b'!', "null": b'null',
                              "array": b'[]', "empty": b'{}', "nan": b'{"bad":NaN}',
                              "deleted": b'{"ok":1}'}[kind])
        if kind == "deleted":
            Path(os.environ["CODEX_HOME"], "auth.json").unlink()
        return "ANSWER:\nok", False
    try:
        _, _, home, _ = _ask_run(monkeypatch, tmp_path, kind, spawn=spawn, proxy_factory=_fake_proxy)
        source = home / ".codex"
        assert source.is_dir()
        assert not list(source.glob(".auth-*"))
        if kind == "deleted":
            assert not (source / "auth.json").exists()
        else:
            assert (source / "auth.json").read_bytes() == b'{"access_token":"fixture"}'
        assert f"codex login write-back skipped: {reason}" in caplog.text
    finally:
        logger.removeHandler(caplog.handler)


@pytest.mark.parametrize("release", [True, False])
def test_write_back_waits_for_auth_lock(monkeypatch, tmp_path, caplog, release):
    monkeypatch.setattr(agent, "_CODEX_AUTH_LOCK_TIMEOUT", .3)
    logger = agent._LOG
    logger.addHandler(caplog.handler)
    caplog.set_level("INFO", logger=logger.name)
    held = []
    releasers = []
    data = b'{"access_token":"renewed"}'
    def spawn(_cmd, *_args, **kwargs):
        source = Path(os.environ["CODEX_HOME"])
        assert source.is_dir()
        fd = os.open(source / "auth.lock", os.O_RDWR)
        fcntl.flock(fd, fcntl.LOCK_EX)
        held.append(fd)
        Path(kwargs["env"]["CODEX_HOME"], "auth.json").write_bytes(data)
        if release:
            timer = threading.Timer(.1, lambda: fcntl.flock(fd, fcntl.LOCK_UN))
            timer.start()
            releasers.append(timer)
        return "ANSWER:\nok", False
    try:
        _, _, home, _ = _ask_run(monkeypatch, tmp_path, "lock", spawn=spawn, proxy_factory=_fake_proxy)
        path = home / ".codex/auth.json"
        assert path.read_bytes() == (data if release else b'{"access_token":"fixture"}')
        assert ("codex login written back" if release else "codex login write-back skipped: lock-timeout") in caplog.text
        for timer in releasers:
            timer.join()
        for fd in held:
            os.close(fd)
        held.clear()
        original = agent._prepare_codex_home
        def blocked(job_id, copied):
            source = Path(os.environ["CODEX_HOME"])
            fd = os.open(source / "auth.lock", os.O_RDWR | os.O_CREAT, 0o600)
            fcntl.flock(fd, fcntl.LOCK_EX)
            try:
                return original(job_id, copied)
            finally:
                os.close(fd)
        monkeypatch.setattr(agent, "_prepare_codex_home", blocked)
        captured, output, _, _ = _ask_run(monkeypatch, tmp_path, "copy-lock", proxy_factory=_fake_proxy)
        assert not captured and "could not sandbox" in output.read_text()
        assert agent._codex_job_lock.acquire(blocking=False)
        agent._codex_job_lock.release()
        assert agent._ask_semaphore.acquire(blocking=False)
        assert agent._ask_semaphore.acquire(blocking=False)
        agent._ask_semaphore.release()
        agent._ask_semaphore.release()
        assert "codex login copy lock-timeout" in caplog.text
    finally:
        for fd in held:
            os.close(fd)
        logger.removeHandler(caplog.handler)


def test_codex_jobs_run_one_at_a_time(monkeypatch, tmp_path):
    second = []
    observations = []
    started = threading.Event()
    data = b'{"access_token":"first"}'
    def spawn(_cmd, *_args, **kwargs):
        path = Path(kwargs["env"]["CODEX_HOME"], "auth.json")
        if path.parent.parent.name == "first":
            Path(agent.JOB_DIR, "second").mkdir()
            def run_second():
                started.set()
                agent._run_cluster_ask("second", "codex", "how many pods?", "", role="operator")
            thread = threading.Thread(target=run_second)
            second.append(thread)
            thread.start()
            assert started.wait(2)
            time.sleep(.1)
            assert not observations
            path.write_bytes(data)
        else:
            observations.append((path.read_bytes(), (path.parent.parent.parent / "first").exists()))
        return "ANSWER:\nok", False
    _ask_run(monkeypatch, tmp_path, "first", spawn=spawn, proxy_factory=_fake_proxy)
    assert second
    second[0].join(5)
    assert not second[0].is_alive()
    assert observations == [(data, False)]


def test_write_back_logs_no_login_content(monkeypatch, tmp_path, caplog):
    data = b'{"access_token":"unique-access-canary","refresh_token":"unique-refresh-canary"}'
    logger = agent._LOG
    logger.addHandler(caplog.handler)
    caplog.set_level("INFO", logger=logger.name)
    def spawn(_cmd, *_args, **kwargs):
        Path(kwargs["env"]["CODEX_HOME"], "auth.json").write_bytes(data)
        return "ANSWER:\nok", False
    try:
        captured, output, _, _ = _ask_run(monkeypatch, tmp_path, "secrets", spawn=spawn, proxy_factory=_fake_proxy)
        assert "codex login written back" in caplog.text
        combined = caplog.text + output.read_text() + repr(captured)
        for secret in (data.decode(), "unique-access-canary", "unique-refresh-canary", hashlib.sha256(data).hexdigest(),
                       hashlib.sha256(b'{"access_token":"fixture"}').hexdigest()):
            assert secret not in combined
    finally:
        logger.removeHandler(caplog.handler)


@pytest.mark.external
def test_proxy_allows_only_chatgpt_443(monkeypatch):
    peers = []
    _resolver(monkeypatch, {"chatgpt.com": [("8.8.8.8", 443)]})
    proxy = codex_egress.start(connect=_echo_factory(peers), header_timeout=1, idle_timeout=2)
    try:
        for target in (
            b"example.com:443", b"chatgpt.com:80", b"chatgpt.com:+443", b"chatgpt.com:0443",
            b"1.2.3.4:443", b"[::1]:443", b"2130706433:443", b"0x7f000001:443",
            b"ab.chatgpt.com:443", b"xchatgpt.com:443",
        ):
            assert _status(proxy, b"CONNECT " + target + b" HTTP/1.1").startswith(b"HTTP/1.1 403"), target
        for line in (
            b"CONNECT chatgpt.com HTTP/1.1", b"CONNECT user@chatgpt.com:443 HTTP/1.1",
            b"CONNECT chatgpt.com:443/x HTTP/1.1", b"CONNECT ch\xe4tgpt.com:443 HTTP/1.1",
            b"CONNECT ..chatgpt.com:443 HTTP/1.1", b"CONNECT chatgpt.com.:443 HTTP/1.1",
            b"CONNECT chatgpt.com:443 HTTP/2.0", b"CONNECT chatgpt.com:443 HTTP/1.1\n",
        ):
            assert _status(proxy, line).startswith(b"HTTP/1.1 400"), line
        assert _status(proxy, b"GET chatgpt.com:443 HTTP/1.1").startswith(b"HTTP/1.1 405")
        assert _status(proxy, b"CONNECT CHATGPT.COM:443 HTTP/1.1").startswith(b"HTTP/1.1 200")

        payload = b"round-trip-control"
        client, response, already_read = _wire(
            proxy, b"CONNECT chatgpt.com:443 HTTP/1.1\r\nHost: chatgpt.com\r\n\r\n" + payload)
        assert response.startswith(b"HTTP/1.1 200")
        echoed = bytearray(already_read)
        while len(echoed) < len(payload):
            echoed.extend(client.recv(len(payload) - len(echoed)))
        assert bytes(echoed) == payload
        client.close()
    finally:
        proxy.stop()
        for peer in peers:
            peer.close()


@pytest.mark.external
def test_proxy_header_limits(monkeypatch):
    peers = []
    _resolver(monkeypatch, {"chatgpt.com": [("8.8.8.8", 443)]})
    proxy = codex_egress.start(connect=_echo_factory(peers), header_timeout=.5, idle_timeout=2)
    try:
        assert _status(proxy, b"CONNECT " + b"a" * 9000 + b" HTTP/1.1").startswith(b"HTTP/1.1 431")

        stalled = socket.create_connection(("127.0.0.1", proxy.port), timeout=2)
        stalled.sendall(b"CONNECT chatgpt.com:443 HTTP/1.1\r\nHost:")
        assert _read_headers(stalled)[0].startswith(b"HTTP/1.1 408")
        stalled.close()

        trickle = socket.create_connection(("127.0.0.1", proxy.port), timeout=2)
        trickle.settimeout(2)
        trickle.sendall(b"CONNECT chatgpt.com:443 HTTP/1.1\r\n")
        response = bytearray()
        deadline = time.monotonic() + 1.5
        while time.monotonic() < deadline and b"\r\n\r\n" not in response:
            try:
                trickle.sendall(b"X")
            except OSError:
                break
            time.sleep(.1)
            try:
                data = trickle.recv(1024)
                if data:
                    response.extend(data)
            except socket.timeout:
                pass
        if b"\r\n\r\n" not in response:
            response.extend(_read_headers(trickle)[0])
        assert response.startswith(b"HTTP/1.1 408")
        trickle.close()

        header = b"CONNECT chatgpt.com:443 HTTP/1.1\r\nX-Pad: "
        header += b"p" * (7680 - len(header) - 4) + b"\r\n\r\n"
        assert len(header) == 7680
        payload = b"z" * 2048
        client, response, extra = _wire(proxy, header + payload)
        assert response.startswith(b"HTTP/1.1 200")
        echoed = bytearray(extra)
        while len(echoed) < len(payload):
            echoed.extend(client.recv(len(payload) - len(echoed)))
        assert bytes(echoed) == payload
        client.close()

        almost_max = b"CONNECT chatgpt.com:443 HTTP/1.1\r\nX: "
        almost_max += b"a" * (8188 - len(almost_max) - 4) + b"\r\n\r\n"
        assert len(almost_max) == 8188
        assert _status(proxy, almost_max[:-4], b"", b"").startswith(b"HTTP/1.1 200")
    finally:
        proxy.stop()
        for peer in peers:
            peer.close()


@pytest.mark.external
def test_proxy_connection_cap(monkeypatch):
    peers = []
    _resolver(monkeypatch, {"chatgpt.com": [("8.8.8.8", 443)]})
    proxy = codex_egress.start(connect=_echo_factory(peers), header_timeout=2, idle_timeout=2, max_conns=2)
    clients = []
    try:
        for _ in range(2):
            sock = socket.create_connection(("127.0.0.1", proxy.port), timeout=2)
            sock.sendall(b"CONNECT chatgpt.com:443 HTTP/1.1\r\n")
            clients.append(sock)
        refused = _status(proxy, b"CONNECT chatgpt.com:443 HTTP/1.1")
        assert refused.startswith(b"HTTP/1.1 503")
        clients.pop().close()
        deadline = time.monotonic() + 2
        while time.monotonic() < deadline:
            replacement = socket.create_connection(("127.0.0.1", proxy.port), timeout=2)
            replacement.sendall(b"CONNECT chatgpt.com:443 HTTP/1.1\r\n\r\n")
            response, _ = _read_headers(replacement)
            if response.startswith(b"HTTP/1.1 200"):
                replacement.close()
                break
            replacement.close()
            time.sleep(.05)
        else:
            pytest.fail("connection slot was not released after a stalled client closed")
    finally:
        for client in clients:
            client.close()
        proxy.stop()
        for peer in peers:
            peer.close()


@pytest.mark.external
def test_proxy_ssrf_guard(monkeypatch):
    peers = []
    blocked = [
        "127.0.0.1", "10.0.0.5", "169.254.1.1", "100.100.1.1", "::1",
        "::ffff:127.0.0.1", "224.0.0.1", "ff02::1", "64:ff9b::127.0.0.1",
    ]
    _resolver(monkeypatch, {"chatgpt.com": [(address, 443) for address in blocked]})
    calls = []
    proxy = codex_egress.start(connect=lambda address, port: calls.append((address, port)), idle_timeout=1)
    try:
        assert _status(proxy, b"CONNECT chatgpt.com:443 HTTP/1.1").startswith(b"HTTP/1.1 502")
        assert calls == []
        _resolver(monkeypatch, {"chatgpt.com": [("8.8.8.8", 443)]})
        proxy._connect = _echo_factory(peers)
        client, response, _ = _wire(proxy, b"CONNECT chatgpt.com:443 HTTP/1.1\r\n\r\n")
        assert response.startswith(b"HTTP/1.1 200")
        client.close()

        _resolver(monkeypatch, {"chatgpt.com": [("2606:4700:4700::1111", 443), ("8.8.8.8", 443)]})
        attempts = []
        echo = _echo_factory(peers)
        def fallback(address, port):
            attempts.append(address)
            if ":" in address:
                raise OSError("first global address unavailable")
            return echo(address, port)
        proxy._connect = fallback
        client, response, _ = _wire(proxy, b"CONNECT chatgpt.com:443 HTTP/1.1\r\n\r\n")
        assert response.startswith(b"HTTP/1.1 200")
        assert attempts == ["2606:4700:4700::1111", "8.8.8.8"]
        client.close()
    finally:
        proxy.stop()
        for peer in peers:
            peer.close()


@pytest.mark.external
def test_proxy_upstream_error_is_502(monkeypatch):
    _resolver(monkeypatch, {"chatgpt.com": [("8.8.8.8", 443)]})
    def fail_connect(_address, _port):
        raise OSError("synthetic connect failure")
    proxy = codex_egress.start(connect=fail_connect)
    try:
        assert _status(proxy, b"CONNECT chatgpt.com:443 HTTP/1.1").startswith(b"HTTP/1.1 502")
    finally:
        proxy.stop()


@pytest.mark.external
def test_proxy_logs_sanitised_decisions(monkeypatch, caplog):
    peers = []
    _resolver(monkeypatch, {"chatgpt.com": [("8.8.8.8", 443)]})
    logger = codex_egress._LOG
    logger.addHandler(caplog.handler)
    caplog.set_level("INFO", logger=logger.name)
    proxy = codex_egress.start(connect=_echo_factory(peers), idle_timeout=1)
    try:
        client, response, _ = _wire(proxy, b"CONNECT chatgpt.com:443 HTTP/1.1\r\n\r\n")
        assert response.startswith(b"HTTP/1.1 200")
        client.sendall(b"payload-canary-DO-NOT-LOG")
        client.close()
        assert _status(proxy, b"CONNECT example.com:443 HTTP/1.1").startswith(b"HTTP/1.1 403")

        before = len(caplog.records)
        injected = _status(proxy, b"CONNECT bad\r\nALLOW chatgpt.com:443 HTTP/1.1")
        assert injected.startswith(b"HTTP/1.1 400")
        injection_records = caplog.records[before:]
        assert any(record.getMessage() == "REFUSE 400" for record in injection_records)
        assert not any("ALLOW" in record.getMessage() for record in injection_records)

        long_host = b"a" * 4000
        assert _status(proxy, b"CONNECT " + long_host + b":443 HTTP/1.1").startswith(b"HTTP/1.1 403")
        assert codex_egress._safe_target("a\x00b\x1fc\x7fd", "4\n43") == "abcd:443"
        assert len(codex_egress._safe_target("x" * 4000, "443")) == 255
        messages = [record.getMessage() for record in caplog.records]
        assert any(record.levelname == "INFO" and record.getMessage() == "ALLOW chatgpt.com:443"
                   for record in caplog.records)
        assert any(record.levelname == "WARNING" and record.getMessage() == "DENY example.com:443"
                   for record in caplog.records)
        assert any(record.levelname == "WARNING" and record.getMessage() == "REFUSE 403"
                   for record in caplog.records)
        assert not any("payload-canary-DO-NOT-LOG" in message for message in messages)
        assert any(message.startswith("DENY ") and len(message) <= len("DENY ") + 255
                   for message in messages)
    finally:
        proxy.stop()
        logger.removeHandler(caplog.handler)
        for peer in peers:
            peer.close()


@pytest.mark.external
def test_proxy_stop_closes_everything(monkeypatch):
    peers = []
    _resolver(monkeypatch, {"chatgpt.com": [("8.8.8.8", 443)]})
    proxy = codex_egress.start(connect=_echo_factory(peers), header_timeout=10, idle_timeout=30)
    tunnel, response, _ = _wire(proxy, b"CONNECT chatgpt.com:443 HTTP/1.1\r\n\r\n")
    assert response.startswith(b"HTTP/1.1 200")
    stalled = socket.create_connection(("127.0.0.1", proxy.port), timeout=2)
    stalled.sendall(b"CONNECT chatgpt.com:443 HTTP/1.1\r\n")
    started = time.monotonic()
    proxy.stop()
    proxy.stop()
    assert time.monotonic() - started < 1
    for sock in (tunnel, stalled):
        sock.settimeout(1)
        try:
            assert sock.recv(1) == b""
        except (ConnectionResetError, OSError):
            pass
        sock.close()
    with pytest.raises(OSError):
        socket.create_connection(("127.0.0.1", proxy.port), timeout=.5)
    for peer in peers:
        peer.close()


def test_profile_network_rules(tmp_path, monkeypatch):
    home, _codex_home, repo, root, kube, _ = _profile_env(tmp_path, monkeypatch)
    kube.write_text("server: https://127.0.0.1:53245\n")
    profile = agent._codex_sandbox_profile(root, kube, 18181)
    assert "(deny network*)" in profile
    assert '(allow network-outbound (remote tcp "localhost:18181"))' in profile
    assert '(allow network-outbound (remote tcp "localhost:53245"))' in profile
    network_allow = [line for line in profile.splitlines()
                     if line.startswith("(allow network")]
    assert network_allow == [
        '(allow network-outbound (remote tcp "localhost:18181"))',
        '(allow network-outbound (remote tcp "localhost:53245"))',
    ]

    kube.write_text("server: https://cluster.example:443\n")
    assert '(allow network-outbound (remote tcp "localhost:53245"))' not in agent._codex_sandbox_profile(root, kube, 18181)
    kube.write_text("server: https://cluster.example:443\nserver: https://localhost:1234\n")
    assert '(allow network-outbound (remote tcp "localhost:1234"))' not in agent._codex_sandbox_profile(root, kube, 18181)

    symlink = tmp_path / "kube-link"
    symlink.symlink_to(kube)
    assert agent._codex_sandbox_profile(root, symlink, 18181) == ""
    assert agent._ask_kube_local_port(tmp_path / "missing") is None
    assert agent._ask_kube_local_port(symlink) is None
    fifo = tmp_path / "kube-fifo"
    os.mkfifo(fifo)
    assert agent._ask_kube_local_port(fifo) is None
    for invalid in (True, 0, 65536, "8080"):
        assert agent._codex_sandbox_profile(root, kube, invalid) == ""
    assert home.is_dir() and repo.is_dir() and root.is_dir()


def test_profile_mach_exec_signal_rules(tmp_path, monkeypatch):
    _home, _codex_home, _repo, _root, _kube, profile = _profile_env(tmp_path, monkeypatch)
    for service in (
        "com.apple.nsurlsessiond", "com.apple.trustd", "com.apple.pasteboard.1",
        "com.apple.metadata.mds", "com.apple.coreservices.launchservicesd",
        "com.apple.nsurlsessiond-launchondemand",
    ):
        assert service in profile
    assert '(xpc-service-name-prefix "")' in profile
    for binary in (
        "/bin/launchctl", "/usr/bin/pbcopy", "/usr/bin/pbpaste", "/usr/bin/security",
        "/usr/bin/open", "/usr/bin/osascript", "/usr/bin/shortcuts", "/usr/bin/defaults",
    ):
        assert f'(literal "{binary}")' in profile
    assert "(deny process-exec (subpath \"" in profile
    assert "(deny file-map-executable (subpath \"" in profile
    assert "(deny signal)" in profile
    assert "(allow signal (target self) (target children))" in profile
    assert "com.apple.SecurityServer" not in profile
    assert "com.apple.trustd.agent" not in profile


@pytest.mark.skipif(sys.platform != "darwin", reason="real sandbox-exec probes require macOS")
def test_sandbox_blocks_unix_sockets(tmp_path, monkeypatch):
    _home, _codex_home, _repo, _root, kube, _ = _profile_env(tmp_path, monkeypatch)
    kube.write_text("server: https://localhost:53245\n")
    profile = agent._codex_sandbox_profile(_root, kube, 18181)
    socket_dir = tempfile.mkdtemp(prefix="cxe", dir="/private/tmp")
    socket_path = os.path.join(socket_dir, "control.sock")
    assert len(socket_path.encode()) < 100
    server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    try:
        server.bind(socket_path)
        server.listen(1)
        control = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        control.connect(socket_path)
        server.settimeout(2)
        server.accept()[0].close()
        control.close()
        script = "import socket,sys;s=socket.socket(socket.AF_UNIX,socket.SOCK_STREAM);s.connect(sys.argv[1])"
        denied = _sandbox(profile, script, socket_path)
        assert denied.returncode != 0 and "Operation not permitted" in denied.stderr  # agent-audit: allow assert-removed same assertion, re-indented into try/finally
    finally:
        server.close()
        shutil.rmtree(socket_dir)


@pytest.mark.skipif(sys.platform != "darwin", reason="real sandbox-exec probes require macOS")
@pytest.mark.external
def test_sandbox_tcp_only_to_proxy_and_kube(tmp_path, monkeypatch):
    peers = []
    _resolver(monkeypatch, {"chatgpt.com": [("8.8.8.8", 443)]})
    proxy = codex_egress.start(connect=_echo_factory(peers), idle_timeout=3)
    kube_listener = _listener()
    other_listener = _listener()
    home, _codex_home, _repo, root, kube, _ = _profile_env(
        tmp_path, monkeypatch, f"server: https://127.0.0.1:{kube_listener.getsockname()[1]}\n")
    profile = agent._codex_sandbox_profile(root, kube, proxy.port)
    code = r'''
import errno,json,socket,sys
def connect(host,port):
    s=socket.socket(socket.AF_INET,socket.SOCK_STREAM)
    try:
        s.settimeout(2); s.connect((host,int(port))); return s,None
    except OSError as e: return None,e.errno
other,other_error=connect('127.0.0.1',sys.argv[1])
world,world_error=connect('192.0.2.1',sys.argv[2])
proxy,proxy_error=connect('127.0.0.1',sys.argv[2])
proxy_status=''
if proxy:
    proxy.sendall(b'CONNECT chatgpt.com:443 HTTP/1.1\r\nHost: chatgpt.com\r\n\r\n')
    proxy_status=proxy.recv(256).decode()
kube,kube_error=connect('127.0.0.1',sys.argv[3])
print(json.dumps({'other':other_error,'world':world_error,'proxy':proxy_error,'proxy_status':proxy_status,'kube':kube_error}))
for s in (other,world,proxy,kube):
    if s: s.close()
'''
    outside = socket.create_connection(other_listener.getsockname(), timeout=2)
    outside.close()
    outside_peer, _ = other_listener.accept()
    outside_peer.close()
    denied = _sandbox(profile, code, other_listener.getsockname()[1], proxy.port, kube_listener.getsockname()[1])
    assert denied.returncode == 0, denied.stderr
    outcome = json.loads(denied.stdout)
    assert outcome["other"] == errno.EPERM
    assert outcome["world"] == errno.EPERM
    assert outcome["proxy"] is None and outcome["proxy_status"].startswith("HTTP/1.1 200")
    assert outcome["kube"] is None
    kube_listener.accept()[0].close()
    proxy.stop()
    kube_listener.close()
    other_listener.close()
    for peer in peers:
        peer.close()
    assert home.is_dir()


@pytest.mark.skipif(sys.platform != "darwin", reason="real sandbox-exec probes require macOS")
@pytest.mark.external
def test_sandbox_blocks_bind_and_udp(tmp_path, monkeypatch):
    proxy = codex_egress.start()
    _home, _codex_home, _repo, root, kube, _ = _profile_env(tmp_path, monkeypatch)
    profile = agent._codex_sandbox_profile(root, kube, proxy.port)
    code = r'''
import errno,json,socket,sys
tcp=socket.socket(socket.AF_INET,socket.SOCK_STREAM)
try:
    tcp.bind(('127.0.0.1',0)); tcp.listen(1); bind_error=None
except OSError as e: bind_error=e.errno
udp_results=[]
for address in (('8.8.8.8',53),('127.0.0.1',int(sys.argv[1]))):
    udp=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
    try: udp.sendto(b'probe',address); udp_results.append(None)
    except OSError as e: udp_results.append(e.errno)
print(json.dumps({'bind':bind_error,'udp':udp_results}))
'''
    outside_tcp = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    outside_tcp.bind(("127.0.0.1", 0))
    outside_tcp.listen(1)
    outside_udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    assert outside_udp.sendto(b"control", ("8.8.8.8", 53)) == len(b"control")
    assert outside_udp.sendto(b"control", ("127.0.0.1", proxy.port)) == len(b"control")
    result = _sandbox(profile, code, proxy.port)
    assert result.returncode == 0, result.stderr
    outcome = json.loads(result.stdout)
    assert outcome["bind"] == errno.EPERM
    assert outcome["udp"] == [errno.EPERM, errno.EPERM]
    outside_tcp.close()
    outside_udp.close()
    proxy.stop()


@pytest.mark.skipif(sys.platform != "darwin", reason="real sandbox-exec probes require macOS")
@pytest.mark.external
def test_sandbox_blocks_exec_and_signal(tmp_path, monkeypatch):
    raw_root = Path(tempfile.mkdtemp(prefix="k3dm-codex-root-", dir="/tmp"))
    root = raw_root
    (root / "tmp").mkdir()
    copied = root / "tmp" / "true"
    shutil.copyfile("/usr/bin/true", copied)
    copied.chmod(0o700)
    assert str(raw_root).startswith("/tmp/")
    assert os.path.realpath(raw_root) != str(raw_root)
    _home, _codex_home, _repo, _unused_root, kube, _ = _profile_env(tmp_path, monkeypatch)
    profile = agent._codex_sandbox_profile(root, kube, 18181)
    real_root = os.path.realpath(root)
    assert f'(subpath "{real_root}")' in profile
    outside = subprocess.Popen(["/bin/sleep", "30"])
    code = r'''
import errno,json,os,signal,subprocess,sys
binaries=['/bin/launchctl','/usr/bin/pbcopy','/usr/bin/pbpaste','/usr/bin/security','/usr/bin/open','/usr/bin/osascript','/usr/bin/shortcuts','/usr/bin/defaults']
results={}
for path in binaries:
    try:
        p=subprocess.run([path],input=b'',stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=2)
        results[path]=['ran',p.returncode]
    except OSError as e: results[path]=['denied',e.errno]
try:
    p=subprocess.run(['/usr/bin/true'],capture_output=True,timeout=2)
    true_result=p.returncode
except OSError as e: true_result=e.errno
try:
    subprocess.run([sys.argv[2]],capture_output=True,timeout=2)
    copied='ran'
except OSError as e: copied=e.errno
try:
    os.kill(int(sys.argv[1]),signal.SIGTERM); outside='sent'
except OSError as e: outside=e.errno
child=subprocess.Popen(['/bin/sleep','30'])
os.kill(child.pid,signal.SIGTERM)
child.wait(timeout=2)
print(json.dumps({'tools':results,'true':true_result,'copied':copied,'outside':outside,'child':child.returncode}))
'''
    try:
        result = _sandbox(profile, code, outside.pid, copied, timeout=15)
        assert result.returncode == 0, result.stderr
        outcome = json.loads(result.stdout)
        assert outcome["true"] == 0
        assert outcome["copied"] == errno.EPERM
        assert outcome["outside"] == errno.EPERM
        assert outcome["child"] == -signal.SIGTERM
        assert all(result[0] == "denied" and result[1] == errno.EPERM
                   for result in outcome["tools"].values())
        assert outside.poll() is None
        os.kill(outside.pid, signal.SIGTERM)
        outside.wait(timeout=3)
    finally:
        if outside.poll() is None:
            outside.terminate()
            outside.wait(timeout=3)
        shutil.rmtree(raw_root, ignore_errors=True)


def test_codex_launch_sets_proxy_env_and_cleans_up(monkeypatch, tmp_path):
    class Proxy:
        port = 45678
        def __init__(self, fail=False):
            self.stopped = 0
            self.fail = fail
        def stop(self):
            self.stopped += 1
            if self.fail:
                raise RuntimeError("stop failed")

    proxies = []
    def start_proxy(*_args, **_kwargs):
        proxy = Proxy()
        proxies.append(proxy)
        return proxy
    monkeypatch.setattr(agent.codex_egress, "start", start_proxy)
    profile = '(version 1)(allow default)(deny network*)(allow network-outbound (remote tcp "localhost:45678"))'
    captured, output, home, _repo = _ask_run(
        monkeypatch, tmp_path, "normal", proxy_factory=start_proxy, profile=profile)
    cmd, kwargs = captured[0]
    env = kwargs["env"]
    assert env["HTTPS_PROXY"] == "http://127.0.0.1:45678"
    assert all(env[key] == env["HTTPS_PROXY"] for key in ("HTTP_PROXY", "https_proxy", "http_proxy"))
    assert env["NO_PROXY"] == env["no_proxy"] == "localhost,127.0.0.1,::1"
    assert "localhost:45678" in cmd[cmd.index("-p") + 1]
    assert proxies[-1].stopped == 1 and "ok" in output.read_text()
    assert not (home / ".config/k3d-manager/codex-runs/normal").exists()

    for name, spawn in (("timeout", lambda *_a, **_k: ("", True)),
                        ("exception", lambda *_a, **_k: (_ for _ in ()).throw(RuntimeError("spawn failed")))):
        cap, _out, home, _repo = _ask_run(monkeypatch, tmp_path, name, proxy_factory=start_proxy, spawn=spawn)
        assert cap and proxies[-1].stopped == 1
        assert not (home / f".config/k3d-manager/codex-runs/{name}").exists()

    cleanup_proxy = Proxy(fail=True)
    monkeypatch.setattr(agent.codex_egress, "start", lambda *_a, **_k: cleanup_proxy)
    semaphore = threading.Semaphore(1)
    monkeypatch.setattr(agent, "_ask_semaphore", semaphore)
    home = tmp_path / "home-stop-raises"
    home.mkdir()
    source = home / ".codex"
    source.mkdir()
    (source / "auth.json").write_text("fixture")
    repo = tmp_path / "repo-stop-raises"
    repo.mkdir()
    kube = tmp_path / "kube-stop-raises"
    kube.write_text("server: https://localhost:53245\n")
    jobs = tmp_path / "jobs-stop-raises"
    jobs.mkdir()
    (jobs / "stop-raises").mkdir()
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setenv("CODEX_HOME", str(source))
    monkeypatch.setenv("K3DM_ASK_KUBECONFIG", str(kube))
    monkeypatch.setattr(agent, "REPO_ROOT", str(repo))
    monkeypatch.setattr(agent, "JOB_DIR", jobs)
    monkeypatch.setattr(agent, "_ensure_ask_kubeconfig", lambda: str(kube))
    monkeypatch.setattr(agent, "_notify_job", lambda *_a: None)
    monkeypatch.setattr(agent, "_posix_spawn_capture", lambda *_a, **_k: ("ANSWER:\nok", False))
    monkeypatch.setattr(agent, "_codex_sandbox_profile", lambda *_a: "profile")
    monkeypatch.setattr(agent, "_ask_os_sandbox_enabled", lambda: True)
    with pytest.raises(RuntimeError, match="stop failed"):
        agent._run_cluster_ask("stop-raises", "codex", "how many pods?", "", role="operator")
    assert cleanup_proxy.stopped == 1
    assert not (home / ".config/k3d-manager/codex-runs/stop-raises").exists()
    assert semaphore.acquire(blocking=False)


def test_codex_refuses_without_proxy(monkeypatch, tmp_path):
    starts = []
    def fail_start(*_args, **_kwargs):
        starts.append("start")
        raise OSError("proxy unavailable")
    captured, output, home, _repo = _ask_run(monkeypatch, tmp_path, "proxy-start-fails", proxy_factory=fail_start)
    assert starts == ["start"] and not captured
    assert "could not sandbox codex" in output.read_text()
    assert not (home / ".config/k3d-manager/codex-runs/proxy-start-fails").exists()

    class Proxy:
        port = 45679
        stopped = 0
        def stop(self):
            self.stopped += 1
    proxy = Proxy()
    captured, output, home, _repo = _ask_run(
        monkeypatch, tmp_path, "empty-profile", proxy_factory=lambda *_a, **_k: proxy, profile="")
    assert not captured and "could not sandbox codex" in output.read_text()
    assert proxy.stopped == 1
    assert not (home / ".config/k3d-manager/codex-runs/empty-profile").exists()

    home = tmp_path / "home-missing-sandbox"
    home.mkdir()
    (home / ".codex").mkdir()
    (home / ".codex" / "auth.json").write_text("fixture")
    kube = tmp_path / "kube-missing-sandbox"
    kube.write_text("server: https://localhost:53245\n")
    repo = tmp_path / "repo-missing-sandbox"
    repo.mkdir()
    jobs = tmp_path / "jobs-missing-sandbox"
    jobs.mkdir()
    (jobs / "missing-sandbox").mkdir()
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setenv("CODEX_HOME", str(home / ".codex"))
    monkeypatch.setenv("K3DM_ASK_KUBECONFIG", str(kube))
    monkeypatch.setattr(agent, "REPO_ROOT", str(repo))
    monkeypatch.setattr(agent, "JOB_DIR", jobs)
    monkeypatch.setattr(agent, "_ensure_ask_kubeconfig", lambda: str(kube))
    monkeypatch.setattr(agent, "_notify_job", lambda *_a: None)
    monkeypatch.setattr(agent, "_ask_os_sandbox_enabled", lambda: True)
    real_access = agent.os.access
    monkeypatch.setattr(agent.os, "access", lambda path, mode, *a, **k:
                        False if str(path) == "/usr/bin/sandbox-exec" else real_access(path, mode, *a, **k))
    captured = []
    monkeypatch.setattr(agent.codex_egress, "start", lambda *_a, **_k: pytest.fail("proxy started without sandbox-exec"))
    monkeypatch.setattr(agent, "_posix_spawn_capture", lambda *a, **k: captured.append(a))
    agent._run_cluster_ask("missing-sandbox", "codex", "how many pods?", "", role="operator")
    output = (jobs / "missing-sandbox" / "output").read_text()
    assert not captured and "could not sandbox codex" in output
    assert not (home / ".config/k3d-manager/codex-runs/missing-sandbox").exists()


def test_codex_answer_is_scrubbed(monkeypatch, tmp_path):
    raw = ("ANSWER:\nToken: ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789\n\n"
           "OBSERVATIONS:\n- TITLE: Fixture bug | BODY: Bearer hvs.secret-token-canary\n")
    captured, output, _home, repo = _ask_run(
        monkeypatch, tmp_path, "scrub", spawn=lambda *_a, **_k: (raw, False))
    assert captured
    posted = output.read_text()
    assert "ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789" not in posted
    assert "hvs.secret-token-canary" not in posted
    files = list((repo / "docs" / "bugs").glob("*-fixture-bug.md"))
    assert len(files) == 1
    filed = files[0].read_text()
    assert "hvs.secret-token-canary" not in filed
    assert "***REDACTED***" in filed


def test_sandbox_off_starts_no_proxy(monkeypatch, tmp_path):
    def should_not_start(*_args, **_kwargs):
        pytest.fail("sandbox-off Codex run started the egress proxy")
    monkeypatch.setenv("K3DM_ASK_OS_SANDBOX", "0")
    captured, output, _home, _repo = _ask_run(
        monkeypatch, tmp_path, "sandbox-off", sandbox=False, proxy_factory=should_not_start)
    assert captured and "ok" in output.read_text()
    assert "--dangerously-bypass-approvals-and-sandbox" not in captured[0][0]
