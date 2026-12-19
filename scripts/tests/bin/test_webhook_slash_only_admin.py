"""Admin level Slack message commands are refused before dispatch."""

import ast
import collections
import importlib.util
import io
import json
import os
import shutil
import sys
from importlib.machinery import SourceFileLoader
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

from webhook import policy  # noqa: E402

spec = importlib.util.spec_from_file_location(
    "k3dm_webhook_slash_only_admin", ROOT / "bin" / "k3dm-webhook",
    loader=SourceFileLoader("k3dm_webhook_slash_only_admin", str(ROOT / "bin" / "k3dm-webhook")),
)
wh = importlib.util.module_from_spec(spec)
spec.loader.exec_module(wh)

CHANNEL = "C1"
USER = "U1"
ADMIN = "U-TEST-ADMIN"
NBSP = chr(0xA0)
PROV_A = "A-TESTAPP1"
PROV_M = "M-TESTMSG1"
SHORT_COMMANDS = {"up", "down", "resume"}


@pytest.fixture
def rig(monkeypatch, tmp_path):
    scratch_home = tmp_path / "home"
    scratch_home.mkdir()
    monkeypatch.setenv("HOME", str(scratch_home))
    assert Path(os.environ["HOME"]) == scratch_home
    jobs = tmp_path / "jobs"
    jobs.mkdir(mode=0o700)
    job = jobs / "job"
    job.mkdir()
    audit_dir = tmp_path / "audit"
    monkeypatch.setattr(wh, "JOB_DIR", jobs)
    monkeypatch.setattr(policy, "AUDIT_DIR", audit_dir)
    assert wh.JOB_DIR == jobs and str(policy.AUDIT_DIR).startswith(str(tmp_path))

    notices = []
    calls = []
    started = []

    def notify(job_id, message):
        channel_path = jobs / job_id / "channel_id"
        channel_at_notify = channel_path.read_text() if channel_path.is_file() else None
        notices.append((job_id, message, channel_at_notify))

    real_handler = wh._handle_thread_command

    def handler_spy(*args, **kwargs):
        calls.append((args, kwargs))
        return real_handler(*args, **kwargs)

    class Thread:
        def __init__(self, *, target, args=(), kwargs=None, daemon=None):
            started.append((target, args, kwargs or {}))

        def start(self):
            return None

    monkeypatch.setattr(wh, "_notify_job", notify)
    monkeypatch.setattr(wh, "_handle_thread_command", handler_spy)
    monkeypatch.setattr(wh.threading, "Thread", Thread)
    monkeypatch.setattr(wh, "_verify_slack_signature", lambda *args: True)
    monkeypatch.setattr(wh, "_rate_limited", lambda _bucket: False)
    monkeypatch.setattr(wh, "_slack_user_is_allowlisted", lambda _user: True)
    monkeypatch.setattr(wh, "_slack_user_role", lambda _user: "admin")
    monkeypatch.setattr(wh, "_find_job_by_thread_ts", lambda _ts, channel_id="": "job")
    monkeypatch.setattr(wh, "_running_cluster_job", lambda: None)
    monkeypatch.setattr(wh, "_active_tier2_job", lambda: None)
    monkeypatch.setattr(wh, "_sandbox_lock_dir", lambda: tmp_path / "no-sandbox-lock")
    return {"jobs": jobs, "job": job, "audit_dir": audit_dir,
            "notices": notices, "calls": calls, "started": started,
            "tmp": tmp_path, "mp": monkeypatch}


def _audit_lines(rig):
    path = rig["audit_dir"] / "remote-operator.jsonl"
    if not path.exists():
        return []
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()]


def _reset_case(rig):
    rig["notices"].clear()
    rig["calls"].clear()
    rig["started"].clear()
    for child in rig["jobs"].iterdir():
        if child.is_dir():
            shutil.rmtree(child)
    (rig["jobs"] / "job").mkdir()
    path = rig["audit_dir"] / "remote-operator.jsonl"
    if path.exists():
        path.unlink()


