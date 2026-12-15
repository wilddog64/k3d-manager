"""Offline coverage for the read-only hub host status command."""
import importlib.util
from importlib.machinery import SourceFileLoader
import json
import os
import plistlib
import subprocess
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import pytest


ROOT = Path(__file__).resolve().parents[3]
FIXTURES = ROOT / "scripts/tests/fixtures/host-status"


@pytest.fixture
def status_module(tmp_path, monkeypatch):
    home = tmp_path / "home"
    stub_path = tmp_path / "stub-bin"
    home.mkdir()
    stub_path.mkdir()
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setenv("PATH", str(stub_path))
    monkeypatch.setenv("XDG_CONFIG_HOME", str(home / ".config"))
    path = ROOT / "bin/k3dm-host-status"
    spec = importlib.util.spec_from_loader("host_status_cli", SourceFileLoader("host_status_cli", str(path)))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module, home, stub_path


def _capture(name):
    lines = (FIXTURES / name).read_text().splitlines()
    rc_line = next(line for line in lines if line.startswith("rc="))
    return int(rc_line[3:]), "\n".join(lines[lines.index(rc_line) + 1:])


def _runner(monkeypatch, overrides=None, lsof=None):
    overrides = overrides or {}
    calls = []

    def run(argv, **_kwargs):
        calls.append(argv)
        if argv[0] == "/usr/sbin/lsof":
            return subprocess.CompletedProcess(argv, 0, lsof if lsof is not None else
                                                (FIXTURES / "cloudflared-lsof.txt").read_text(), "")
        name = next(name for name, label in {
            "hermes": "com.k3d-manager.hermes", "webhook": "com.k3d-manager.webhook",
            "cloud-bridge": "com.k3d-manager.cloud-bridge",
            "cloudflare-tunnel": "com.k3d-manager.cloudflare-tunnel"}.items() if label in argv[-1])
        rc, output = overrides.get(name, _capture(f"launchctl-print-{name}.txt"))
        return subprocess.CompletedProcess(argv, rc, output if rc == 0 else "", output if rc else "")

    return run, calls


class _Handler(BaseHTTPRequestHandler):
    webhook_body = b'{"all_ok":true,"services":[{"name":"slack","ok":true,"detail":"ok"}]}'
    ready_body = b'{"status":200,"readyConnections":4,"connectorId":"secret-id"}'
    ready_http_status = 200
    redirect_ready = False
    webhook_delay = 0.0
    webhook_release = threading.Event()
    proxy_hits = []
    request_paths = []

    def do_GET(self):
        self.request_paths.append(self.path)
        if self.path.startswith("http://"):
            self.proxy_hits.append(self.path)
            if len(self.proxy_hits) == 1:
                self.send_response(302)
                self.send_header("Location", "http://example.invalid/next")
                self.end_headers()
                return
            body, status = b"proxy reached", 200
        elif self.path == "/api/v1/health?quick=1":
            self.webhook_release.wait(self.webhook_delay)
            body, status = self.webhook_body, 200
        elif self.path == "/ready":
            if self.redirect_ready:
                self.send_response(302)
                self.send_header("Location", "/elsewhere")
                self.end_headers()
                return
            body, status = self.ready_body, self.ready_http_status
        else:
            body, status = b"{}", 404
        self.send_response(status)
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def log_message(self, *_args):
        pass


@pytest.fixture
def server():
    _Handler.webhook_body = b'{"all_ok":true,"services":[{"name":"slack","ok":true,"detail":"ok"}]}'
    _Handler.ready_body = b'{"status":200,"readyConnections":4,"connectorId":"secret-id"}'
    _Handler.ready_http_status = 200
    _Handler.redirect_ready = False
    _Handler.webhook_delay = 0.0
    _Handler.webhook_release = threading.Event()
    _Handler.proxy_hits = []
    _Handler.request_paths = []
    instance = ThreadingHTTPServer(("127.0.0.1", 0), _Handler)
    instance.daemon_threads = True
    thread = threading.Thread(target=instance.serve_forever, daemon=True)
    thread.start()
    yield instance
    _Handler.webhook_release.set()
    instance.shutdown()
    thread.join()
    instance.server_close()


