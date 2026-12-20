"""Offline tests: Slack may not tear down or bring up Hostinger or the hub, and every attempt is audited."""

import collections
import importlib.util
import io
# agent-audit: allow assert-removed typed admin commands are now refused before the parser; parser checks moved to _handle, refusal checks added on _events
import _thread
import ast
import json
import os
import shutil
import stat
import subprocess
import sys
import threading
import types
from importlib.machinery import SourceFileLoader
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

from webhook import commands, config, lifecycle, policy  # noqa: E402

_WEBHOOK = ROOT / "bin" / "k3dm-webhook"
_spec = importlib.util.spec_from_file_location(
    "k3dm_webhook_slack_lifecycle_policy", _WEBHOOK,
    loader=SourceFileLoader("k3dm_webhook_slack_lifecycle_policy", str(_WEBHOOK)),
)
wh = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(wh)
_REAL_STALE_CLEANUP = wh._run_stale_sandbox_cleanup

ADMIN = "U-TEST-ADMIN"
READER = "U-TEST-READER"
CHAN = "C-TEST"
CANARY = "CANARY-lemon-42"
NBSP = chr(0xA0)
BOM = chr(0xFEFF)
PROV_A = "A-TESTAPP1"
PROV_B = "B-TESTBOT1"
PROV_M = "M-TESTMSG1"

DOWN_USAGE = "Name the cluster: `cluster-down <aws|gcp|az>`. Hostinger and the hub are torn down from the operator's laptop console only, never from Slack."
DOWN_HOSTINGER = "`cluster-down hostinger` is not available from Slack. Tear down Hostinger from the operator's laptop console: `make down CLUSTER_PROVIDER=k3s-hostinger`."
DOWN_HUB = "`cluster-down hub` is not available from Slack. Tear down the hub from the operator's laptop console: `make down CLUSTER_PROVIDER=k3d` (this deletes only the hub)."
DOWN_UNAVAILABLE = "`cluster-down` from Slack accepts exactly one of `aws`, `gcp`, `az`. Any other cluster is torn down from the operator's laptop console, not from Slack."
UP_USAGE = "Name the cluster: `cluster-up <aws|gcp|az>`. Hostinger is brought up from the operator's laptop console only, never from Slack."
PREVIEW_TEXT = "A dry-run word is not available from Slack: a preview of `up` still changes the cluster (`make up` goes on to the observability and platform-ops steps). Run any preview from the operator's laptop console."
UP_HOSTINGER = "`cluster-up hostinger` is not available from Slack. Bring up Hostinger from the operator's laptop console: `make up CLUSTER_PROVIDER=k3s-hostinger`."
API_TEXT = "provider is required: one of aws, gcp, az"

_WH_GUARDED = (
    "_run_cluster", "_posix_spawn_job", "_spawn_capture_text", "_run_stale_sandbox_cleanup",
    "_run_cluster_resume", "_run_cluster_refresh", "_run_make_target", "_run_upgrade_thread_job",
    "_run_cluster_diagnostics",
)
_LC_GUARDED = ("_posix_spawn_job", "_spawn_job", "_analyze_failure", "_push_metrics")


def _guard_targets():
    targets = [(wh, name) for name in _WH_GUARDED]
    targets += [(lifecycle, name) for name in _LC_GUARDED]
    targets += [(subprocess, "Popen"), (subprocess, "run"), (os, "posix_spawn")]
    return targets


@pytest.fixture(autouse=True)
def spawner_guard(monkeypatch, tmp_path):
    hits = []

    def make(label):
        def recorder(*args, **kwargs):
            hits.append(label)
            raise AssertionError("unstubbed spawner reached")
        recorder.guard_name = label
        return recorder

    for obj, name in _guard_targets():
        monkeypatch.setattr(obj, name, make(f"{obj.__name__}.{name}"))
    home = tmp_path / "home"
    home.mkdir()
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.delenv("SSH_AUTH_SOCK", raising=False)
    for obj, name in _guard_targets():
        assert getattr(getattr(obj, name), "guard_name") == f"{obj.__name__}.{name}"
    monkeypatch.setattr(policy, "AUDIT_DIR", tmp_path / "audit")
    assert str(policy.AUDIT_DIR).startswith(str(tmp_path))
    return hits


@pytest.fixture
def rig(spawner_guard, monkeypatch, tmp_path):
    jobs = tmp_path / "jobs"
    jobs.mkdir(mode=0o700)
    monkeypatch.setattr(wh, "JOB_DIR", jobs)
    monkeypatch.setattr(config, "JOB_DIR", jobs)
    monkeypatch.setattr(lifecycle, "JOB_DIR", jobs)
    monkeypatch.setattr(commands, "COMMAND_LEDGER", tmp_path / "commands.jsonl")
    assert wh.JOB_DIR == jobs and lifecycle.JOB_DIR == jobs
    assert str(commands.COMMAND_LEDGER).startswith(str(tmp_path))
    (jobs / "job").mkdir()
    started = []
    notices = []

    class Thread:
        def __init__(self, *, target, args=(), kwargs=None, daemon=None):
            started.append((target, args, kwargs or {}))

        def start(self):
            return None

    monkeypatch.setattr(wh.threading, "Thread", Thread)
    monkeypatch.setattr(wh, "_notify_job", lambda _job, text: notices.append(text))
    monkeypatch.setattr(wh, "_running_cluster_job", lambda: None)
    monkeypatch.setattr(wh, "_rate_limited", lambda _bucket: False)
    monkeypatch.setattr(wh, "_post_slack_bot", lambda *a, **k: None)
    monkeypatch.setattr(wh, "_active_tier2_job", lambda: None)
    monkeypatch.setattr(wh, "_sandbox_lock_dir", lambda: tmp_path / "no-sandbox-lock")
    return types.SimpleNamespace(started=started, notices=notices, jobs=jobs, tmp=tmp_path, mp=monkeypatch)


def _audit_lines():
    path = policy.AUDIT_DIR / "remote-operator.jsonl"
    if not path.exists():
        return []
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()]


def _handle(rig, text, role="admin", user=ADMIN):
    wh._handle_thread_command("job", text, role, CHAN, user_id=user)
    return list(rig.notices)


def _cluster_targets(rig):
    return [item for item in rig.started if item[0] is wh._run_cluster]


def _slack_request(event, event_id):
    body = json.dumps({"type": "event_callback", "event_id": event_id, "event": event}).encode()
    result = {}
    handler = type("FakeHandler", (), {
        "path": "/slack/events",
        "headers": {"Content-Length": str(len(body)), "X-Slack-Request-Timestamp": "1700000000",
                    "X-Slack-Signature": "v0=test"},
        "rfile": io.BytesIO(body),
        "wfile": io.BytesIO(),
        "send_response": lambda self, code: result.update(code=code),
        "send_header": lambda self, key, value: None,
        "end_headers": lambda self: None,
        "_json": lambda self, code, response: result.update(code=code, response=response),
    })()
    handler.result = result
    return handler


def _events(rig, text, *, mode="top", user=ADMIN, role="admin", allowlisted=True, event_id="Ev-test-1",
            extra=None):
    mp = rig.mp
    mp.setattr(wh, "_seen_event_ids", collections.OrderedDict())
    mp.setattr(wh, "_verify_slack_signature", lambda *args: True)
    mp.setattr(wh, "_slack_user_is_allowlisted", lambda _user: allowlisted)
    mp.setattr(wh, "_slack_user_role", lambda _user: role)
    mp.setattr(wh, "_find_job_by_thread_ts", lambda _ts, channel_id="": "job" if mode == "thread" else None)
    event = {"type": "message", "subtype": "", "user": user, "channel": CHAN,
             "ts": "1700000000.000002", "text": text}
    if mode in ("thread", "orphan"):
        event["thread_ts"] = "1700000000.000001"
    event.update(extra or {})
    request = _slack_request(event, event_id)
    wh._Handler.do_POST(request)
    assert request.result["code"] == 200
    guarded = [item for item in rig.started if item[0] is wh._run_thread_command_guarded]
    for target, args, kwargs in guarded:
        target(*args, **kwargs)
    return list(rig.notices)


def _api(rig, body, role="admin", path="/api/v1/cluster", headers=None):
    encoded = json.dumps(body).encode("utf-8")
    handler = object.__new__(wh._Handler)
    handler.path = path
    handler.headers = {"Content-Length": str(len(encoded)), **(headers or {})}
    handler.rfile = io.BytesIO(encoded)
    responses = []
    handler._auth = lambda: True
    handler._token_role = role
    handler._json = lambda status, payload: responses.append((status, payload))
    handler.do_POST()
    assert len(responses) == 1
    return responses[0]


def _listing(rig):
    return sorted(p.name for p in rig.jobs.iterdir())


def _lifecycle_jobs(rig):
    return sorted(p.parent.name for p in rig.jobs.glob("*/action"))


def _line_summary(lines):
    return [(line["action"], line["decision"], line["reason"], line["provider"]) for line in lines]


def test_spawner_guard_is_installed(spawner_guard):
    for obj, name in _guard_targets():
        recorder = getattr(obj, name)
        assert recorder.guard_name == f"{obj.__name__}.{name}"
        with pytest.raises(AssertionError, match="unstubbed spawner reached"):
            recorder()
    assert len(spawner_guard) == len(_guard_targets())
    assert os.environ["HOME"].startswith(str(policy.AUDIT_DIR.parent))
    assert "SSH_AUTH_SOCK" not in os.environ


def test_events_top_level_slash_cluster_down_hostinger_is_refused(rig, spawner_guard):
    before = _listing(rig)
    notices = _events(rig, "/cluster-down hostinger")
    assert notices == ["⛔ `cluster-down` does not run from a message. Type `/cluster-down` as a slash command in the channel (slash commands do not work in threads)."]
    assert _cluster_targets(rig) == []
    created = [name for name in _listing(rig) if name not in before]
    assert len(created) == 1
    assert (rig.jobs / created[0] / "status").read_text().strip() == "thread-anchor"
    assert _lifecycle_jobs(rig) == []
    line = _audit_lines()[0]
    assert line["source_id"] == "Ev-test-1"
    assert line["provenance"] == {"has_bot_id": False, "has_app_id": False, "has_client_msg_id": False,
                                  "has_bot_profile": False, "subtype": ""}
    assert spawner_guard == []


@pytest.mark.parametrize("mode", ["thread", "orphan"])
def test_events_thread_replies_for_cluster_down_hostinger_are_refused(rig, mode):
    notices = _events(rig, "cluster-down hostinger", mode=mode)
    assert notices == ["⛔ `cluster-down` does not run from a message. Type `/cluster-down` as a slash command in the channel (slash commands do not work in threads)."]
    assert _cluster_targets(rig) == []
    assert _lifecycle_jobs(rig) == []


def test_handler_cluster_down_hostinger_is_refused(rig):
    assert _handle(rig, "cluster-down hostinger") == [DOWN_HOSTINGER]
    assert _cluster_targets(rig) == [] and _lifecycle_jobs(rig) == []