def _message_event(rig, text, *, mode="top", extra=None, event_id="Ev-slash-only", channel=CHANNEL):
    event = {"type": "message", "subtype": "", "user": USER, "channel": channel,
             "ts": "1700000000.000002", "text": text}
    if mode in ("thread", "orphan"):
        event["thread_ts"] = "1700000000.000001"
    event.update(extra or {})
    body = json.dumps({"type": "event_callback", "event_id": event_id, "event": event}).encode()
    response = {}
    request = type("FakeHandler", (), {
        "path": "/slack/events",
        "headers": {"Content-Length": str(len(body)), "X-Slack-Request-Timestamp": "1700000000",
                    "X-Slack-Signature": "v0=test"},
        "rfile": io.BytesIO(body),
        "wfile": io.BytesIO(),
        "send_response": lambda self, code: response.update(code=code),
        "send_header": lambda self, key, value: None,
        "end_headers": lambda self: None,
        "_json": lambda self, code, payload: response.update(code=code, response=payload),
    })()
    rig["mp"].setattr(wh, "_seen_event_ids", collections.OrderedDict())
    if mode == "thread":
        rig["mp"].setattr(wh, "_find_job_by_thread_ts", lambda _ts, channel_id="": "job")
    else:
        rig["mp"].setattr(wh, "_find_job_by_thread_ts", lambda _ts, channel_id="": None)
    wh._Handler.do_POST(request)
    assert response == {"code": 200, "response": {"ok": True}}
    # Match the lifecycle rig: capture worker threads during do_POST, then run them synchronously.
    for target, args, kwargs in list(rig["started"]):
        if target in (wh._run_thread_command_guarded, wh._handle_thread_command):
            target(*args, **kwargs)
    return response


def _job_dirs(rig):
    return sorted(path.name for path in rig["jobs"].iterdir() if path.is_dir())


def _assert_admin_refusal(rig, command, mode, message):
    _reset_case(rig)
    before = _job_dirs(rig)
    _message_event(rig, message, mode=mode, event_id=f"Ev-{mode}-{command}-{message}")
    lines = _audit_lines(rig)
    assert rig["calls"] == []
    assert len(rig["notices"]) == len(lines) == 1
    assert lines[0]["decision"] == "denied" and lines[0]["reason"] == "slash-only"
    assert lines[0]["action"] == f"thread-{command}"
    assert lines[0]["slack_user_id"] == USER and lines[0]["channel_id"] == CHANNEL
    assert all(("slash commands do not work in threads" in notice[1]) for notice in rig["notices"])
    after = _job_dirs(rig)
    expected = set(before)
    if mode in ("top", "orphan"):
        expected.add(next(name for name in after if name != "job"))
    assert set(after) == expected
    assert not any((rig["jobs"] / name / "action").exists() for name in after)


def test_every_admin_command_is_refused_from_a_message(rig, monkeypatch):
    admin_commands = [name for name, role in wh._THREAD_COMMAND_MIN_ROLE.items() if role == "admin"]
    for command in admin_commands:
        for with_slash in (False, True):
            message = ("/" if with_slash else "") + command
            for mode in ("top", "thread", "orphan"):
                should_refuse = command not in SHORT_COMMANDS or (with_slash and mode == "thread")
                if should_refuse:
                    _assert_admin_refusal(rig, command, mode, message)
                else:
                    _reset_case(rig)
                    _message_event(rig, message, mode=mode)
                    assert rig["notices"] == _audit_lines(rig) == []
                    assert not any((rig["jobs"] / name / "action").exists() for name in _job_dirs(rig))
                    assert len(rig["calls"]) <= 1

    _reset_case(rig)
    monkeypatch.setitem(wh._THREAD_COMMAND_MIN_ROLE, "future-admin-cmd", "admin")
    _assert_admin_refusal(rig, "future-admin-cmd", "thread", "/future-admin-cmd")
    assert _audit_lines(rig)[0]["action"] == "thread-future-admin-cmd"

    _reset_case(rig)
    notifications = []
    monkeypatch.setattr(wh, "_notify_job", lambda job_id, message: notifications.append(
        (job_id, message, (rig["jobs"] / job_id / "channel_id").read_text())))
    (rig["job"] / "channel_id").unlink(missing_ok=True)
    _message_event(rig, "/cluster-down", mode="thread", channel=CHANNEL)
    assert len(notifications) == 1 and notifications[0][2] == CHANNEL
    assert (rig["job"] / "channel_id").read_text() == CHANNEL


