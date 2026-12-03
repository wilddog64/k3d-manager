"""Restart recovery, detached child watch, and identity-safe kill coverage."""

import importlib.util
import json
import os
import sys
import threading
import time
import types
from datetime import datetime, timezone
from importlib.machinery import SourceFileLoader
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
try:
    from webhook import commands as _commands_module
except ImportError:
    import webhook

    _commands_module = types.ModuleType("webhook.commands")

    def _fallback_set_status(job_dir, status, **_fields):
        Path(job_dir, "status").write_text(status)

    _commands_module.set_status = _fallback_set_status
    webhook.commands = _commands_module
    sys.modules["webhook.commands"] = _commands_module
    _COMMANDS_AVAILABLE = False
else:
    _COMMANDS_AVAILABLE = all(hasattr(_commands_module, name) for name in (
        "set_status", "record_pid", "process_start_tv", "process_matches",
    ))
_WEBHOOK = ROOT / "bin" / "k3dm-webhook"
_spec = importlib.util.spec_from_file_location(
    "k3dm_webhook_detached", _WEBHOOK,
    loader=SourceFileLoader("k3dm_webhook_detached", str(_WEBHOOK)),
)
wh = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(wh)
commands = _commands_module if _COMMANDS_AVAILABLE else None


@pytest.fixture
def detached_env(monkeypatch, tmp_path):
    if not _COMMANDS_AVAILABLE:
        pytest.skip("command ledger module is absent on the pre-fix implementation")
    jobs = tmp_path / "jobs"
    ledger = tmp_path / "commands.jsonl"
    jobs.mkdir(mode=0o700)
    monkeypatch.setenv("K3DM_JOB_DIR", str(jobs))
    monkeypatch.setenv("K3DM_COMMAND_LEDGER", str(ledger))
    assert Path(os.environ["K3DM_JOB_DIR"]).resolve() == jobs.resolve()
    assert Path(os.environ["K3DM_COMMAND_LEDGER"]).resolve() == ledger.resolve()
    monkeypatch.setattr(wh, "JOB_DIR", jobs)
    monkeypatch.setattr(commands, "COMMAND_LEDGER", ledger)
    monkeypatch.setattr(wh, "_JOB_OVERLAP_LOCK", threading.RLock())
    monkeypatch.setattr(wh, "_DETACHED_WATCH_EVENT", threading.Event())
    notices = []
    monkeypatch.setattr(wh, "_notify_job", lambda job_id, text: notices.append((job_id, text)))
    return jobs, ledger, notices


def make_job(root, status="running", action="up", provider="aws", pid=1234, started=None, start_tv=(10, 20)):
    job = root / "a1b2c3d4"
    job.mkdir()
    (job / "action").write_text(action)
    if provider:
        (job / "provider").write_text(provider)
    commands.set_status(job, "queued", action=f"cluster-{action}", provider=provider, submitter_role="operator")
    if started is None:
        started = datetime.now(timezone.utc).isoformat()
    pid_data = {"pid": pid, "started_ts": started, "start_tv": list(start_tv)}
    (job / "pid").write_text(json.dumps(pid_data))
    (job / "pid").chmod(0o600)
    if status != "queued":
        commands.set_status(job, status, kind="child", pid=pid)
    return job, pid_data


def test_startup_detaches_matching_child_once_across_two_restarts(detached_env, monkeypatch):
    root, ledger, notices = detached_env
    job, record = make_job(root)
    monkeypatch.setattr(commands, "process_matches", lambda _job: ("ok", record))
    wh._clear_stale_jobs()
    assert (job / "status").read_text() == "detached"
    assert len(notices) == 1 and "still running after a webhook restart" in notices[0][1]
    wh._clear_stale_jobs()
    assert len(notices) == 1
    rows = [json.loads(line) for line in ledger.read_text().splitlines()]
    assert [row["event"] for row in rows].count("detached") == 1


