"""Offline safety and behaviour tests for the hub heartbeat sender."""

import io
import json
import os
import subprocess
import sys
import threading
import time
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
import hub_heartbeat as heartbeat  # noqa: E402


class Response:
    def __init__(self, status, body):
        self.status = status
        self.body = body.encode() if isinstance(body, str) else body

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False

    def read(self):
        return self.body


class StandIn:
    def __init__(self, watchdog=None, metrics=None, post_status=202, fail_get=False, fail_alive=False):
        self.watchdog = watchdog if watchdog is not None else [{"status": {"state": "active", "silencedBy": [], "inhibitedBy": []},
                                                                 "updatedAt": "2026-12-30T12:00:00Z"}]
        self.metrics = metrics if metrics is not None else (
            'alertmanager_notification_requests_total{integration="email",receiver="warning"} 12\n'
            'alertmanager_notification_requests_total{integration="email",receiver="sms"} 4\n'
            'alertmanager_notification_requests_failed_total{integration="email",receiver="warning"} 0\n'
            'alertmanager_notification_requests_failed_total{integration="email",receiver="sms"} 0\n')
        self.post_status = post_status
        self.fail_get = fail_get
        self.fail_alive = fail_alive
        self.unknown_alertmanager_answer = False
        self.posts = []
        self.gets = []

    def open(self, request, timeout):
        assert timeout == heartbeat.TIMEOUT
        if request.get_method() == "POST":
            self.posts.append((request.full_url, request.data.decode("ascii")))
            if self.fail_alive and request.full_url.endswith(heartbeat.ALIVE_JOB):
                raise OSError("offline stand-in")
            return Response(self.post_status, "")
        self.gets.append(request.full_url)
        if self.fail_get:
            raise OSError("offline stand-in")
        if request.full_url.endswith("/metrics"):
            return Response(200, self.metrics)
        if self.unknown_alertmanager_answer:
            return Response(200, '{"unexpected": true}')
        return Response(200, json.dumps(self.watchdog))


def setup(tmp_path, *, role="hub\n", server=None, **kwargs):
    role_file = tmp_path / "config/k3d-manager/machine-role"
    role_file.parent.mkdir(parents=True, exist_ok=True)
    role_file.write_text(role)
    server = server or StandIn()
    code = heartbeat.run(alertmanager_url="http://127.0.0.1:19093",
                         pushgateway_url="http://127.0.0.1:9091",
                         role_path=role_file, state_path=tmp_path / "state.json",
                         now=1798632000, opener=server, log=io.StringIO(), **kwargs)
    return code, server, tmp_path / "state.json"


def test_positive_control_sends_only_fixed_signals_and_state_is_private(tmp_path):
    code, server, state = setup(tmp_path)
    assert code == 0
    assert server.posts == [
        ("http://127.0.0.1:9091/metrics/job/k3dm-hub-alerts", "k3dm_hub_alerts_work 1\n"),
        ("http://127.0.0.1:9091/metrics/job/k3dm-hub-alive", "k3dm_hub_alive 1\n"),
    ]
    assert json.loads(state.read_text()) == {"email": {"blocked": False, "failed": 0, "total": 16}}
    assert state.stat().st_mode & 0o777 == 0o600


@pytest.mark.parametrize("alerts", [
    [],
    [{"status": {"state": "suppressed"}, "updatedAt": "2026-12-30T12:00:00Z"}],
    [{"status": {"state": "active", "silencedBy": ["silence-id"]}, "updatedAt": "2026-12-30T12:00:00Z"}],
    [{"status": {"state": "active", "inhibitedBy": ["inhibit-id"]}, "updatedAt": "2026-12-30T12:00:00Z"}],
    [{"status": {"state": "active"}, "updatedAt": "2026-12-30T11:54:59Z"}],
    [{"status": {"state": "active"}, "updatedAt": "2026-12-30T12:01:01Z"}],
    [{"status": {"state": "active"}, "updatedAt": "unknown"}],
])
def test_watchdog_faults_never_send_alerts_signal(tmp_path, alerts):
    code, server, _ = setup(tmp_path, server=StandIn(watchdog=alerts))
    assert code == 0
    assert [body for _, body in server.posts] == ["k3dm_hub_alive 1\n"]