@pytest.mark.parametrize(("case_id", "text", "mode", "extra", "refused"), [
    ("bot_id-filtered", "/cluster-down aws", "thread", {"bot_id": "B1"}, False),
    ("app_id", "/cluster-down aws", "thread", {"app_id": PROV_A}, True),
    ("client_msg_id", "/cluster-down aws", "thread", {"client_msg_id": PROV_M}, True),
    ("all-provenance-absent", "/cluster-down aws", "thread", {}, True),
    ("thread-broadcast", "/cluster-down aws", "thread", {"subtype": "thread_broadcast"}, True),
    ("leading-space", " /cluster-down aws", "thread", {}, True),
    ("leading-nbsp", NBSP + "/cluster-down aws", "thread", {}, True),
    ("slash-alias-spaced-args", " /down aws", "thread", {}, True),
    ("slash-alias-nbsp", NBSP + "/down aws", "thread", {}, True),
    ("space-after-slash", "/ cluster-down aws", "thread", {}, True),
    ("capitals", "/CLUSTER-DOWN aws", "thread", {}, True),
    ("multiline", "/cluster-down aws\nMARKER", "thread", {}, True),
])
def test_shape_of_the_message_does_not_matter(rig, case_id, text, mode, extra, refused):
    _reset_case(rig)
    _message_event(rig, text, mode=mode, extra=extra, event_id=f"Ev-{case_id}")
    assert rig["calls"] == [], case_id
    assert not any((rig["jobs"] / name / "action").exists() for name in _job_dirs(rig)), case_id
    lines = _audit_lines(rig)
    if refused:
        assert len(rig["notices"]) == len(lines) == 1, case_id
        expected_action = "thread-down" if case_id.startswith("slash-alias") else "thread-cluster-down"
        assert lines[0]["reason"] == "slash-only" and lines[0]["action"] == expected_action, case_id
    else:
        assert rig["notices"] == lines == [], case_id


@pytest.mark.parametrize("command", ["status", "cluster-status", "cluster-refresh hostinger", "kill deadbeef", "ask", "claude"])
def test_other_commands_still_run_from_a_message(rig, command):
    _reset_case(rig)
    _message_event(rig, command, mode="thread")
    assert len(rig["calls"]) == 1
    assert rig["calls"][0][0][1] == command


def test_reply_names_the_slash_command_and_nothing_else(rig):
    _reset_case(rig)
    _message_event(rig, "/down aws DO_NOT_ECHO", mode="thread")
    assert rig["notices"][0][1] == "⛔ `down` does not run from a message. Type `/cluster-down` as a slash command in the channel (slash commands do not work in threads)."
    assert "DO_NOT_ECHO" not in rig["notices"][0][1]
    assert "DO_NOT_ECHO" not in json.dumps(_audit_lines(rig))


@pytest.mark.parametrize("text", ["/", "///", "/ "])
def test_slashes_only_are_ignored_by_events(rig, text):
    _reset_case(rig)
    _message_event(rig, text)
    assert rig["notices"] == _audit_lines(rig) == rig["calls"] == []
    assert _job_dirs(rig) == ["job"]


def test_every_admin_command_has_a_slash_form():
    worker = (ROOT / "workers" / "slack-relay" / "index.js").read_text()
    full = {"cluster-up", "cluster-down", "cluster-resume", "cleanup-stale-sandbox", "k3dm", "argocd-upgrade"}
    allowlist, roles = worker.split("const COMMAND_ROLES", maxsplit=1)
    assert all(f"'/{cmd}'" in allowlist for cmd in full)
    assert all(f"'/{cmd}': 'admin'" in roles for cmd in full)


def test_the_handler_has_one_caller_behind_the_gate():
    tree = ast.parse((ROOT / "bin" / "k3dm-webhook").read_text())
    loads = [node for node in ast.walk(tree) if isinstance(node, ast.Name)
             and node.id == "_handle_thread_command" and isinstance(node.ctx, ast.Load)]
    assert len(loads) == 1


def _post_api(rig, body, path):
    encoded = json.dumps(body).encode("utf-8")
    response = []
    request = object.__new__(wh._Handler)
    request.path = path
    request.headers = {"Content-Length": str(len(encoded))}
    request.rfile = io.BytesIO(encoded)
    request._auth = lambda: True
    request._token_role = "admin"
    request._json = lambda status, payload: response.append((status, payload))
    wh._Handler.do_POST(request)
    assert len(response) == 1
    return response[0]


def test_slash_route_still_runs_admin_commands(rig):
    _reset_case(rig)
    status, payload = _post_api(rig, {"action": "down", "provider": "aws"}, "/api/v1/cluster")
    assert status == 202
    cluster = next(item for item in rig["started"] if item[0] is wh._run_cluster)
    assert cluster[1][1:] == ("down", "aws")
    assert (rig["jobs"] / payload["job_id"] / "action").read_text() == "down"
    assert (rig["jobs"] / payload["job_id"] / "provider").read_text() == "aws"

    _reset_case(rig)
    status, payload = _post_api(rig, {"target": "e2e-runner-unlock", "args": {"RUNNER": "m2"},
                                      "confirm": True}, "/api/v1/make")
    assert status == 202
    make = next(item for item in rig["started"] if item[0] is wh._run_make_target)
    assert make[1][1][0] == "e2e-runner-unlock"
    assert make[1][1][1] == "RUNNER=m2"
    assert (rig["jobs"] / payload["job_id"] / "target").read_text() == "e2e-runner-unlock"