def test_events_slash_down_alias_under_a_job_is_refused(rig):
    notices = _events(rig, "/down hostinger", mode="thread")
    assert notices == ["⛔ `down` does not run from a message. Type `/cluster-down` as a slash command in the channel (slash commands do not work in threads)."]
    assert _cluster_targets(rig) == []


def test_events_bare_down_alias_is_ignored(rig):
    assert _handle(rig, "down hostinger") == []
    assert rig.started == []
    notices = _events(rig, "down hostinger")
    assert notices == [] and rig.started == []
    assert _audit_lines() == []


@pytest.mark.parametrize("text", [
    "cluster-down aws hostinger", "cluster-down hostinger aws dry-run", "cluster-down hub gcp",
    "CLUSTER-DOWN HOSTINGER", "cluster-down   hostinger",
])
def test_events_cluster_down_mixed_tokens_with_a_console_word_are_refused(rig, text):
    notices = _handle(rig, text)
    assert len(notices) == 1 and notices[0] in (DOWN_HOSTINGER, DOWN_HUB)
    assert _cluster_targets(rig) == [] and _lifecycle_jobs(rig) == []


@pytest.mark.parametrize("text", [
    "cluster-down aws gcp", "cluster-down aws aws", "cluster-down aws trust-vault-ca",
    f"cluster-down aws {CANARY}", f"cluster-down {CANARY}", "cluster-down k3s-oci", "cluster-down k3s-aws",
    "cluster-down azure", "cluster-down aws" + NBSP + "hostinger", "cluster-down aws" + BOM + "hostinger",
    "cluster-down aws\x85hub", "cluster-down aws\x1fhostinger",
])
def test_events_cluster_down_with_other_words_gets_the_unavailable_text(rig, text):
    assert _handle(rig, text) == [DOWN_UNAVAILABLE]
    assert _cluster_targets(rig) == [] and _lifecycle_jobs(rig) == []


@pytest.mark.parametrize(("text", "expected"), [
    ("cluster-down hub", DOWN_HUB), ("cluster-down k3d", DOWN_HUB),
    ("cluster-down k3s-hostinger", DOWN_HOSTINGER),
    ("cluster-down", DOWN_USAGE), ("cluster-down dry-run", PREVIEW_TEXT),
])
def test_events_cluster_down_hub_k3d_and_usage(rig, text, expected):
    assert _handle(rig, text) == [expected]
    assert _cluster_targets(rig) == []


@pytest.mark.parametrize(("text", "provider"), [
    ("cluster-down gcp", "gcp"), ("/down az", "az"), ("CLUSTER-DOWN AWS", "aws"),
])
def test_events_cluster_down_acg_providers_still_queue_their_own_provider(rig, text, provider):
    notices = _handle(rig, text)
    targets = _cluster_targets(rig)
    assert len(targets) == 1
    _target, args, kwargs = targets[0]
    assert args[1:] == ("down", provider)
    assert kwargs == {}
    assert len(notices) == 1
    assert "ACG lab sandbox (Hostinger and the hub are not affected) — queued" in notices[0]
    assert "lab sandbox only" not in notices[0]


@pytest.mark.parametrize("text", [
    "cluster-up hostinger", "/up hostinger", "cluster-up aws hostinger", "cluster-up k3s-hostinger",
    "cluster-up hostinger --trust-vault-ca", "cluster-up hostinger dry-run",
])
def test_events_cluster_up_hostinger_is_refused(rig, text):
    assert _handle(rig, text) == [UP_HOSTINGER]
    assert _cluster_targets(rig) == [] and _lifecycle_jobs(rig) == []


@pytest.mark.parametrize("text", [
    "cluster-up", "cluster-up aws dry_run", "cluster-up aws gcp", "cluster-up hub",
    "cluster-up aws --trust-vault-ca", "cluster-up k3s-oci",
    f"cluster-up aws {CANARY}", "cluster-up azure", "cluster-up aws" + NBSP + "hostinger", "cluster-up aws" + BOM + "hostinger",
    "cluster-up aws\x85hub", "cluster-up aws\x1fhostinger",
])
def test_events_cluster_up_with_anything_but_one_cluster_gets_the_usage_text(rig, text):
    assert _handle(rig, text) == [UP_USAGE]
    assert _cluster_targets(rig) == [] and _lifecycle_jobs(rig) == []
    lines = _audit_lines()
    assert _line_summary(lines) == [("cluster-up", "denied", "usage", "")]


def test_events_cluster_up_acg_and_trust_only_still_queue(rig):
    notices = _handle(rig, "cluster-up aws")
    assert [t[1][1:] for t in _cluster_targets(rig)] == [("up", "aws")]
    assert _cluster_targets(rig)[0][2] == {"trust_vault_ca": False}
    assert "ACG lab sandbox (aws)" in notices[-1] and "lab sandbox only" not in notices[-1]
    rig.started.clear()
    notices = _handle(rig, "cluster-up --trust-vault-ca")
    targets = _cluster_targets(rig)
    assert len(targets) == 1 and targets[0][2]["trust_vault_ca"] is True
    assert targets[0][1][1:] == ("up", "trust-vault-ca")
    assert "Vault CA trust on the hub Mac only" in notices[-1]
    assert all("hostinger" not in notice.lower() and "lab sandbox only" not in notice for notice in notices)
    assert (rig.jobs / targets[0][1][0] / "provider").read_text() == "trust-vault-ca"
    assert all("hostinger" not in p.read_text() for p in rig.jobs.glob("*/provider"))


def test_events_role_refusal_precedes_the_console_refusal(rig):
    notices = _handle(rig, "cluster-down hostinger", role="reader", user=READER)
    assert len(notices) == 1 and "requires role" in notices[0]
    assert DOWN_HOSTINGER not in notices


API_BAD_PROVIDERS = [
    "hostinger", "k3s-hostinger", "hub", "k3d", "", None, "k3s-oci", CANARY, "aws hostinger",
    "AWS", " aws", "aws ", "aws" + NBSP, "aws dry-run", "dry-run", 5, ["aws"], {"a": "aws"}, "k3s-aws", "azure",
]


def test_api_cluster_down_outside_the_set_returns_400_without_a_job(rig):
    for provider in API_BAD_PROVIDERS:
        for trust in (False, True):
            body = {"action": "down", "trust_vault_ca": trust}
            if provider is not None:
                body["provider"] = provider
            before, before_lines = _listing(rig), len(_audit_lines())
            status, payload = _api(rig, body)
            assert status == 400, (provider, trust, payload)
            assert _listing(rig) == before
            assert CANARY not in payload["error"]
            assert len(_audit_lines()) == before_lines + 1
            assert _audit_lines()[-1]["decision"] == "denied", (provider, trust)
    assert rig.started == []


@pytest.mark.parametrize(("provider", "text", "reason"), [
    ("hostinger", DOWN_HOSTINGER, "console-only"), ("k3s-hostinger", DOWN_HOSTINGER, "console-only"),
    ("hub", DOWN_HUB, "console-only"), ("k3d", DOWN_HUB, "console-only"),
    ("AWS", API_TEXT, "invalid-request"), (None, API_TEXT, "invalid-request"), ("aws gcp", API_TEXT, "invalid-request"),
])
def test_api_cluster_down_refusal_text_and_reason(rig, provider, text, reason):
    status, payload = _api(rig, {"action": "down", "provider": provider})
    assert (status, payload["error"]) == (400, text)
    assert _audit_lines()[-1]["reason"] == reason


def test_api_cluster_down_hostinger_by_trust_action_is_refused(rig):
    status, payload = _api(rig, {"action": "down", "provider": "hostinger", "trust_vault_ca": True})
    assert status == 400 and payload["error"] == DOWN_HOSTINGER
    assert rig.started == []


def test_api_cluster_down_with_trust_vault_ca_is_refused_whatever_the_provider(rig):
    for provider in ("aws", "gcp", "az"):
        status, payload = _api(rig, {"action": "down", "provider": provider, "trust_vault_ca": True})
        assert status == 400 and "trust_vault_ca" in payload["error"]
        line = _audit_lines()[-1]
        assert line["action"] == "cluster-down" and line["request_action"] == "down"
        assert (line["decision"], line["reason"]) == ("denied", "invalid-request")
    assert rig.started == [] and _lifecycle_jobs(rig) == []
    for provider in ("AWS", "aws dry-run"):
        assert _api(rig, {"action": "down", "provider": provider, "trust_vault_ca": True}) == (400, {"error": API_TEXT})
    status, _payload = _api(rig, {"action": "down", "provider": "aws", "trust_vault_ca": False})
    assert status == 202


def test_api_cluster_down_cloud_runner_outside_aws_is_403(rig):
    before = _listing(rig)
    status, _payload = _api(rig, {"action": "down", "provider": "hostinger"}, role="cloud-runner")
    assert status == 403
    assert _listing(rig) == before and rig.started == []


@pytest.mark.parametrize("provider", ["aws", "gcp", "az"])
def test_api_cluster_down_acg_providers_still_queue(rig, provider):
    status, payload = _api(rig, {"action": "down", "provider": provider})
    assert status == 202, payload
    targets = _cluster_targets(rig)
    assert len(targets) == 1
    assert targets[0][1][1:] == ("down", provider)
    assert "kwargs" not in targets[0][2] and targets[0][2] == {}
    rig.started.clear()
    status, _ = _api(rig, {"action": "down", "provider": "aws"}, role="cloud-runner")
    assert status == 202


@pytest.mark.parametrize("body", [
    {"action": "up", "provider": "hostinger"},
    {"action": "up", "provider": "hostinger", "trust_vault_ca": True},
    {"action": "trust-vault-ca", "provider": "hostinger"},
    {"action": "up", "provider": "k3s-hostinger"},
])
def test_api_cluster_up_hostinger_is_refused(rig, body):
    before = _listing(rig)
    status, payload = _api(rig, body)
    assert status == 400 and payload["error"] == UP_HOSTINGER
    assert _listing(rig) == before and rig.started == []


@pytest.mark.parametrize("provider", ["AWS", " aws", "aws ", "hub", "azure", 5, ["aws"], "aws dry-run", "", None])
def test_api_cluster_up_takes_exact_providers_only(rig, provider):
    body = {"action": "up"} if provider is None else {"action": "up", "provider": provider}
    status, payload = _api(rig, body)
    assert (status, payload["error"]) == (400, API_TEXT)
    assert rig.started == [] and _lifecycle_jobs(rig) == []
    assert _audit_lines()[-1]["reason"] == "invalid-request"