def _status_probe(cli, home, monkeypatch, server, probes):
    role_file = home / "role"
    role_file.write_text("hub\n")
    for line in (FIXTURES / "markers.txt").read_text().splitlines():
        if "=" not in line or line.startswith("#") or line.startswith("now="):
            continue
        marker, value = line.split("=", 1)
        target = home / marker.split("~/", 1)[1]
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(value)
    monkeypatch.setattr(cli.os, "getuid", lambda: 501)
    monkeypatch.setattr(probes.HEARTBEAT, "_reader_token", lambda: "reader")
    run, _ = _runner(monkeypatch, lsof=(FIXTURES / "cloudflared-lsof.txt").read_text().replace(
        "127.0.0.1:20241", f"127.0.0.1:{server.server_port}"))
    webhook_url = f"http://127.0.0.1:{server.server_port}/api/v1/health?quick=1"
    class LocalOpener:
        def __call__(self, _url, timeout):
            import urllib.request
            return urllib.request.urlopen(f"http://127.0.0.1:{server.server_port}/ready", timeout=timeout)
    return role_file, webhook_url, lambda: probes.collect(now=1796505510, runner=run,
        webhook_url=webhook_url, opener=LocalOpener())


def test_slow_healthy_webhook_uses_long_timeout(status_module, monkeypatch, server, tmp_path):
    cli, home, stub_path = status_module
    assert os.environ["HOME"] == str(home) and os.environ["PATH"] == str(stub_path)
    assert server.server_address[0] == "127.0.0.1"
    assert server.server_port != 7443
    probes = __import__("host_status.probes", fromlist=["HEARTBEAT"])
    _Handler.webhook_delay = 3.0
    role_file, webhook_url, collect_status = _status_probe(cli, home, monkeypatch, server, probes)
    monkeypatch.setattr(cli, "collect", collect_status)
    report_path = tmp_path / "slow-webhook.json"
    assert cli.main(["--role-file", str(role_file), "--json", str(report_path)]) == 0
    services = {item["name"]: item for item in json.loads(report_path.read_text())["services"]}
    assert services["webhook"]["state"] == "healthy"
    assert services["webhook"]["probe_status"] == "ok"
    assert services["cloudflare-tunnel"]["state"] == "healthy"
    assert "/api/v1/health?quick=1" in _Handler.request_paths
    assert webhook_url == f"http://127.0.0.1:{server.server_port}/api/v1/health?quick=1"


def test_slow_webhook_positive_control_enforces_timeout(status_module, monkeypatch, server):
    cli, home, stub_path = status_module
    assert os.environ["HOME"] == str(home) and os.environ["PATH"] == str(stub_path)
    assert server.server_address[0] == "127.0.0.1"
    assert server.server_port != 7443
    probes = __import__("host_status.probes", fromlist=["HEARTBEAT"])
    _Handler.webhook_delay = 3.0
    monkeypatch.setattr(probes, "WEBHOOK_TIMEOUT_SECONDS", 1)
    role_file, webhook_url, collect_status = _status_probe(cli, home, monkeypatch, server, probes)
    monkeypatch.setattr(cli, "collect", collect_status)
    report_path = home / "timeout.json"
    started = __import__("time").monotonic()
    assert cli.main(["--role-file", str(role_file), "--json", str(report_path)]) == 1
    elapsed = __import__("time").monotonic() - started
    services = {item["name"]: item for item in json.loads(report_path.read_text())["services"]}
    assert services["webhook"]["probe_status"] == "failed"
    assert services["cloudflare-tunnel"]["state"] == "origin_down"
    assert 0.8 <= elapsed < 2.5
    assert "/api/v1/health?quick=1" in _Handler.request_paths
    assert webhook_url == f"http://127.0.0.1:{server.server_port}/api/v1/health?quick=1"