@pytest.mark.parametrize("metrics", [
    "not prometheus metrics\n",
    'alertmanager_notification_requests_total{integration="email"} 1\n',
    'alertmanager_notification_requests_total{integration="email"} 2.5\n'
    'alertmanager_notification_requests_failed_total{integration="email"} 0\n',
    'alertmanager_notification_requests_total{integration="email"} 1\n'
    'alertmanager_notification_requests_failed_total{integration="email"} 2\n',
])
def test_invalid_counter_answers_never_send_alerts_signal(tmp_path, metrics):
    code, server, _ = setup(tmp_path, server=StandIn(metrics=metrics))
    assert code == 0
    assert [body for _, body in server.posts] == ["k3dm_hub_alive 1\n"]


def test_refusal_blocks_until_a_later_attempt_succeeds(tmp_path):
    state = tmp_path / "state.json"
    role = tmp_path / "role"
    role.write_text("hub\n")
    baseline = ('alertmanager_notification_requests_total{integration="email"} 10\n'
                'alertmanager_notification_requests_failed_total{integration="email"} 0\n')
    first = StandIn(metrics=baseline)
    heartbeat.run(role_path=role, state_path=state, now=1798632000, opener=first,
                  alertmanager_url="http://127.0.0.1:19093", pushgateway_url="http://127.0.0.1:9091")
    refused = StandIn(metrics=('alertmanager_notification_requests_total{integration="email"} 11\n'
                               'alertmanager_notification_requests_failed_total{integration="email"} 1\n'))
    heartbeat.run(role_path=role, state_path=state, now=1798632000, opener=refused,
                  alertmanager_url="http://127.0.0.1:19093", pushgateway_url="http://127.0.0.1:9091")
    assert [body for _, body in refused.posts] == ["k3dm_hub_alive 1\n"]
    recovered = StandIn(metrics=('alertmanager_notification_requests_total{integration="email"} 12\n'
                                 'alertmanager_notification_requests_failed_total{integration="email"} 1\n'))
    heartbeat.run(role_path=role, state_path=state, now=1798632000, opener=recovered,
                  alertmanager_url="http://127.0.0.1:19093", pushgateway_url="http://127.0.0.1:9091")
    assert [body for _, body in recovered.posts] == ["k3dm_hub_alerts_work 1\n", "k3dm_hub_alive 1\n"]


def test_counter_restart_and_first_observation_are_not_blocked(tmp_path):
    role = tmp_path / "role"
    role.write_text("hub\n")
    state = tmp_path / "state.json"
    state.write_text(json.dumps({"email": {"total": 20, "failed": 4, "blocked": True}}))
    server = StandIn(metrics=('alertmanager_notification_requests_total{integration="email"} 2\n'
                              'alertmanager_notification_requests_failed_total{integration="email"} 0\n'))
    heartbeat.run(role_path=role, state_path=state, now=1798632000, opener=server,
                  alertmanager_url="http://127.0.0.1:19093", pushgateway_url="http://127.0.0.1:9091")
    assert [body for _, body in server.posts] == ["k3dm_hub_alerts_work 1\n", "k3dm_hub_alive 1\n"]


def test_non_hub_refuses_to_send_even_with_local_hub_override(tmp_path, monkeypatch):
    role = tmp_path / "role"
    role.write_text("worker\n")
    server = StandIn()
    monkeypatch.setenv("K3DM_ALLOW_LOCAL_HUB", "1")
    code = heartbeat.run(role_path=role, state_path=tmp_path / "state.json", opener=server)
    assert code == 1
    assert server.posts == [] and server.gets == []