def test_api_cluster_up_acg_and_trust_only_are_accepted(rig):
    for body in ({"action": "up", "provider": "aws"}, {"action": "trust-vault-ca"},
                 {"action": "up", "trust_vault_ca": True}):
        rig.started.clear()
        status, payload = _api(rig, body)
        assert status == 202, (body, payload)
        assert len(_cluster_targets(rig)) == 1
    started = _cluster_targets(rig)[0]
    assert started[1][1:] == ("up", "trust-vault-ca") and started[2] == {"trust_vault_ca": True}
    assert all("hostinger" not in p.read_text() for p in rig.jobs.glob("*/provider"))


def test_api_dry_run_is_refused_unless_it_is_false_and_nothing_starts(rig):
    for body in ({"action": "down", "provider": "az", "dry_run": False}, {"action": "up", "provider": "aws"}):
        rig.started.clear()
        status, payload = _api(rig, body)
        assert status == 202, (body, payload)
        targets = _cluster_targets(rig)
        assert len(targets) == 1 and targets[0][1][1:] == (body["action"], body["provider"]) and targets[0][2] == {}
    before = _lifecycle_jobs(rig)
    for action in ("down", "up"):
        for bad in (True, "true", "false", 1, 0, None, "", [True], {"a": 1}, "dry-run", [], 0.0):
            rig.started.clear()
            status, payload = _api(rig, {"action": action, "provider": "aws", "dry_run": bad})
            assert status == 400 and "dry_run" in payload["error"], bad
            assert rig.started == [] and _lifecycle_jobs(rig) == before
            assert _line_summary(_audit_lines()[-1:]) == [(f"cluster-{action}", "denied", "invalid-request", "aws")]
    rig.started.clear()
    status, _payload = _api(rig, {"action": "up", "trust_vault_ca": True, "dry_run": True})
    assert status == 400 and rig.started == []


def test_api_cluster_kill_and_resume_and_upgrade_audit_every_outcome(rig):
    (rig.jobs / "deadbeef").mkdir()
    killed = []
    rig.mp.setattr(wh.os, "killpg", lambda pid, sig: killed.append(pid))

    def one(body, path="/api/v1/cluster", role="admin"):
        before = len(_audit_lines())
        status, payload = _api(rig, body, path=path, role=role)
        lines = _audit_lines()
        assert len(lines) == before + 1, (body, status)
        return status, lines[-1]

    assert one({"action": "kill"})[0] == 400
    assert _audit_lines()[-1]["reason"] == "invalid-request" and _audit_lines()[-1]["action"] == "cluster-kill"
    assert one({"action": "kill", "job_id": "not a job id"})[0] == 400
    status, line = one({"action": "kill", "job_id": "deadbeef"})
    assert (status, line["decision"], line["reason"]) == (404, "denied", "no-such-job")
    rig.mp.setitem(wh._running_procs, "deadbeef", 987654)
    status, line = one({"action": "kill", "job_id": "deadbeef"})
    assert (status, line["decision"], line["reason"], killed) == (200, "allowed", "", [987654])

    def boom(pid, sig):
        raise ProcessLookupError("gone")

    rig.mp.setattr(wh.os, "killpg", boom)
    status, line = one({"action": "kill", "job_id": "deadbeef"})
    assert (status, line["decision"], line["reason"]) == (500, "denied", "signal-failed")
    wh._running_procs.pop("deadbeef", None)
    (rig.jobs / "deadbeef" / "status").write_text("detached")
    rig.mp.setattr(wh, "_request_detached_kill", lambda job_dir: (202, {"status": "detached"}))
    status, line = one({"action": "kill", "job_id": "deadbeef"})
    assert (status, line["decision"]) == (202, "allowed")
    rig.mp.setattr(wh, "_request_detached_kill", lambda job_dir: (409, {"error": "pid no longer matches the job"}))
    status, line = one({"action": "kill", "job_id": "deadbeef"})
    assert (status, line["decision"], line["reason"]) == (409, "denied", "signal-failed")
    status, line = one({"action": "kill", "job_id": "deadbeef"}, role="reader")
    assert status == 403 and line["reason"].startswith("requires ")

    status, line = one({"provider": "hostinger"}, path="/api/v1/cluster-resume")
    assert (status, line["decision"], line["reason"], line["path"]) == (400, "denied", "invalid-request", "/api/v1/cluster-resume")
    assert one({"provider": "aws"}, path="/api/v1/cluster-resume")[1]["decision"] == "allowed"
    rig.mp.setattr(wh, "_running_cluster_job", lambda: ("run1", "up"))
    status, line = one({"provider": "aws"}, path="/api/v1/cluster-resume")
    assert (status, line["decision"], line["reason"]) == (409, "denied", "job-running")
    status, line = one({"action": "down", "provider": "aws"})
    assert (status, line["decision"], line["reason"]) == (409, "denied", "job-running")
    rig.mp.setattr(wh, "_running_cluster_job", lambda: None)
    status, line = one({"chart_version": "1.2.3", "stage": "bad"}, path="/api/v1/argocd-upgrade")
    assert (status, line["decision"], line["reason"]) == (400, "denied", "invalid-request")
    status, line = one({"chart_version": "1.2.3", "stage": "infra"}, path="/api/v1/argocd-upgrade")
    assert (status, line["decision"]) == (400, "denied")
    status, line = one({"chart_version": "1.2.3", "stage": "acg"}, path="/api/v1/argocd-upgrade")
    assert (status, line["decision"], line["action"]) == (202, "allowed", "argocd-upgrade")


def test_api_cluster_audit_never_writes_allowed_for_a_refused_request(rig):
    bodies = [{"action": "up", "provider": "bad"}, {"action": "up"}, {"action": "kill"}, {"action": "down", "provider": "gcp",
              "trust_vault_ca": True}, {"action": "nope"}, {"action": "up", "provider": "aws", "notify_route": 5},
              {"action": "up", "provider": "aws", "dry_run": "yes"}]
    for body in bodies:
        status, _payload = _api(rig, body)
        assert status == 400, body
    lines = _audit_lines()
    assert len(lines) == len(bodies)
    assert {line["decision"] for line in lines} == {"denied"} and {line["allowed"] for line in lines} == {False}
    rig.mp.setattr(wh, "_running_cluster_job", lambda: ("run1", "up"))
    assert _api(rig, {"action": "down", "provider": "gcp"})[0] == 409
    assert _audit_lines()[-1]["decision"] == "denied"


REPORT = {"command": "/cluster-up", "reason": "usage", "provider": "", "channel_id": CHAN, "slack_user_id": ADMIN}


def test_slack_refusal_route_writes_exactly_one_denied_line_and_nothing_else(rig):
    before = _listing(rig)
    body = {"command": "/cluster-down", "reason": "console-only", "provider": "hostinger",
            "slack_user_id": ADMIN, "channel_id": CHAN}
    status, payload = _api(rig, body, path="/api/v1/slack-refusal", headers={
        "X-K3DM-Source-Command": "/cluster-down", "X-K3DM-Actor": "slack:john.doe:" + ADMIN})
    assert (status, payload) == (200, {"ok": True})
    lines = _audit_lines()
    assert len(lines) == 1
    line = lines[0]
    assert (line["decision"], line["allowed"], line["reason"], line["provider"]) == ("denied", False, "console-only", "hostinger")
    assert (line["path"], line["action"], line["slack_user_id"], line["channel_id"]) == ("/slack/commands", "cluster-down", ADMIN, CHAN)
    assert line["actor"] == "slack:john.doe:" + ADMIN and line["source_command"] == "/cluster-down"
    assert _listing(rig) == before and rig.started == []


@pytest.mark.parametrize("command", ["/cluster-down", "/cluster-up", "/cluster-resume", "/argocd-upgrade"])
def test_slack_refusal_route_accepts_each_worker_command_and_reason(rig, command):
    for reason in ("usage", "console-only", "not-from-slack"):
        status, _payload = _api(rig, {**REPORT, "command": command, "reason": reason}, path="/api/v1/slack-refusal")
        assert status == 200
    assert [(l["action"], l["reason"]) for l in _audit_lines()] == [(command.lstrip("/"), r) for r in ("usage", "console-only", "not-from-slack")]


def test_slack_refusal_route_rejects_anything_outside_the_vocabulary_without_a_line(rig):
    for bad in ({}, {"command": "/cluster-up", "reason": "usage"}, {"command": CANARY, "reason": "usage"}, {"command": "/cluster-down hostinger", "reason": "usage"},
                {"command": "/cluster-down", "reason": CANARY}, {"command": "/cluster-down", "reason": "job-running"},
                {"command": "/cluster-down", "reason": "usage", "provider": CANARY},
                {"command": "/cluster-down", "reason": "usage", "provider": "aws"},
                {"command": "/cluster-down", "reason": ["usage"]}):
        status, payload = _api(rig, bad, path="/api/v1/slack-refusal")
        assert status == 400 and CANARY not in json.dumps(payload), bad
    assert _audit_lines() == [] and rig.started == [] and _lifecycle_jobs(rig) == []


def test_slack_refusal_route_is_rate_limited_and_policy_checked(rig):
    good = dict(REPORT)
    rig.mp.setattr(wh, "_rate_limited", lambda bucket: bucket == "slack-refusal")
    assert _api(rig, good, path="/api/v1/slack-refusal")[0] == 429
    assert _audit_lines() == []
    rig.mp.setattr(wh, "_rate_limited", lambda bucket: False)
    status, _payload = _api(rig, good, path="/api/v1/slack-refusal", role="cloud-runner")
    assert status == 403
    lines = _audit_lines()
    assert len(lines) == 1 and lines[0]["decision"] == "denied" and lines[0]["action"] == "slack-refusal"
    assert _api(rig, good, path="/api/v1/slack-refusal", role="reader")[0] == 200
    assert len(_audit_lines()) == 2 and rig.started == []


def test_every_make_up_or_down_argv_in_the_webhook_names_its_provider():
    found = []
    for path in [ROOT / "bin" / "k3dm-webhook", *sorted((ROOT / "scripts" / "lib" / "webhook").glob("*.py"))]:
        for node in ast.walk(ast.parse(path.read_text(encoding="utf-8"))):
            if isinstance(node, ast.List) and len(node.elts) >= 2 and all(isinstance(e, ast.Constant) for e in node.elts[:2]):
                if [node.elts[0].value, node.elts[1].value] in (["make", "up"], ["make", "down"]):
                    found.append((path.name, node.lineno, "CLUSTER_PROVIDER=" in ast.unparse(node)))
    assert sorted({name for name, _line, _pinned in found}) == ["console_only.py", "lifecycle.py"], found
    assert len(found) >= 4, found
    assert all(pinned for _name, _line, pinned in found), found


def test_k3dm_passthrough_has_no_teardown_target():
    for name, spec in wh.MAKE_TARGETS.items():
        assert name not in ("down", "up", "cluster-down", "cluster-up")
        assert "destroy" not in name and "teardown" not in name
        for key in tuple(spec.get("required", ())) + tuple(spec.get("optional", ())):
            assert key not in ("CLUSTER_PROVIDER", "KEEP_LOCAL", "DELETE_HUB", "DISCARD_HUB_DATA", "CLEANUP_STALE")