@pytest.mark.parametrize("initial", ["queued", "running"])
def test_startup_loses_jobs_without_matching_identity(detached_env, monkeypatch, initial):
    root, ledger, notices = detached_env
    job, record = make_job(root, status=initial)
    monkeypatch.setattr(commands, "process_matches", lambda _job: ("gone", record))
    wh._clear_stale_jobs()
    assert (job / "status").read_text() == "lost"
    assert "lost" in notices[-1][1] and "Next:" in notices[-1][1]
    lost = [json.loads(line) for line in ledger.read_text().splitlines() if json.loads(line)["event"] == "lost"][-1]
    assert lost["reason"] == "webhook_restart" and lost["pid"] == record["pid"]


def test_uncheckable_identity_is_lost_with_explicit_notice(detached_env, monkeypatch):
    root, ledger, notices = detached_env
    job, record = make_job(root)
    monkeypatch.setattr(commands, "process_matches", lambda _job: ("unavailable", record))
    wh._clear_stale_jobs()
    assert (job / "status").read_text() == "lost"
    assert "could not check whether pid 1234 is still running" in notices[-1][1]
    assert json.loads(ledger.read_text().splitlines()[-1])["reason"] == "identity_unchecked"


def test_watcher_detects_exit_and_emits_redacted_tail_and_next_step(detached_env, monkeypatch):
    root, ledger, notices = detached_env
    job, record = make_job(root, status="detached", action="up", provider="aws")
    (job / "output").write_text("tail secret output")
    monkeypatch.setattr(wh, "_redact_secrets", lambda text: text.replace("secret", "[redacted]"))
    monkeypatch.setattr(commands, "process_matches", lambda _job: ("gone", record))
    wh._watch_detached_tick()
    assert (job / "status").read_text() == "lost"
    assert "cluster-resume aws" in notices[-1][1] and "tail [redacted] output" in notices[-1][1]
    assert "tail secret output" not in notices[-1][1]
    assert json.loads(ledger.read_text().splitlines()[-1])["reason"] == "detached_exit"


def test_watcher_timeout_signals_then_records_timeout_on_exit(detached_env, monkeypatch):
    root, ledger, notices = detached_env
    old = datetime.fromtimestamp(1, timezone.utc).isoformat()
    job, record = make_job(root, status="detached", started=old)
    monkeypatch.setattr(wh, "_detached_timeout", lambda _job: 1)
    monkeypatch.setattr(commands, "process_matches", lambda _job: ("ok", record))
    signals = []
    monkeypatch.setattr(wh.os, "killpg", lambda pid, sig: signals.append((pid, sig)))
    wh._watch_detached_tick(now=100)
    assert signals == [(1234, wh.signal.SIGTERM)]
    deadline = float((job / "timeout_signalled").read_text())
    wh._watch_detached_tick(now=deadline + 1)
    assert signals[-1] == (1234, wh.signal.SIGKILL)
    monkeypatch.setattr(commands, "process_matches", lambda _job: ("gone", record))
    wh._watch_detached_tick(now=deadline + 2)
    assert (job / "status").read_text() == "lost"
    assert json.loads(ledger.read_text().splitlines()[-1])["reason"] == "detached_timeout"


def test_kill_requests_are_identity_checked_and_keep_job_detached(detached_env, monkeypatch):
    root, _ledger, _notices = detached_env
    job, record = make_job(root, status="detached")
    monkeypatch.setattr(commands, "process_matches", lambda _job: ("ok", record))
    signals = []
    monkeypatch.setattr(wh.os, "killpg", lambda pid, sig: signals.append((pid, sig)))
    status, body = wh._request_detached_kill(job)
    assert status == 202 and body == {"status": "detached", "kill_requested": True, "job_id": job.name}
    assert (job / "status").read_text() == "detached" and signals == [(1234, wh.signal.SIGTERM)]
    assert float((job / "kill_requested").read_text()) > 0