def test_webhook_timeout_constant_is_wired(status_module, monkeypatch, server):
    cli, home, stub_path = status_module
    assert os.environ["HOME"] == str(home) and os.environ["PATH"] == str(stub_path)
    assert server.server_address[0] == "127.0.0.1"
    assert server.server_port != 7443
    probes = __import__("host_status.probes", fromlist=["HEARTBEAT"])
    role_file, webhook_url, collect_status = _status_probe(cli, home, monkeypatch, server, probes)
    assert role_file.exists()
    assert webhook_url == f"http://127.0.0.1:{server.server_port}/api/v1/health?quick=1"
    assert type(probes.WEBHOOK_TIMEOUT_SECONDS) is int
    assert probes.WEBHOOK_TIMEOUT_SECONDS == 15
    received = []
    original_webhook = probes.HEARTBEAT._webhook
    monkeypatch.setattr(probes.HEARTBEAT, "_webhook", lambda config, timeout:
                        received.append((config, timeout)) or (True, True))
    collect_status()
    assert received and received[0] == ({"webhook_url": webhook_url}, probes.WEBHOOK_TIMEOUT_SECONDS)
    monkeypatch.setattr(probes.HEARTBEAT, "_webhook", original_webhook)
    collect_status()
    assert "/api/v1/health?quick=1" in _Handler.request_paths


def test_snapshot_classifies_capture_and_reports_typed_sanitized_output(status_module, monkeypatch, server, tmp_path, capsys):
    cli, home, stub_path = status_module
    assert os.environ["HOME"] == str(home) and os.environ["PATH"] == str(stub_path)
    assert server.server_address[0] == "127.0.0.1" and server.server_port > 0
    role_file = home / "role"
    role_file.write_text("hub\n")
    markers = (FIXTURES / "markers.txt").read_text().splitlines()
    for line in markers:
        if "=" not in line or line.startswith("#") or line.startswith("now="):
            continue
        marker, value = line.split("=", 1)
        target = home / marker.split("~/", 1)[1]
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(value)
    monkeypatch.setattr(cli.os, "getuid", lambda: 501)
    run, calls = _runner(monkeypatch)
    planted = "xoxb-fake-slack-token https://hc-ping.com/00000000-0000-0000-0000-000000000000 K3DM_SECRET=fake-env"
    def runner_with_sensitive_capture(argv):
        result = run(argv)
        if argv[0] == "launchctl":
            raw = result.stdout + "\n\tK3DM_WEBHOOK_TOKEN=" + planted + "\n"
            result = subprocess.CompletedProcess(argv, result.returncode, raw, result.stderr)
        return result
    probes = __import__("host_status.probes", fromlist=["HEARTBEAT"])
    monkeypatch.setattr(probes.HEARTBEAT, "_reader_token", lambda: "fake-token")
    original_webhook = probes.HEARTBEAT._webhook
    monkeypatch.setattr(probes.HEARTBEAT, "_webhook", lambda _config, timeout:
                        original_webhook({"webhook_url": f"http://127.0.0.1:{server.server_port}/api/v1/health?quick=1"}, timeout))
    # The captured tunnel listener is redirected to the local server through the opener seam.
    class LocalOpener:
        def __call__(self, _url, timeout):
            import urllib.request
            return urllib.request.urlopen(f"http://127.0.0.1:{server.server_port}/ready", timeout=timeout)
    monkeypatch.setattr(cli, "collect", lambda: probes.collect(now=1796505510, runner=runner_with_sensitive_capture,
        webhook_url=f"http://127.0.0.1:{server.server_port}/api/v1/health?quick=1", opener=LocalOpener()))
    report_path = tmp_path / "status.json"
    assert cli.main(["--check", "--role-file", str(role_file), "--json", str(report_path)]) == 0
    stdout = capsys.readouterr().out
    report = json.loads(report_path.read_text())
    assert [item["name"] for item in report["services"]] == ["hermes", "webhook", "cloud-bridge", "cloudflare-tunnel"]
    assert all(item["state"] == "healthy" for item in report["services"])
    assert isinstance(report["observed_at"], int)
    assert all(set(item) == {"name", "state", "pid", "last_exit_code", "marker_age_seconds", "probe_status", "ready_connections"}
               for item in report["services"])
    assert planted not in report_path.read_text() + stdout
    assert "secret-id" not in report_path.read_text() + stdout
    assert "K3DM_WEBHOOK_TOKEN=" + planted in runner_with_sensitive_capture(
        ["launchctl", "print", "gui/501/com.k3d-manager.webhook"]).stdout
    # agent-audit: allow assert-removed same check, the expected command is now the absolute path
    assert all(argv[0] in {"launchctl", "/usr/sbin/lsof"} for argv in calls)