def test_k3dm_rejects_teardown_arguments_and_targets():
    assert wh.parse_make_request("down", {}, True)[1] is not None
    assert wh.parse_make_request("fix-status", {"NS": "x", "KEEP_LOCAL": "0"}, False)[1] is not None
    assert wh.parse_make_request("fix-status", {"NS": "x"}, False)[1] is None


def test_thread_k3dm_down_never_starts_a_job(rig):
    notices = _handle(rig, "k3dm down")
    assert rig.started == []
    assert any("unknown target" in n for n in notices)


def test_cleanup_stale_sandbox_spawns_only_its_local_script(rig):
    assert wh._spawn_capture_text.guard_name == "k3dm_webhook_slack_lifecycle_policy._spawn_capture_text"
    calls = []

    def counting(cmd, **kwargs):
        calls.append(list(cmd))
        return 0, "", False

    rig.mp.setattr(wh, "_spawn_capture_text", counting)
    rig.mp.setattr(wh, "_run_stale_sandbox_cleanup", _REAL_STALE_CLEANUP)
    wh._run_stale_sandbox_cleanup("job", True, "")
    wh._run_stale_sandbox_cleanup("job", False, "")
    assert calls == [[str(ROOT / "bin" / "cleanup-stale-sandbox"), "--confirm"],
                     [str(ROOT / "bin" / "cleanup-stale-sandbox"), "--dry-run"]]


def test_cloud_actions_down_is_aws_only():
    from webhook import cloud_actions
    seen = []
    for name, (_method, path, _params, fixed) in cloud_actions.ACTION_ALLOWLIST.items():
        if path == "/api/v1/cluster":
            seen.append(name)
            assert fixed["provider"] == "aws", name
    assert seen == ["sandbox-up", "sandbox-down"]
    assert policy.CLOUD_RUNNER_LIFECYCLE == {"cluster-up@aws", "cluster-down@aws"}


def test_audit_line_for_queued_cluster_down(rig):
    cases = [("cluster-down aws", "top", "aws"), ("cluster-down gcp", "thread", "gcp"),
             ("/down az", "thread", "az")]
    for index, (text, mode, provider) in enumerate(cases):
        rig.started.clear()
        before = len(_audit_lines())
        _handle(rig, text)
        lines = _audit_lines()
        assert len(lines) == before + 1
        line = lines[-1]
        queued = _cluster_targets(rig)
        assert line["decision"] == "allowed" and line["allowed"] is True
        assert line["path"] == "/slack/events" and line["action"] == "cluster-down"
        assert line["provider"] == provider == queued[0][1][2]
        assert line["slack_user_id"] == ADMIN and line["channel_id"] == CHAN
        assert line["actor"] == f"slack-thread:{ADMIN}"
        for key in ("ts", "role", "reason", "request_action", "source_command"):
            assert key in line

        rig.started.clear()
        for job_dir in rig.jobs.iterdir():
            if job_dir.name != "job":
                shutil.rmtree(job_dir)
        event_id = f"Ev-test-slash-only-{index}"
        _events(rig, text, mode=mode, event_id=event_id,
                extra={"app_id": PROV_A, "client_msg_id": PROV_M})
        refusal = _audit_lines()[-1]
        command = "down" if text.lstrip().startswith("/down") else "cluster-down"
        assert refusal["decision"] == "denied" and refusal["reason"] == "slash-only"
        assert refusal["action"] == f"thread-{command}"
        assert refusal["source_id"] == event_id
        assert refusal["provenance"] == {"has_bot_id": False, "has_app_id": True,
                                          "has_client_msg_id": True, "has_bot_profile": False,
                                          "subtype": ""}
        assert _cluster_targets(rig) == [] and _lifecycle_jobs(rig) == []


@pytest.mark.parametrize("text", [
    "cluster-down hostinger", "/cluster-down hostinger", "cluster-down k3s-hostinger", "cluster-down hub",
    "cluster-down aws hostinger",
])
def test_audit_line_for_console_only_refusals(rig, text):
    _handle(rig, text)
    lines = _audit_lines()
    assert len(lines) == 1
    assert lines[0]["decision"] == "denied" and lines[0]["allowed"] is False
    assert lines[0]["reason"] == "console-only" and lines[0]["slack_user_id"] == ADMIN
    assert lines[0]["provider"] in ("hostinger", "hub")


def test_audit_line_for_slash_down_alias_hostinger(rig):
    _handle(rig, "/down hostinger")
    lines = _audit_lines()
    assert len(lines) == 1 and lines[0]["reason"] == "console-only" and lines[0]["provider"] == "hostinger"
    rig.started.clear()
    notices = _events(rig, "/down hostinger", mode="thread", event_id="Ev-down-hostinger")
    line = _audit_lines()[-1]
    assert notices and "does not run from a message" in notices[-1]
    assert (line["reason"], line["source_id"], line["action"]) == (
        "slash-only", "Ev-down-hostinger", "thread-down")
    assert _cluster_targets(rig) == [] and _lifecycle_jobs(rig) == []


def test_audit_lines_for_other_refusals(rig):
    for text, reason in (("cluster-down aws gcp", "not-from-slack"), ("cluster-down k3s-oci", "not-from-slack"),
                         ("cluster-down", "usage"), ("cluster-up hostinger", "console-only")):
        before = len(_audit_lines())
        _handle(rig, text)
        lines = _audit_lines()
        assert len(lines) == before + 1 and lines[-1]["reason"] == reason and lines[-1]["decision"] == "denied"
    rig.mp.setattr(wh, "_running_cluster_job", lambda: ("run1", "up"))
    for text, provider in (("cluster-down aws", "aws"), ("cluster-up gcp", "gcp"), ("cluster-resume az", "az")):
        before = len(_audit_lines())
        _handle(rig, text)
        lines = _audit_lines()
        assert len(lines) == before + 1 and lines[-1]["reason"] == "job-running" and lines[-1]["provider"] == provider
    assert _cluster_targets(rig) == []


def test_audit_line_for_role_refusal(rig):
    _handle(rig, "cluster-down aws", role="reader", user=READER)
    lines = _audit_lines()
    assert len(lines) == 1
    assert lines[0]["slack_user_id"] == READER and lines[0]["decision"] == "denied"
    assert lines[0]["reason"].startswith("requires ") and lines[0]["channel_id"] == CHAN
    assert lines[0]["action"] == "thread-cluster-down"


def test_audit_line_for_unallowlisted_sender(rig):
    _events(rig, "cluster-down hostinger", allowlisted=False, user="U-TEST-STRANGER")
    lines = _audit_lines()
    assert len(lines) == 1
    assert lines[0]["decision"] == "denied" and lines[0]["reason"] == "unallowlisted"
    assert lines[0]["slack_user_id"] == "U-TEST-STRANGER" and lines[0]["source_id"] == "Ev-test-1"
    assert _cluster_targets(rig) == []
    for index, text in enumerate(("/down hostinger", "/resume aws", "/up aws", "kill deadbeef", "cluster-resume aws"), start=2):
        _events(rig, text, allowlisted=False, user="U-TEST-STRANGER", mode="thread", event_id=f"Ev-test-{index}")
        assert len(_audit_lines()) == index, text
        assert _audit_lines()[-1]["reason"] == "unallowlisted"
    count = len(_audit_lines())
    _events(rig, "hello there", allowlisted=False, user="U-TEST-STRANGER", event_id="Ev-test-9")
    _events(rig, "resume aws", allowlisted=False, user="U-TEST-STRANGER", event_id="Ev-test-10")
    assert len(_audit_lines()) == count


def test_audit_lines_for_allowed_cluster_up_resume_and_kill(rig):
    _handle(rig, "cluster-up aws")
    _handle(rig, "cluster-resume aws")
    (rig.jobs / "deadbeef").mkdir()
    rig.mp.setitem(wh._running_procs, "deadbeef", 987654)
    rig.mp.setattr(wh.os, "killpg", lambda pid, sig: None)
    _handle(rig, "kill deadbeef")
    _handle(rig, "cluster-up --trust-vault-ca")
    lines = _audit_lines()
    assert [(l["action"], l["decision"], l["provider"]) for l in lines] == [
        ("cluster-up", "allowed", "aws"), ("cluster-resume", "allowed", "aws"), ("kill", "allowed", ""),
        ("cluster-up", "allowed", "")]
    assert all(l["slack_user_id"] == ADMIN for l in lines)


def test_audit_lines_for_refused_events_resume_and_kill(rig):
    for text in ("cluster-resume hostinger", "cluster-resume hub", "cluster-resume", "/resume hostinger"):
        before = len(_audit_lines())
        rig.started.clear()
        _handle(rig, text)
        lines = _audit_lines()
        assert len(lines) == before + 1, text
        assert (lines[-1]["decision"], lines[-1]["reason"]) == ("denied", "usage")
    assert [l["provider"] for l in _audit_lines()] == ["hostinger", "hub", "", "hostinger"]
    _events(rig, "cluster-resume aws", mode="thread")
    assert _audit_lines()[-1]["reason"] == "slash-only"
    (rig.jobs / "deadbeef").mkdir()
    for text, reason in (("kill", "usage"), ("kill ffffffff", "no-such-job"), ("kill deadbeef", "no-such-job")):
        before = len(_audit_lines())
        _handle(rig, text)
        lines = _audit_lines()
        assert len(lines) == before + 1, text
        assert (lines[-1]["action"], lines[-1]["decision"], lines[-1]["reason"]) == ("kill", "denied", reason)
    rig.mp.setitem(wh._running_procs, "deadbeef", 987654)

    def boom(pid, sig):
        raise ProcessLookupError("gone")

    rig.mp.setattr(wh.os, "killpg", boom)
    before = len(_audit_lines())
    notices = _handle(rig, "kill deadbeef")
    lines = _audit_lines()
    assert len(lines) == before + 1 and (lines[-1]["decision"], lines[-1]["reason"]) == ("denied", "signal-failed")
    assert notices[-1].startswith("Kill not sent")
    wh._running_procs.pop("deadbeef", None)
    (rig.jobs / "deadbeef" / "status").write_text("detached")
    rig.mp.setattr(wh, "_request_detached_kill", lambda job_dir: (409, {"error": "pid no longer matches the job"}))
    _handle(rig, "kill deadbeef")
    assert (_audit_lines()[-1]["decision"], _audit_lines()[-1]["reason"]) == ("denied", "signal-failed")
    rig.mp.setattr(wh, "_request_detached_kill", lambda job_dir: (202, {"status": "detached"}))
    _handle(rig, "kill deadbeef")
    assert _audit_lines()[-1]["decision"] == "allowed"