@pytest.mark.parametrize(("result", "expected", "message"), [
    ("gone", 409, "pid no longer matches"),
    ("unavailable", 503, "cannot check process identity"),
])
def test_kill_refuses_nonmatching_or_uncheckable_pid(detached_env, monkeypatch, result, expected, message):
    root, _ledger, _notices = detached_env
    job, record = make_job(root, status="detached")
    monkeypatch.setattr(commands, "process_matches", lambda _job: (result, record))
    signals = []
    monkeypatch.setattr(wh.os, "killpg", lambda *args: signals.append(args))
    code, body = wh._request_detached_kill(job)
    assert code == expected and message in body["error"]
    assert signals == [] and not (job / "kill_requested").exists()


def test_kill_requested_exit_becomes_killed_and_watcher_does_not_overwrite_it(detached_env, monkeypatch):
    root, ledger, _notices = detached_env
    job, record = make_job(root, status="detached")
    (job / "kill_requested").write_text("1")
    monkeypatch.setattr(commands, "process_matches", lambda _job: ("gone", record))
    wh._watch_detached_tick()
    assert (job / "status").read_text() == "killed"
    assert json.loads(ledger.read_text().splitlines()[-1])["status"] == "killed"
    wh._watch_detached_tick()
    assert (job / "status").read_text() == "killed"


def test_pid_reuse_does_not_block_or_signal(detached_env, monkeypatch):
    root, _ledger, _notices = detached_env
    job, record = make_job(root, status="running")
    (job / "status").write_text("detached")
    monkeypatch.setattr(commands, "process_start_tv", lambda _pid: ("ok", (10, 21)))
    signals = []
    monkeypatch.setattr(wh.os, "killpg", lambda *args: signals.append(args))
    wh._watch_detached_tick()
    assert (job / "status").read_text() == "lost"
    assert wh._running_cluster_job() is None
    assert signals == []


def test_detached_cluster_and_tier2_jobs_remain_active(detached_env, monkeypatch):
    root, _ledger, _notices = detached_env
    cluster, _record = make_job(root, status="detached", action="up")
    assert wh._running_cluster_job() == (cluster.name, "up")
    tier2 = root / "b1b2b3b4"
    tier2.mkdir()
    (tier2 / "target").write_text("e2e-sandbox")
    (tier2 / "via").write_text("bridge")
    (tier2 / "status").write_text("detached")
    assert wh._active_tier2_job() == (tier2.name, "bridge")


def test_over_age_cluster_job_becomes_lost_with_over_age_reason(detached_env, monkeypatch):
    root, ledger, notices = detached_env
    job, _record = make_job(root, status="queued", action="up", provider="aws")
    old = time.time() - 10
    os.utime(job, (old, old))
    monkeypatch.setattr(wh, "_MAX_JOB_AGE_SECS", 1)
    assert wh._running_cluster_job() is None
    assert (job / "status").read_text() == "lost"
    assert "cluster-resume aws" in notices[-1][1]
    assert json.loads(ledger.read_text().splitlines()[-1])["reason"] == "over_age"


@pytest.mark.parametrize(("action", "provider", "expected"), [
    ("up", "aws", "cluster-resume aws"),
    ("up", "hostinger", "cluster-up hostinger"),
    ("resume", "gcp", "cluster-resume gcp"),
    ("down", "az", "cluster-down az"),
    ("refresh", "hostinger", "cluster-refresh hostinger"),
    ("ask", None, "cluster-status"),
])
def test_lost_notice_next_step_table(detached_env, action, provider, expected):
    root, _ledger, _notices = detached_env
    job = root / "a1b2c3d4"
    job.mkdir()
    (job / "action").write_text(action)
    if provider:
        (job / "provider").write_text(provider)
    wh._lost_notice(job, "webhook_restart", {"pid": 123, "started_ts": "2026-12-02T00:00:00+00:00"})
    assert expected in _notices[-1][1]


@pytest.mark.skipif(sys.platform != "darwin", reason="real libproc API is macOS-only")
@pytest.mark.skipif(not _COMMANDS_AVAILABLE, reason="command ledger module is absent on the pre-fix implementation")
def test_real_libproc_reports_reaped_child_gone():
    pid = os.fork()
    if pid == 0:
        os._exit(0)
    os.waitpid(pid, 0)
    assert commands.process_start_tv(pid) == ("gone", None)