def test_connector_zero_and_webhook_origin_failure(status_module, monkeypatch, server):
    cli, home, _ = status_module
    role_file = home / "role"
    role_file.write_text("hub")
    for line in (FIXTURES / "markers.txt").read_text().splitlines():
        if "=" not in line or line.startswith("#") or line.startswith("now="):
            continue
        marker, value = line.split("=", 1)
        target = home / marker.split("~/", 1)[1]
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(value)
    monkeypatch.setattr(cli.os, "getuid", lambda: 501)
    probes = __import__("host_status.probes", fromlist=["HEARTBEAT"])
    monkeypatch.setattr(probes.HEARTBEAT, "_reader_token", lambda: "reader")
    run, _ = _runner(monkeypatch)

    class LocalOpener:
        def __init__(self, payload): self.payload = payload
        def __call__(self, _url, timeout):
            import urllib.request
            _Handler.ready_body = self.payload
            return urllib.request.urlopen(f"http://127.0.0.1:{server.server_port}/ready", timeout=timeout)

    monkeypatch.setattr(cli, "collect", lambda: probes.collect(now=1796505510, runner=run,
        opener=LocalOpener(b'{"status":503,"readyConnections":0}')))
    assert cli.main(["--role-file", str(role_file)]) == 1
    _Handler.webhook_body = b'{"all_ok":false,"services":[{"name":"slack","ok":false,"detail":"down"}]}'
    monkeypatch.setattr(cli, "collect", lambda: probes.collect(now=1796505510, runner=run,
        opener=LocalOpener(b'{"status":200,"readyConnections":4}')))
    assert cli.main(["--role-file", str(role_file)]) == 1
    _Handler.webhook_body = b'{"all_ok":true,"services":[{"name":"slack","ok":true,"detail":"ok"}]}'


def test_degraded_webhook_with_ready_tunnel(status_module, monkeypatch, server, tmp_path):
    cli, home, _ = status_module
    role_file = home / "role"
    role_file.write_text("hub")
    for line in (FIXTURES / "markers.txt").read_text().splitlines():
        if "=" not in line or line.startswith("#") or line.startswith("now="):
            continue
        marker, value = line.split("=", 1)
        target = home / marker.split("~/", 1)[1]
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(value)
    monkeypatch.setattr(cli.os, "getuid", lambda: 501)
    probes = __import__("host_status.probes", fromlist=["HEARTBEAT"])
    monkeypatch.setattr(probes.HEARTBEAT, "_reader_token", lambda: "reader")
    _Handler.webhook_body = b'{"all_ok":false,"services":[{"name":"slack","ok":false,"detail":"down"}]}'
    run, _ = _runner(monkeypatch)

    class LocalOpener:
        def __call__(self, _url, timeout):
            import urllib.request
            return urllib.request.urlopen(f"http://127.0.0.1:{server.server_port}/ready", timeout=timeout)

    report_path = tmp_path / "degraded.json"
    monkeypatch.setattr(cli, "collect", lambda: probes.collect(now=1796505510, runner=run,
        webhook_url=f"http://127.0.0.1:{server.server_port}/api/v1/health?quick=1", opener=LocalOpener()))
    assert cli.main(["--role-file", str(role_file), "--json", str(report_path)]) == 1
    services = {item["name"]: item for item in json.loads(report_path.read_text())["services"]}
    assert services["webhook"]["state"] == "degraded"
    assert services["webhook"]["probe_status"] == "degraded"
    assert services["cloudflare-tunnel"]["state"] == "healthy"