def test_audit_lines_for_events_argocd_upgrade(rig):
    for text, decision, reason in (("argocd-upgrade", "denied", "usage"), ("argocd-upgrade 1.2.3 infra", "denied", "usage"),
                                   ("argocd-upgrade 1.2.3 bogus", "denied", "usage"),
                                   ("argocd-upgrade 1.2.3 acg", "allowed", ""),
                                   ("argocd-upgrade 1.2.3 infra confirm", "allowed", "")):
        before = len(_audit_lines())
        _handle(rig, text)
        lines = _audit_lines()
        assert len(lines) == before + 1, text
        assert (lines[-1]["action"], lines[-1]["decision"], lines[-1]["reason"]) == ("argocd-upgrade", decision, reason)
    assert [item[1][2] for item in rig.started if item[0] is wh._run_upgrade_thread_job] == ["acg", "infra"]


def test_audit_lines_for_the_api_route(rig):
    def count():
        return len(_audit_lines())

    for body, role, status, decision, reason, provider in [
        ({"action": "down", "provider": "hostinger"}, "admin", 400, "denied", "console-only", "hostinger"),
        ({"action": "down", "provider": "hostinger", "trust_vault_ca": True}, "admin", 400, "denied", "console-only", "hostinger"),
        ({"action": "down", "provider": "hostinger"}, "cloud-runner", 403, "denied", "requires admin", "hostinger"),
        ({"action": "up", "provider": "hostinger"}, "admin", 400, "denied", "console-only", "hostinger"),
        ({"action": "up", "provider": "hub"}, "admin", 400, "denied", "invalid-request", "hub"),
        ({"action": "down", "provider": "aws"}, "admin", 202, "allowed", "", "aws"),
        ({"action": "down", "provider": "gcp"}, "admin", 202, "allowed", "", "gcp"),
        ({"action": "down", "provider": "az"}, "admin", 202, "allowed", "", "az"),
        ({"action": "up", "provider": "aws"}, "admin", 202, "allowed", "", "aws"),
    ]:
        before = count()
        got, _payload = _api(rig, {**body, "slack_user_id": ADMIN, "channel_id": CHAN},
                             role=role, headers={"X-K3DM-Source-Command": "/cluster-down"})
        assert got == status, (body, role, _payload)
        lines = _audit_lines()
        assert len(lines) == before + 1, (body, role)
        line = lines[-1]
        assert line["decision"] == decision and line["provider"] == provider
        assert line["reason"] == reason or reason == "requires admin" and line["reason"].startswith("requires ")
        assert line["slack_user_id"] == ADMIN and line["channel_id"] == CHAN
        assert line["source_command"] == "/cluster-down" and line["path"] == "/api/v1/cluster"


def test_audit_lines_never_contain_text_or_raw_values(rig):
    _handle(rig, f"cluster-down {CANARY}")
    _handle(rig, f"cluster-down hostinger {CANARY}")
    _handle(rig, f"cluster-down aws {CANARY}")
    _events(rig, f"cluster-down aws {CANARY}", extra={"bot_profile": {"name": PROV_B}, "app_id": PROV_A,
                                                    "client_msg_id": PROV_M})
    _api(rig, {"action": "down", "provider": CANARY, "slack_user_id": CANARY, "channel_id": CANARY},
         headers={"X-K3DM-Source-Command": CANARY, "X-K3DM-Actor": f"{CANARY} free text"})
    _api(rig, {"action": CANARY, "provider": CANARY, "slack_user_id": CANARY},
         headers={"X-K3DM-Source-Command": CANARY})
    _api(rig, {"target": CANARY}, path="/api/v1/make")
    _handle(rig, "/canary-lemon-42", role="cloud-runner")
    raw = (policy.AUDIT_DIR / "remote-operator.jsonl").read_text(encoding="utf-8")
    assert len(raw.splitlines()) >= 7
    for secret in (CANARY, CANARY.lower(), PROV_A, PROV_B, PROV_M):
        assert secret not in raw
    for line in _audit_lines():
        assert line["provider"] in ("", "aws", "gcp", "az", "hostinger", "hub", "other")
        assert line["request_action"] in ("", "up", "down", "kill", "trust-vault-ca", "other")
        assert line["source_command"] in ("", "direct-api", "other") or line["source_command"].startswith("/")
        assert line["slack_user_id"] in ("", ADMIN, "other")
        assert line["actor"] in ("direct-token", f"slack-thread:{ADMIN}", "other", "slack-thread:cloud-runner")
        assert line["action"] in ("cluster", "cluster-down", "cluster-up", "cluster-kill", "other", "thread-other", "thread-cluster-down")
        assert line["action"] != "make:" + CANARY


def test_audit_actor_and_action_keep_their_legitimate_values(rig):
    _api(rig, {"action": "down", "provider": "aws"}, headers={"X-K3DM-Actor": "slack:john.doe:" + ADMIN})
    _api(rig, {"action": "down", "provider": "aws"})
    _handle(rig, "cluster-down aws")
    assert [(l["actor"], l["action"]) for l in _audit_lines()] == [
        ("slack:john.doe:" + ADMIN, "cluster-down"), ("direct-token", "cluster-down"), (f"slack-thread:{ADMIN}", "cluster-down")]


def test_audit_source_command_vocabulary_keeps_direct_api_and_unknown(rig):
    _api(rig, {"action": "down", "provider": "aws"})
    _api(rig, {"action": "down", "provider": "aws"}, headers={"X-K3DM-Source-Command": "unknown"})
    _api(rig, {"action": "down", "provider": "aws"}, headers={"X-K3DM-Source-Command": CANARY})
    assert [l["source_command"] for l in _audit_lines()] == ["direct-api", "unknown", "other"]


def test_audit_exactly_one_line_per_attempt(rig):
    attempts = ["cluster-down aws", "cluster-down gcp", "cluster-down hostinger", "cluster-down hub",
                "cluster-down aws gcp", "cluster-down", "cluster-up hostinger", "cluster-up aws",
                "cluster-resume az", "cluster-resume hostinger", "kill", "argocd-upgrade 1.2.3 acg", "argocd-upgrade"]
    for count, text in enumerate(attempts, start=1):
        rig.started.clear()
        _handle(rig, text)
        assert len(_audit_lines()) == count, text


def test_audit_dir_and_file_are_owner_only(rig):
    wh._audit_remote_action("/x", "a", "actor", "admin", True)
    audit_dir = policy.AUDIT_DIR
    assert stat.S_IMODE(audit_dir.stat().st_mode) == 0o700
    assert stat.S_IMODE((audit_dir / "remote-operator.jsonl").stat().st_mode) == 0o600
    audit_dir.chmod(0o755)
    (audit_dir / "remote-operator.jsonl").chmod(0o644)
    wh._audit_remote_action("/x", "a", "actor", "admin", True)
    assert stat.S_IMODE(audit_dir.stat().st_mode) == 0o700
    assert stat.S_IMODE((audit_dir / "remote-operator.jsonl").stat().st_mode) == 0o600
    (audit_dir / "remote-operator.jsonl").chmod(0o644)
    errors = []
    rig.mp.setattr(policy._LOG, "error", lambda msg, *a: errors.append(msg % a))

    def boom(fd, mode):
        raise OSError("no")

    rig.mp.setattr(policy.os, "fchmod", boom)
    before = len((audit_dir / "remote-operator.jsonl").read_text().splitlines())
    wh._audit_remote_action("/x", "a", "actor", "admin", True)
    assert len((audit_dir / "remote-operator.jsonl").read_text().splitlines()) == before + 1
    assert len(errors) == 1 and str(audit_dir) in errors[0]


@pytest.mark.parametrize("error", [OSError("disk full"), RuntimeError("unexpected"), TypeError("odd")])
def test_audit_write_failure_never_blocks_a_refusal_or_an_allowed_command(rig, error):
    def boom(path):
        raise error

    rig.mp.setattr(policy, "_audit_open", boom)
    assert _handle(rig, "cluster-down hostinger") == [DOWN_HOSTINGER]
    assert _cluster_targets(rig) == []
    status, payload = _api(rig, {"action": "down", "provider": "hostinger"})
    assert status == 400 and payload["error"] == DOWN_HOSTINGER
    assert _api(rig, dict(REPORT), path="/api/v1/slack-refusal")[0] == 200
    notices = _handle(rig, "cluster-down aws")
    assert len(_cluster_targets(rig)) == 1 and "queued" in notices[-1]
    status, _payload = _api(rig, {"action": "down", "provider": "gcp"})
    assert status == 202 and len(_cluster_targets(rig)) == 2
    (rig.jobs / "deadbeef").mkdir()
    rig.mp.setitem(wh._running_procs, "deadbeef", 987654)
    rig.mp.setattr(wh.os, "killpg", lambda pid, sig: None)
    assert _api(rig, {"action": "kill", "job_id": "deadbeef"})[0] == 200
    assert not (policy.AUDIT_DIR / "remote-operator.jsonl").exists()


def test_audit_destination_that_is_not_a_regular_file_is_refused_without_blocking(rig):
    policy.AUDIT_DIR.mkdir(mode=0o700)
    fifo = policy.AUDIT_DIR / "remote-operator.jsonl"
    os.mkfifo(fifo)
    done = threading.Event()

    def attempt():
        wh._audit_remote_action("/x", "a", "actor", "admin", True)
        done.set()

    _thread.start_new_thread(attempt, ())
    finished = done.wait(5)
    if not finished:
        wake = os.open(fifo, os.O_RDONLY | os.O_NONBLOCK)
        done.wait(5)
        os.close(wake)
    assert finished, "the audit write blocked on a FIFO"
    assert _handle(rig, "cluster-down hostinger") == [DOWN_HOSTINGER]
    reader = os.open(fifo, os.O_RDONLY | os.O_NONBLOCK)
    try:
        wh._audit_remote_action("/x", "a", "actor", "admin", True)
        assert os.read(reader, 100) == b""
    finally:
        os.close(reader)
    fifo.unlink()
    wh._audit_remote_action("/x", "a", "actor", "admin", True)
    assert stat.S_ISREG((policy.AUDIT_DIR / "remote-operator.jsonl").stat().st_mode)
    assert len(_audit_lines()) == 1


def test_audit_symlink_destination_is_refused_and_the_target_is_not_written(rig):
    policy.AUDIT_DIR.mkdir(mode=0o700)
    target = rig.tmp / "elsewhere.txt"
    target.write_text("keep\n", encoding="utf-8")
    link = policy.AUDIT_DIR / "remote-operator.jsonl"
    os.symlink(target, link)
    wh._audit_remote_action("/x", "a", "actor", "admin", True)
    assert target.read_text(encoding="utf-8") == "keep\n"
    assert _handle(rig, "cluster-down hostinger") == [DOWN_HOSTINGER]
    link.unlink()
    wh._audit_remote_action("/x", "a", "actor", "admin", True)
    assert len(_audit_lines()) == 1 and link.is_file() and not link.is_symlink()