def test_alertmanager_error_still_sends_alive_and_alive_failure_returns_one(tmp_path):
    code, server, _ = setup(tmp_path, server=StandIn(fail_get=True))
    assert code == 0 and [body for _, body in server.posts] == ["k3dm_hub_alive 1\n"]
    code, server, _ = setup(tmp_path, server=StandIn(fail_alive=True))
    assert code == 1 and [body for _, body in server.posts] == ["k3dm_hub_alerts_work 1\n", "k3dm_hub_alive 1\n"]


def test_unknown_alertmanager_answer_is_not_forwarded(tmp_path):
    server = StandIn()
    server.unknown_alertmanager_answer = True
    code, server, _ = setup(tmp_path, server=server)
    assert code == 0
    assert [body for _, body in server.posts] == ["k3dm_hub_alive 1\n"]


# The form of the answers of Alertmanager 0.27.0, read on the hub on 2026-12-30T17:07Z (names of the receivers left out).
def real_form(**changed):
    stamp = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"
    alert = {"annotations": {"summary": "TEXT-OF-AN-ALERT"}, "endsAt": stamp, "fingerprint": "f", "receivers": [{"name": "null"}], "startsAt": stamp,
             "status": {"inhibitedBy": [], "silencedBy": [], "state": "active"}, "updatedAt": stamp, "generatorURL": "http://example.invalid/graph",
             "labels": {"alertname": "Watchdog", "severity": "none", "odd": "x\"} 1\nk3dm_hub_alerts_work 9"}}
    return [{**alert, **changed}]


COUNTERS = "".join(f'# TYPE alertmanager_notification_requests_{kind} counter\n'
                   f'alertmanager_notification_requests_{kind}{{integration="email"}} {email}\nalertmanager_notification_requests_{kind}{{integration="webhook"}} 0\n'
                   for kind, email in (("total", "1.234567e+06"), ("failed_total", "0")))


class Servers:
    """Alertmanager, the receiver and a trap, each on a port of its own."""

    def __init__(self):
        self.seen, self.watchdog, self.move = [], real_form(), False
        self.ports, self.running = {}, []
        for name in ("alertmanager", "receiver", "trap"):
            server = ThreadingHTTPServer(("127.0.0.1", 0), self.handler(name))
            threading.Thread(target=server.serve_forever, kwargs={"poll_interval": 0.02}, daemon=True).start()
            self.ports[name] = f"http://127.0.0.1:{server.server_port}"
            self.running.append(server)

    def handler(self, name):
        outer = self

        class Handler(BaseHTTPRequestHandler):
            def answer(self):
                body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
                outer.seen.append((name, self.command, self.path, body))
                if name == "alertmanager" and outer.move:
                    self.send_response(302)
                    self.send_header("Location", outer.ports["trap"] + self.path)
                    self.send_header("Content-Length", "0")
                    self.end_headers()
                    return
                text = COUNTERS if self.path == "/metrics" else json.dumps(outer.watchdog)
                self.send_response(200)
                self.send_header("Content-Length", str(len(text.encode())))
                self.end_headers()
                self.wfile.write(text.encode())

            do_GET = do_POST = do_CONNECT = answer

            def log_message(self, *_args):
                pass
        return Handler

    def sent(self):
        return [(path, body) for name, method, path, body in self.seen if name == "receiver"]


@pytest.fixture
def servers():
    made = Servers()
    yield made
    for server in made.running:
        server.shutdown()
        server.server_close()


BOTH = [("/metrics/job/k3dm-hub-alerts", b"k3dm_hub_alerts_work 1\n"), ("/metrics/job/k3dm-hub-alive", b"k3dm_hub_alive 1\n")]


def go(servers, tmp_path, role="hub\n"):
    (tmp_path / "role").write_text(role)
    log = io.StringIO()
    code = heartbeat.run(alertmanager_url=servers.ports["alertmanager"], pushgateway_url=servers.ports["receiver"],
                         role_path=tmp_path / "role", state_path=tmp_path / "state/state.json", log=log)
    return code, log.getvalue()