def test_http_503_zero_ready_connections_is_connector_down(status_module, monkeypatch, server, tmp_path):
    cli, home, _ = status_module
    role_file = home / "role"
    role_file.write_text("hub")
    for line in (FIXTURES / "markers.txt").read_text().splitlines():
        if "=" not in line or line.startswith("#") or line.startswith("now="):
            continue
        marker, value = line.split("=", 1)
        target = home / marker.split("~/", 1)[1]
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(value)
    monkeypatch.setattr(cli.os, "getuid", lambda: 501)
    probes = __import__("host_status.probes", fromlist=["HEARTBEAT"])
    monkeypatch.setattr(probes.HEARTBEAT, "_reader_token", lambda: "reader")
    _Handler.webhook_body = b'{"all_ok":true,"services":[{"name":"slack","ok":true,"detail":"ok"}]}'
    _Handler.ready_body = b'{"status":503,"readyConnections":0}'
    _Handler.ready_http_status = 503
    run, _ = _runner(monkeypatch)

    class LocalOpener:
        def __call__(self, _url, timeout):
            import urllib.request
            return urllib.request.urlopen(f"http://127.0.0.1:{server.server_port}/ready", timeout=timeout)

    report_path = tmp_path / "connector-down.json"
    monkeypatch.setattr(cli, "collect", lambda: probes.collect(now=1796505510, runner=run,
        webhook_url=f"http://127.0.0.1:{server.server_port}/api/v1/health?quick=1", opener=LocalOpener()))
    assert cli.main(["--role-file", str(role_file), "--json", str(report_path)]) == 1
    tunnel = next(item for item in json.loads(report_path.read_text())["services"]
                  if item["name"] == "cloudflare-tunnel")
    assert tunnel["state"] == "connector_down"
    assert tunnel["probe_status"] == 503
    assert tunnel["ready_connections"] == 0


def test_allowlist_redacts_and_connector_does_not_follow_redirect(status_module, monkeypatch, server):
    cli, home, _ = status_module
    probes = __import__("host_status.probes", fromlist=["_run", "_connector"])
    monkeypatch.setattr(probes.os, "getuid", lambda: 501)
    spawned = []
    def runner(argv, **_kwargs):
        spawned.append(argv)
        return subprocess.CompletedProcess(argv, 0, "", "")
    for argv in (["launchctl", "kick" + "start", "-k", "gui/501/com.k3d-manager.webhook"],
                 ["launchctl", "bootout", "gui/501/com.k3d-manager.webhook"]):
        with pytest.raises(ValueError):
            probes._run(argv, runner)
    assert spawned == []
    probes._run(["launchctl", "print", "gui/501/com.k3d-manager.webhook"], runner)
    assert len(spawned) == 1 and spawned[0][1] == "print"

    monkeypatch.setenv("HTTP_PROXY", f"http://127.0.0.1:{server.server_port}")
    monkeypatch.setenv("http_proxy", f"http://127.0.0.1:{server.server_port}")
    monkeypatch.setenv("NO_PROXY", "")
    monkeypatch.setenv("no_proxy", "")
    _Handler.redirect_ready = True
    _Handler.request_paths = []
    _Handler.proxy_hits = []
    assert probes._connector(runner=lambda *_a: subprocess.CompletedProcess([], 0,
        f"TCP 127.0.0.1:{server.server_port} (LISTEN)", ""))[0] == "invalid"
    assert _Handler.request_paths == ["/ready"] and _Handler.proxy_hits == []
    _Handler.redirect_ready = False