def test_audit_line_keeps_the_old_keys(rig):
    wh._audit_remote_action("/api/v1/x", "act", "actor", "admin", True, body={"provider": "aws", "action": "up",
                                                                           "_source_command": "/cluster-up"},
                            reason="r")
    line = _audit_lines()[0]
    for key in ("ts", "path", "action", "actor", "role", "allowed", "reason", "provider", "request_action",
                "source_command"):
        assert key in line
    assert (line["provider"], line["request_action"], line["source_command"]) == ("aws", "up", "/cluster-up")


def test_audit_context_is_cleared_after_each_command(rig):
    ctx = {"source_id": "Ev-ctx-1", "provenance": {"has_bot_id": False}, "channel_id": CHAN}
    calls = []
    rig.mp.setattr(wh, "_handle_thread_command",
                   lambda *a, **k: (calls.append((a, k)),
                                    wh._audit_slack_attempt("cluster-status", "admin", ADMIN, "denied", "usage")))
    wh._run_thread_command_guarded("job", "cluster-status", "admin", CHAN, user_id=ADMIN, audit_ctx=ctx)
    assert wh._AUDIT_CTX.value == {}
    wh._run_thread_command_guarded("job", "cluster-status", "admin", CHAN, user_id=ADMIN)
    assert len(calls) == 2
    lines = _audit_lines()
    assert lines[0]["source_id"] == "Ev-ctx-1" and lines[1]["source_id"] == ""


DRY_TEXTS = ["cluster-down aws dry", "cluster-down dry-run gcp", "cluster-down az --dry-run", "cluster-down dryrun aws",
             "cluster-up aws dry-run", "cluster-up dry gcp", "cluster-up az dryrun", "cluster-up --trust-vault-ca dry",
             "cluster-up trust-vault-ca --dry-run", "cluster-down dry", "cluster-up dry"]


@pytest.mark.parametrize("text", DRY_TEXTS)
def test_events_every_dry_word_is_refused_with_the_console_text_and_nothing_starts(rig, text):
    assert _handle(rig, text) == [PREVIEW_TEXT]
    assert rig.started == [] and _lifecycle_jobs(rig) == []
    verb = text.split()[0]
    assert _line_summary(_audit_lines()) == [(verb, "denied", "not-from-slack", "")]


def test_events_plain_cluster_commands_still_queue_as_the_positive_control(rig):
    _handle(rig, "cluster-down aws")
    _handle(rig, "cluster-up gcp")
    assert [t[1][1:] for t in _cluster_targets(rig)] == [("down", "aws"), ("up", "gcp")]
    assert all("dry_run" not in t[2] for t in _cluster_targets(rig))


def test_a_job_started_for_a_cluster_action_never_gets_a_preview_flag():
    import inspect
    assert "dry_run" not in inspect.signature(lifecycle._run_cluster).parameters
    assert "dry_run" not in inspect.getsource(lifecycle)
    assert 'spawn_env["DRY_RUN"]' not in inspect.getsource(lifecycle)


def _fake_spawn(rig):
    seen = []

    def spawn(cmd, out, **kwargs):
        seen.append((list(cmd), sorted(kwargs.get("env", {}))))
        raise RuntimeError("stop after the spawn point")

    rig.mp.setattr(lifecycle, "_posix_spawn_job", spawn)
    rig.mp.setattr(lifecycle, "_notify_job", lambda _job, text: rig.notices.append(text))
    rig.mp.setattr(lifecycle, "_push_metrics", lambda *args: None)
    rig.mp.setattr(lifecycle, "_analyze_failure", lambda *args, **kwargs: "")
    rig.mp.setitem(lifecycle._helpers, "running_cluster_job", lambda: None)
    rig.mp.setitem(lifecycle._helpers, "running_procs", {})
    rig.mp.setitem(lifecycle._helpers, "running_procs_lock", threading.Lock())
    return seen


@pytest.mark.parametrize("action", ["up", "down"])
def test_an_inherited_dry_run_variable_stops_up_and_down_before_anything_is_spawned(rig, action):
    seen = _fake_spawn(rig)
    (rig.jobs / "j1").mkdir()
    rig.mp.setenv("DRY_RUN", "1")
    lifecycle._run_cluster("j1", action, "aws")
    assert seen == [] and (rig.jobs / "j1" / "status").read_text().strip() == "refused"
    assert len(rig.notices) == 1 and "DRY_RUN" in rig.notices[0] and "nothing ran" in rig.notices[0]
    rig.notices.clear()
    rig.mp.setenv("DRY_RUN", "")
    lifecycle._run_cluster("j1", action, "aws")
    assert len(seen) == 1 and seen[0][0][0] == "make"
    rig.mp.delenv("DRY_RUN")
    seen.clear()
    lifecycle._run_cluster("j1", action, "aws")
    assert len(seen) == 1


def test_an_inherited_dry_run_variable_stops_resume_and_the_acg_upgrade(rig):
    seen = _fake_spawn(rig)
    (rig.jobs / "j2").mkdir()
    rig.mp.setenv("DRY_RUN", "yes")
    lifecycle._run_cluster_resume("j2", "aws")
    assert seen == [] and (rig.jobs / "j2" / "status").read_text().strip() == "refused" and "DRY_RUN" in rig.notices[-1]
    (rig.jobs / "j3").mkdir()
    rig.mp.setattr(lifecycle, "_current_label", lambda _env: "other")
    lifecycle._run_upgrade("j3", "9.9.9", "acg")
    assert seen == [] and (rig.jobs / "j3" / "status").read_text().strip() == "failed"
    assert "DRY_RUN" in (rig.jobs / "j3" / "output").read_text()
    rig.mp.delenv("DRY_RUN")
    lifecycle._run_upgrade("j3", "9.9.9", "acg")
    assert len(seen) == 1 and seen[0][0] == ["make", "up", "CLUSTER_PROVIDER=k3s-aws"]


def test_internal_hostinger_up_with_the_trust_flag_is_refused_and_trust_only_is_not(rig):
    seen = _fake_spawn(rig)
    (rig.jobs / "j4").mkdir()
    lifecycle._run_cluster("j4", "up", "hostinger", trust_vault_ca=True)
    assert seen == [] and (rig.jobs / "j4" / "status").read_text().strip() == "refused"
    lifecycle._run_cluster("j4", "up", "trust-vault-ca", trust_vault_ca=True)
    assert len(seen) == 1 and seen[0][0] == ["./bin/cluster-up", "--trust-vault-ca"]


@pytest.mark.parametrize(("path", "body"), [
    ("/api/v1/cluster", {"action": "kill", "job_id": 5}),
    ("/api/v1/cluster", {"action": "kill", "job_id": ["deadbeef"]}),
    ("/api/v1/cluster", {"action": "up", "provider": "aws", "response_url": 5}),
    ("/api/v1/cluster", {"action": "down", "provider": "aws", "response_url": {"a": 1}}),
    ("/api/v1/cluster", {"action": "up", "provider": "aws", "thread_ts": 3}),
    ("/api/v1/cluster", {"action": "up", "provider": "aws", "channel_id": 7}),
    ("/api/v1/cluster", {"action": "up", "provider": "aws", "slack_user_id": 7}),
    ("/api/v1/cluster-resume", {"provider": "aws", "response_url": 5}),
    ("/api/v1/cluster-resume", {"provider": "aws", "thread_ts": 3.5}),
    ("/api/v1/cluster-resume", {"provider": "aws", "channel_id": ["C"]}),
    ("/api/v1/argocd-upgrade", {"chart_version": "1.2.3", "stage": "acg", "response_url": 5}),
    ("/api/v1/argocd-upgrade", {"chart_version": "1.2.3", "stage": "acg", "channel_id": 7}),
    ("/api/v1/argocd-upgrade", {"chart_version": "1.2.3", "stage": "acg", "thread_ts": 7}),
    ("/api/v1/argocd-upgrade", {"chart_version": 123, "stage": "acg"}),
])
def test_wrongly_typed_fields_get_one_audited_400_before_any_job_directory_exists(rig, path, body):
    before = _listing(rig)
    lines_before = len(_audit_lines())
    status, payload = _api(rig, body, path=path)
    assert status == 400 and "must be strings" in payload["error"]
    lines = _audit_lines()
    assert len(lines) == lines_before + 1
    assert (lines[-1]["decision"], lines[-1]["reason"]) == ("denied", "invalid-request")
    assert _listing(rig) == before and rig.started == []


@pytest.mark.parametrize(("path", "body"), [
    ("/api/v1/cluster", {"action": "up", "provider": "aws", "response_url": "https://hooks.slack.test/r", "thread_ts": "1.2", "channel_id": "C1", "slack_user_id": "U1"}),
    ("/api/v1/cluster-resume", {"provider": "aws", "response_url": "https://hooks.slack.test/r", "thread_ts": "1.2", "channel_id": "C1"}),
    ("/api/v1/argocd-upgrade", {"chart_version": "1.2.3", "stage": "acg", "response_url": "https://hooks.slack.test/r", "channel_id": "C1"}),
])
def test_the_same_requests_with_string_fields_are_accepted_as_the_positive_control(rig, path, body):
    status, _payload = _api(rig, body, path=path)
    assert status == 202
    assert _audit_lines()[-1]["decision"] == "allowed"


def _detached_job(rig, name="deadbeef"):
    job_dir = rig.jobs / name
    job_dir.mkdir()
    (job_dir / "status").write_text("detached")
    rig.mp.setattr(commands, "process_matches", lambda _job: ("ok", {"pid": 4242}))
    return job_dir


def test_detached_kill_leaves_a_marker_only_when_the_signal_was_sent(rig):
    job_dir = _detached_job(rig)
    signals = []

    def failing(pid, sig):
        signals.append((pid, sig))
        raise PermissionError("denied")

    rig.mp.setattr(wh.os, "killpg", failing)
    code, payload = wh._request_detached_kill(job_dir)
    assert code == 503 and not (job_dir / "kill_requested").exists() and len(signals) == 1
    code, payload = wh._request_detached_kill(job_dir)
    assert code == 503 and len(signals) == 2 and not (job_dir / "kill_requested").exists()
    sent = []
    rig.mp.setattr(wh.os, "killpg", lambda pid, sig: sent.append((pid, sig)))
    code, payload = wh._request_detached_kill(job_dir)
    assert code == 202 and len(sent) == 1 and sent[0][0] == 4242 and (job_dir / "kill_requested").is_file()
    assert "already_requested" not in payload
    code, payload = wh._request_detached_kill(job_dir)
    assert code == 202 and payload["already_requested"] is True and len(sent) == 1


def test_detached_kill_of_a_process_that_is_already_gone_says_so_and_leaves_no_marker(rig):
    job_dir = _detached_job(rig)

    def gone(pid, sig):
        raise ProcessLookupError("gone")

    rig.mp.setattr(wh.os, "killpg", gone)
    code, payload = wh._request_detached_kill(job_dir)
    assert code == 409 and payload["error"] == "process is already gone" and not (job_dir / "kill_requested").exists()