def test_over_a_real_connection_nothing_of_alertmanager_is_sent_and_no_proxy_is_used(servers, tmp_path, monkeypatch):
    for name in ("http_proxy", "HTTP_PROXY", "https_proxy", "ALL_PROXY", "all_proxy", "K3DM_ALERTMANAGER_URL", "K3DM_PUSHGATEWAY_URL", "ALERTMANAGER_URL", "PUSHGATEWAY_URL"):
        monkeypatch.setenv(name, servers.ports["trap"])
    monkeypatch.delenv("no_proxy", raising=False)
    monkeypatch.delenv("NO_PROXY", raising=False)
    import urllib.request
    urllib.request.build_opener().open(servers.ports["receiver"] + "/control", timeout=5).read()
    assert servers.seen.pop()[0] == "trap", "control: without our own opener the proxy is used"
    assert go(servers, tmp_path) == (0, "")
    assert servers.sent() == BOTH and not [x for x in servers.seen if x[0] == "trap"]


def test_a_redirect_is_not_followed(servers, tmp_path):
    servers.move = True
    code, log = go(servers, tmp_path)
    assert code == 0 and servers.sent() == BOTH[1:] and not [x for x in servers.seen if x[0] == "trap"]
    assert log == "k3dm-hub-heartbeat: notification counters unavailable (HTTPError)\n"


@pytest.mark.parametrize("role", ["", "worker\n", "HUB\n", "hub2\n", "not hub\n", "hub\nhub\n"])
def test_every_other_role_sends_nothing(servers, tmp_path, monkeypatch, role):
    monkeypatch.setenv("K3DM_ALLOW_LOCAL_HUB", "1")
    assert go(servers, tmp_path, role)[0] == 1 and servers.seen == []
    assert go(servers, tmp_path)[0] == 0 and servers.sent() == BOTH


def test_a_time_without_a_zone_is_refused(servers, tmp_path):
    servers.watchdog = real_form(updatedAt=time.strftime("%Y-%m-%dT%H:%M:%S"))
    assert go(servers, tmp_path)[0] == 0 and servers.sent() == BOTH[1:]


def test_a_new_integration_does_not_forget_a_refusal():
    old = {"email": {"total": 5, "failed": 2, "blocked": True}}
    now = {"email": {"total": 5, "failed": 2}, "slack": {"total": 0, "failed": 0}}
    current, blocked = heartbeat._blocked_state(now, old)
    assert blocked and current["email"]["blocked"] and not current["slack"]["blocked"]


@pytest.mark.parametrize("words", [["http://127.0.0.1:1"], ["--help"]])
def test_the_program_takes_no_words_and_needs_the_role(tmp_path, words):
    env = {"HOME": str(tmp_path), "XDG_CONFIG_HOME": str(tmp_path / "config"), "PATH": os.environ["PATH"], "K3DM_ALLOW_LOCAL_HUB": "1"}
    program = [sys.executable, str(ROOT / "bin/k3dm-hub-heartbeat")]
    assert not (tmp_path / "config").exists(), "without a role the program can reach nothing"
    assert subprocess.run([*program, *words], env=env, capture_output=True).returncode == 2
    done = subprocess.run(program, env=env, capture_output=True, text=True)
    assert done.returncode == 1 and "machine role is not hub" in done.stderr


def test_wrapper_uses_fixed_addresses_and_rejects_arguments():
    wrapper = (ROOT / "bin/k3dm-hub-heartbeat").read_text()
    assert "run()" in wrapper
    assert "sys.argv" in wrapper
    assert "http_proxy" not in wrapper and "ALL_PROXY" not in wrapper
    module = (ROOT / "scripts/lib/hub_heartbeat.py").read_text()
    assert '"http://127.0.0.1:19093"' in module and '"http://127.0.0.1:9091"' in module
    assert "os.environ.get(\"K3DM" not in module
    opener = heartbeat._opener()
    assert any(isinstance(handler, heartbeat._NoRedirect) for handler in opener.handlers)
    assert "urllib.request.ProxyHandler({})" in module
    assert "sudo" not in module and "kubectl" not in module and "launchctl" not in module