def test_connector_works_with_the_hermes_agent_path(status_module, monkeypatch, server):
    probes = __import__("host_status.probes", fromlist=["_run", "_connector"])
    template = ROOT / "scripts/etc/launchd/com.k3d-manager.hermes.plist.tmpl"
    plist = plistlib.loads(template.read_bytes())
    scheduled_path = plist["EnvironmentVariables"]["PATH"]
    assert scheduled_path == "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
    monkeypatch.setenv("PATH", scheduled_path)
    calls = []

    def runner(argv, **_kwargs):
        calls.append(argv)
        assert argv[0] == "/usr/sbin/lsof"
        return subprocess.CompletedProcess(argv, 0,
            f"TCP 127.0.0.1:{server.server_port} (LISTEN)", "")

    monkeypatch.setattr(probes.os, "getuid", lambda: 501)
    allowed = ["/usr/sbin/lsof", "-nP", "-iTCP", "-sTCP:LISTEN", "-a", "-c", "cloudflared"]
    probes._run(allowed, runner)
    assert probes._connector(runner=runner)[0] == "ready"
    assert calls == [allowed, allowed]


def test_plain_opener_positive_control_uses_proxy_and_follows_redirect(monkeypatch, server):
    import urllib.request
    proxy = f"http://127.0.0.1:{server.server_port}"
    monkeypatch.setenv("HTTP_PROXY", proxy)
    monkeypatch.setenv("http_proxy", proxy)
    monkeypatch.setenv("NO_PROXY", "")
    monkeypatch.setenv("no_proxy", "")
    _Handler.proxy_hits = []
    with urllib.request.build_opener().open("http://example.invalid/ready", timeout=2) as response:
        assert response.read() == b"proxy reached"
    assert _Handler.proxy_hits == ["http://example.invalid/ready", "http://example.invalid/next"]


def test_role_and_json_usage_failures_are_exit_three(status_module, tmp_path):
    cli, home, stub_path = status_module
    assert os.environ["HOME"] == str(home) and os.environ["PATH"] == str(stub_path)
    role_file = home / "role"
    role_file.write_text("m4")
    assert cli.main(["--role-file", str(role_file)]) == 3
    role_file.write_text("hub")
    assert cli.main(["--role-file", str(role_file), "--json", str(tmp_path)]) == 3
    assert cli.main(["--not-an-option"]) == 3


@pytest.mark.parametrize(("name", "changes", "webhook_state", "expected"), [
    ("webhook", {"launchd_status": "unavailable", "pid": 5774, "last_exit_code": 0}, None, "unknown"),
    ("webhook", {"launchd_status": "not_loaded"}, None, "down"),
    ("hermes", {"marker_fresh": True, "state": "not running"}, None, "healthy"),
    ("hermes", {"marker_fresh": False}, None, "down"),
    ("cloud-bridge", {"state": "running", "marker_fresh": True}, None, "healthy"),
    ("cloud-bridge", {"state": "waiting", "marker_fresh": True}, None, "down"),
    ("webhook", {"state": "waiting"}, None, "down"),
    ("webhook", {"state": "running", "probe_status": "ok", "all_ok": True}, None, "healthy"),
    ("webhook", {"state": "running", "probe_status": "degraded", "all_ok": False}, None, "degraded"),
    ("webhook", {"state": "running", "probe_status": "no_credential"}, None, "unknown"),
    ("webhook", {"state": "running", "probe_status": "failed"}, None, "down"),
    ("cloudflare-tunnel", {"state": "waiting"}, None, "down"),
    ("cloudflare-tunnel", {"state": "running", "connector_status": None}, None, "unknown"),
    ("cloudflare-tunnel", {"state": "running", "connector_status": "invalid"}, None, "unknown"),
    ("cloudflare-tunnel", {"state": "running", "connector_status": "zero"}, None, "connector_down"),
    ("cloudflare-tunnel", {"state": "running", "connector_status": "ready"}, "down", "origin_down"),
    ("cloudflare-tunnel", {"state": "running", "connector_status": "ready"}, "unknown", "healthy"),
    ("cloudflare-tunnel", {"state": "running", "connector_status": "ready"}, "degraded", "healthy"),
])
def test_classification_table(name, changes, webhook_state, expected):
    from host_status.classify import classify

    facts = {"launchd_status": "loaded", "state": "running", "marker_fresh": False,
             "probe_status": None, "all_ok": None, "connector_status": None}
    facts.update(changes)
    assert classify(name, facts, webhook_state) == expected