def test_detached_kill_audit_reasons_for_a_failed_retry_and_a_repeat(rig):
    job_dir = _detached_job(rig)
    attempts = []

    def flaky(pid, sig):
        attempts.append(pid)
        if len(attempts) == 1:
            raise PermissionError("denied")

    rig.mp.setattr(wh.os, "killpg", flaky)
    body = {"action": "kill", "job_id": job_dir.name}
    results = [_api(rig, body)[0] for _ in range(3)]
    assert results == [503, 202, 202] and attempts == [4242, 4242]
    assert [(l["decision"], l["reason"]) for l in _audit_lines()] == [
        ("denied", "signal-failed"), ("allowed", ""), ("denied", "already-requested")]
    rig.mp.setattr(wh.os, "killpg", lambda pid, sig: (_ for _ in ()).throw(ProcessLookupError("gone")))
    (job_dir / "kill_requested").unlink()
    assert _api(rig, body)[0] == 409
    assert (_audit_lines()[-1]["decision"], _audit_lines()[-1]["reason"]) == ("denied", "already-gone")


GOOD_REPORT = {"command": "/cluster-down", "reason": "console-only", "provider": "hostinger", "channel_id": CHAN, "slack_user_id": ADMIN}


@pytest.mark.parametrize("bad", [
    {k: v for k, v in GOOD_REPORT.items() if k != "slack_user_id"},
    {k: v for k, v in GOOD_REPORT.items() if k != "channel_id"},
    {k: v for k, v in GOOD_REPORT.items() if k != "provider"},
    {**GOOD_REPORT, "slack_user_id": ""}, {**GOOD_REPORT, "channel_id": ""},
    {**GOOD_REPORT, "slack_user_id": "u-lower"}, {**GOOD_REPORT, "channel_id": "C" * 40},
    {**GOOD_REPORT, "slack_user_id": 5}, {**GOOD_REPORT, "channel_id": ["C"]},
    {**GOOD_REPORT, "action": "kill"}, {**GOOD_REPORT, "request_action": "up"}, {**GOOD_REPORT, "extra": CANARY},
    {**GOOD_REPORT, "thread_ts": "1.2"}, {**GOOD_REPORT, "response_url": "https://hooks.slack.test/r"},
])
def test_slack_refusal_route_wants_exactly_the_worker_fields_and_writes_no_line_otherwise(rig, bad):
    status, payload = _api(rig, bad, path="/api/v1/slack-refusal")
    assert status == 400 and CANARY not in json.dumps(payload)
    assert _audit_lines() == []
    status, _payload = _api(rig, GOOD_REPORT, path="/api/v1/slack-refusal")
    assert status == 200 and len(_audit_lines()) == 1


def test_slack_refusal_line_is_built_from_the_validated_fields_only(rig):
    status, _payload = _api(rig, GOOD_REPORT, path="/api/v1/slack-refusal", headers={
        "X-K3DM-Source-Command": "/cluster-down", "X-K3DM-Actor": "slack:john.doe:" + ADMIN})
    assert status == 200
    line = _audit_lines()[0]
    assert (line["action"], line["provider"], line["slack_user_id"], line["channel_id"]) == ("cluster-down", "hostinger", ADMIN, CHAN)
    assert line["request_action"] == ""


def test_slack_refusal_route_has_its_own_rate_bucket_and_leaves_the_api_bucket_alone(rig):
    buckets = []
    rig.mp.setattr(wh, "_rate_limited", lambda bucket: buckets.append(bucket) or False)
    assert _api(rig, GOOD_REPORT, path="/api/v1/slack-refusal")[0] == 200
    assert buckets == ["slack-refusal"]
    buckets.clear()
    assert _api(rig, {"action": "up", "provider": "aws"})[0] == 202
    assert buckets == ["api"]


def test_a_burst_of_refusal_reports_does_not_rate_limit_the_next_api_call(rig):
    rig.mp.setattr(wh, "_rate_limited", policy._rate_limited)
    rig.mp.setattr(policy, "_rate_hits", {})
    rig.mp.setattr(policy, "_RATE_MAX_DEFAULT", 3)
    statuses = [_api(rig, GOOD_REPORT, path="/api/v1/slack-refusal")[0] for _ in range(6)]
    assert statuses == [200, 200, 200, 429, 429, 429]
    assert len(_audit_lines()) == 3
    assert _api(rig, {"action": "up", "provider": "aws"})[0] == 202
    for _ in range(2):
        assert _api(rig, {"action": "up", "provider": "gcp"})[0] in (202, 409)
    assert _api(rig, {"action": "up", "provider": "gcp"})[0] == 429


def test_the_argocd_upgrade_refusal_report_is_accepted_and_audited(rig):
    report = {**GOOD_REPORT, "command": "/argocd-upgrade", "reason": "usage", "provider": ""}
    assert _api(rig, report, path="/api/v1/slack-refusal")[0] == 200
    assert _line_summary(_audit_lines()) == [("argocd-upgrade", "denied", "usage", "")]


SIGNAL_ERROR = PermissionError("denied")


def _running_job(rig, name="deadbeef"):
    job_dir = rig.jobs / name
    job_dir.mkdir(exist_ok=True)
    (job_dir / "status").write_text("running")
    rig.mp.setitem(wh._running_procs, name, 987654)
    return job_dir


def _kill_paths(rig, job_dir):
    return {
        "events": lambda: _handle(rig, f"kill {job_dir.name}"),
        "api": lambda: _api(rig, {"action": "kill", "job_id": job_dir.name}),
    }


@pytest.mark.parametrize("dry", [True, "true", "false", 1, 0, None, "", [True], {"a": 1}, "dry-run", [], 0.0])
@pytest.mark.parametrize(("path", "body"), [
    ("/api/v1/cluster", {"action": "kill", "job_id": "deadbeef"}),
    ("/api/v1/cluster-resume", {"provider": "aws"}),
    ("/api/v1/argocd-upgrade", {"chart_version": "1.2.3", "stage": "acg"}),
])
def test_api_dry_run_other_than_false_is_one_audited_400_on_kill_resume_and_upgrade(rig, path, body, dry):
    job_dir = _running_job(rig)
    signals = []
    rig.mp.setattr(wh.os, "killpg", lambda pid, sig: signals.append(pid))
    before = _listing(rig)
    lines_before = len(_audit_lines())
    status, payload = _api(rig, {**body, "dry_run": dry}, path=path)
    assert status == 400 and "dry_run" in payload["error"]
    assert signals == [] and rig.started == [] and _listing(rig) == before
    lines = _audit_lines()
    assert len(lines) == lines_before + 1
    assert (lines[-1]["decision"], lines[-1]["reason"]) == ("denied", "invalid-request")
    assert not (job_dir / "kill_requested").exists()


@pytest.mark.parametrize(("path", "body"), [
    ("/api/v1/cluster", {"action": "kill", "job_id": "deadbeef"}),
    ("/api/v1/cluster-resume", {"provider": "aws"}),
    ("/api/v1/argocd-upgrade", {"chart_version": "1.2.3", "stage": "acg"}),
])
def test_api_dry_run_false_or_absent_is_the_positive_control_on_kill_resume_and_upgrade(rig, path, body):
    _running_job(rig)
    signals = []
    rig.mp.setattr(wh.os, "killpg", lambda pid, sig: signals.append(pid))
    for extra in ({}, {"dry_run": False}):
        status, _payload = _api(rig, {**body, **extra}, path=path)
        assert status in (200, 202), (path, extra)
    assert _audit_lines()[-1]["decision"] == "allowed"


RESUME_BAD = ["cluster-resume aws hostinger", "cluster-resume aws dry-run", "cluster-resume dry aws", "cluster-resume aws gcp",
              "cluster-resume aws aws", "cluster-resume hostinger", "cluster-resume aws " + chr(0xA0) + "gcp",
              "cluster-resume aws --trust-vault-ca", "cluster-resume"]


@pytest.mark.parametrize("text", RESUME_BAD)
def test_events_cluster_resume_takes_exactly_one_provider_and_audits_every_refusal(rig, text):
    _handle(rig, text)
    assert rig.started == [] and _lifecycle_jobs(rig) == []
    lines = _audit_lines()
    assert len(lines) == 1 and (lines[0]["decision"], lines[0]["reason"]) == ("denied", "usage")
    assert lines[0]["action"] == "cluster-resume"


@pytest.mark.parametrize("text", ["cluster-resume aws", "cluster-resume GCP", "/cluster-resume az", "resume aws"])
def test_events_cluster_resume_with_one_provider_still_queues_as_the_positive_control(rig, text):
    _handle(rig, text if text.startswith(("cluster", "/")) else "/" + text)
    targets = [item for item in rig.started if item[0] is wh._run_cluster_resume]
    assert len(targets) == 1 and targets[0][1][1] == text.split()[-1].lower()
    assert _line_summary(_audit_lines())[0][:3] == ("cluster-resume", "allowed", "")


@pytest.mark.parametrize("name", ["DRY_RUN", "K3DM_DEPLOY_DRY_RUN"])
@pytest.mark.parametrize("value", ["1", "yes", "true", "2", " 1"])
def test_either_inherited_preview_variable_stops_every_job_that_runs_make_up_or_down(rig, name, value):
    seen = _fake_spawn(rig)
    rig.mp.setenv(name, value)
    for index, runner in enumerate((lambda j: lifecycle._run_cluster(j, "up", "aws"), lambda j: lifecycle._run_cluster(j, "down", "aws"),
                                    lambda j: lifecycle._run_cluster_resume(j, "aws"))):
        (rig.jobs / f"p{index}").mkdir()
        runner(f"p{index}")
        assert (rig.jobs / f"p{index}" / "status").read_text().strip() == "refused" and name in rig.notices[-1]
    (rig.jobs / "p9").mkdir()
    rig.mp.setattr(lifecycle, "_current_label", lambda _env: "other")
    lifecycle._run_upgrade("p9", "9.9.9", "acg")
    assert seen == [] and name in (rig.jobs / "p9" / "output").read_text()


@pytest.mark.parametrize("name", ["DRY_RUN", "K3DM_DEPLOY_DRY_RUN"])
@pytest.mark.parametrize("value", ["0", ""])
def test_an_inherited_preview_variable_set_to_zero_or_empty_is_not_a_preview(rig, name, value):
    seen = _fake_spawn(rig)
    rig.mp.setenv(name, value)
    (rig.jobs / "q1").mkdir()
    lifecycle._run_cluster("q1", "up", "aws")
    (rig.jobs / "q2").mkdir()
    lifecycle._run_cluster("q2", "down", "aws")
    assert len(seen) == 2 and all(name not in text for text in rig.notices)


def test_the_inherited_preview_guard_refuses_whatever_the_scripts_would_treat_as_a_preview():
    root = Path(__file__).resolve().parents[3]
    up = (root / "bin" / "cluster-up").read_text()
    down = (root / "bin" / "cluster-down").read_text()
    overrides = (root / "scripts" / "lib" / "system_overrides.sh").read_text()
    assert '"${K3DM_DEPLOY_DRY_RUN:-0}" == "1"' in up and '"${K3DM_DEPLOY_DRY_RUN:-0}" == "1"' in down
    assert '"${DRY_RUN:-0}" == "1"' in overrides and '"${K3DM_DEPLOY_DRY_RUN:-0}" == "1"' in overrides
    for name in ("DRY_RUN", "K3DM_DEPLOY_DRY_RUN"):
        for value in ("", "0", "1", "yes", "true", "2", " 1"):
            scripts_preview = value == "1"
            env = {name: value}
            guard = None
            with pytest.MonkeyPatch.context() as mp:
                mp.delenv("DRY_RUN", raising=False)
                mp.delenv("K3DM_DEPLOY_DRY_RUN", raising=False)
                mp.setenv(name, env[name])
                guard = lifecycle._inherited_preview_text()
            assert (guard is not None) or not scripts_preview, (name, value)
            assert (guard is None) == (value in ("", "0")), (name, value)


def test_a_failed_kill_signal_leaves_no_marker_and_a_retry_sends_again_even_after_a_restart(rig):
    for label in ("events", "api"):
        job_dir = _running_job(rig, "deadbeef" if label == "events" else "feedface")
        signals = []

        def flaky(pid, sig, signals=signals):
            signals.append(pid)
            if len(signals) == 1:
                raise SIGNAL_ERROR

        rig.mp.setattr(wh.os, "killpg", flaky)
        _kill_paths(rig, job_dir)[label]()
        assert signals == [987654] and not (job_dir / "kill_requested").exists(), label
        wh._running_procs.pop(job_dir.name, None)
        (job_dir / "status").write_text("detached")
        rig.mp.setattr(commands, "process_matches", lambda _job: ("ok", {"pid": 4242}))
        code, payload = wh._request_detached_kill(job_dir)
        assert code == 202 and "already_requested" not in payload and len(signals) == 2, label
        assert (job_dir / "kill_requested").is_file()


def test_a_failed_signal_does_not_remove_a_marker_that_an_earlier_kill_wrote(rig):
    job_dir = _running_job(rig)
    (job_dir / "kill_requested").write_text("1.0")
    rig.mp.setattr(wh.os, "killpg", lambda pid, sig: (_ for _ in ()).throw(SIGNAL_ERROR))
    _handle(rig, "kill deadbeef")
    assert (job_dir / "kill_requested").read_text() == "1.0"


@pytest.mark.parametrize("label", ["events", "api"])
def test_a_job_that_exits_during_the_kill_signal_is_recorded_as_killed_not_failed(rig, label):
    job_dir = _running_job(rig)

    def exits_at_once(pid, sig):
        commands.set_status(job_dir, "failed")

    rig.mp.setattr(wh.os, "killpg", exits_at_once)
    _kill_paths(rig, job_dir)[label]()
    assert (job_dir / "status").read_text().strip() == "killed"
    assert (job_dir / "kill_requested").is_file()


@pytest.mark.parametrize("label", ["events", "api"])
def test_a_running_jobs_marker_that_cannot_be_written_does_not_stop_the_kill(rig, label):
    job_dir = _running_job(rig)
    signals = []
    rig.mp.setattr(wh.os, "killpg", lambda pid, sig: signals.append(pid))
    real = Path.write_text

    def refuse(self, *args, **kwargs):
        if self.name == "kill_requested":
            raise PermissionError("read-only")
        return real(self, *args, **kwargs)

    rig.mp.setattr(Path, "write_text", refuse)
    result = _kill_paths(rig, job_dir)[label]()
    assert signals == [987654]
    assert _audit_lines()[-1]["decision"] == "allowed"
    if label == "api":
        assert result[0] == 200


def test_a_detached_marker_that_cannot_be_written_is_still_an_allowed_kill(rig, caplog):
    job_dir = _detached_job(rig)
    signals = []
    rig.mp.setattr(wh.os, "killpg", lambda pid, sig: signals.append(pid))
    real = Path.write_text

    def refuse(self, *args, **kwargs):
        if self.name == "kill_requested":
            raise PermissionError("read-only")
        return real(self, *args, **kwargs)

    rig.mp.setattr(Path, "write_text", refuse)
    with caplog.at_level("ERROR"):
        status, payload = _api(rig, {"action": "kill", "job_id": job_dir.name})
    assert status == 202 and signals == [4242] and "already_requested" not in payload
    assert _line_summary(_audit_lines()) == [("cluster-kill", "allowed", "", "")]
    assert any("kill_requested" in record.getMessage() for record in caplog.records)
    assert not (job_dir / "kill_requested").exists()
    _handle(rig, "kill " + job_dir.name)
    assert signals == [4242, 4242] and _audit_lines()[-1]["decision"] == "allowed"


SURROGATE = chr(0xD800)


@pytest.mark.parametrize("key", ["response_url", "channel_id", "thread_ts", "slack_user_id"])
@pytest.mark.parametrize(("path", "body"), [
    ("/api/v1/cluster", {"action": "down", "provider": "aws"}),
    ("/api/v1/cluster", {"action": "up", "provider": "aws"}),
    ("/api/v1/cluster-resume", {"provider": "aws"}),
    ("/api/v1/argocd-upgrade", {"chart_version": "1.2.3", "stage": "acg"}),
])
def test_text_fields_that_cannot_be_encoded_get_one_audited_400_before_any_job_directory_exists(rig, path, body, key):
    before = _listing(rig)
    lines_before = len(_audit_lines())
    status, payload = _api(rig, {**body, key: SURROGATE}, path=path)
    assert status == 400 and "must be strings" in payload["error"]
    lines = _audit_lines()
    assert len(lines) == lines_before + 1 and (lines[-1]["decision"], lines[-1]["reason"]) == ("denied", "invalid-request")
    assert _listing(rig) == before and rig.started == []


@pytest.mark.parametrize(("path", "body"), [
    ("/api/v1/cluster", {"action": "kill", "job_id": SURROGATE}),
    ("/api/v1/argocd-upgrade", {"chart_version": SURROGATE, "stage": "acg"}),
])
def test_a_job_id_or_chart_version_that_cannot_be_encoded_is_the_same_audited_400(rig, path, body):
    before = _listing(rig)
    status, _payload = _api(rig, body, path=path)
    assert status == 400 and _listing(rig) == before
    assert _line_summary(_audit_lines())[-1][1:3] == ("denied", "invalid-request")


def test_text_fields_with_ordinary_non_ascii_letters_are_still_accepted_as_the_positive_control(rig):
    status, _payload = _api(rig, {"action": "up", "provider": "aws", "response_url": "https://hooks.slack.test/" + chr(0xE9)})
    assert status == 202


NON_ASCII_TAILS = [chr(0x85), chr(0xA0), chr(0xFEFF), chr(0x2028), chr(0x200B), chr(0x1F), chr(0x1C)]


@pytest.mark.parametrize("space", NON_ASCII_TAILS)
@pytest.mark.parametrize("where", ["trailing", "leading"])
@pytest.mark.parametrize(("text", "notice"), [
    ("cluster-down aws", DOWN_UNAVAILABLE), ("cluster-up gcp", UP_USAGE), ("cluster-resume az", None),
])
def test_events_refuse_a_lifecycle_command_with_a_non_ascii_space_or_control_character_at_either_end(rig, text, notice, space, where):
    raw = text + space if where == "trailing" else space + text
    _handle(rig, raw)
    lines = _audit_lines()
    if where == "leading" and space in (chr(0xFEFF), chr(0x200B)):
        assert lines == []
        rig.started.clear()
        rig.notices.clear()
        (policy.AUDIT_DIR / "remote-operator.jsonl").unlink(missing_ok=True)
        assert _events(rig, raw, event_id=f"Ev-invisible-{ord(space)}") == []
        assert _audit_lines() == []
        assert [t for t in rig.started if t[0] in (wh._run_cluster, wh._run_cluster_resume)] == []
        return
    assert len(lines) == 1 and lines[0]["decision"] == "denied", (raw, lines)
    if notice:
        assert rig.notices[-1] == notice

    rig.started.clear()
    rig.notices.clear()
    audit_path = policy.AUDIT_DIR / "remote-operator.jsonl"
    audit_path.unlink(missing_ok=True)
    event_notices = _events(rig, raw, event_id=f"Ev-non-ascii-{where}-{ord(space)}")
    if where == "leading" and space in (chr(0xFEFF), chr(0x200B)):
        assert event_notices == [] and _audit_lines() == []
    else:
        assert event_notices and "does not run from a message" in event_notices[-1]
        assert _audit_lines()[-1]["reason"] == "slash-only"
    assert [t for t in rig.started if t[0] in (wh._run_cluster, wh._run_cluster_resume)] == []
    assert _lifecycle_jobs(rig) == []


@pytest.mark.parametrize("text", ["cluster-down aws\n", "cluster-down aws \t", " cluster-down aws", "cluster-down aws "])
def test_events_still_queue_a_lifecycle_command_with_ascii_space_at_either_end(rig, text):
    _handle(rig, text)
    assert [t[1][1:] for t in rig.started if t[0] is wh._run_cluster] == [("down", "aws")]


def test_events_refuse_ascii_spaced_lifecycle_message(rig):
    notices = _events(rig, " cluster-down aws ")
    assert len(notices) == 1 and "does not run from a message" in notices[0]
    assert [t for t in rig.started if t[0] is wh._run_cluster] == []


@pytest.mark.parametrize("prefix", [chr(0xFEFF), chr(0x200B)])
def test_events_still_ignore_invisible_prefixes(rig, prefix):
    assert _events(rig, prefix + "cluster-down aws") == []
    assert _audit_lines() == []
    assert [t for t in rig.started if t[0] is wh._run_cluster] == []


def test_events_leave_the_text_of_every_other_command_stripped_as_before(rig):
    seen = []
    rig.mp.setattr(wh, "_run_thread_command_guarded", lambda job, text, *a, **k: seen.append(text))
    for raw in ("cluster-refresh aws" + chr(0xA0), "cluster-status" + chr(0x85), chr(0xA0) + "cluster-diagnose"):
        rig.started.clear()
        _events(rig, raw)
    assert seen == ["cluster-refresh aws", "cluster-status", "cluster-diagnose"]


def test_slack_refusal_route_refuses_a_client_supplied_source_command_key_before_the_server_adds_its_own(rig):
    for extra in ("extra", "/cluster-down", ""):
        status, _payload = _api(rig, {**GOOD_REPORT, "_source_command": extra}, path="/api/v1/slack-refusal")
        assert status == 400
    assert _audit_lines() == []
    status, _payload = _api(rig, GOOD_REPORT, path="/api/v1/slack-refusal", headers={"X-K3DM-Source-Command": "/cluster-down"})
    assert status == 200 and len(_audit_lines()) == 1
