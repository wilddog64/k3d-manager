"""Offline coverage for quiet prior-art make lookups."""

import importlib.util
from importlib.machinery import SourceFileLoader
import io
import json
import sys
import threading
import types
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
from webhook import config, lifecycle  # noqa: E402

_spec = importlib.util.spec_from_file_location(
    "k3dm_webhook_quiet_lookup", ROOT / "bin" / "k3dm-webhook",
    loader=SourceFileLoader("k3dm_webhook_quiet_lookup", str(ROOT / "bin" / "k3dm-webhook")),
)
wh = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(wh)


class _Thread:
    def __init__(self, **kwargs):
        self.kwargs = kwargs

    def start(self):
        pass


def _post(monkeypatch, tmp_path, body, *, role="reader", thread_class=_Thread, detached_checker=None):
    monkeypatch.setattr(wh, "JOB_DIR", tmp_path)
    monkeypatch.setattr(config, "JOB_DIR", tmp_path)
    if not hasattr(wh, "_JOB_OVERLAP_LOCK"):
        monkeypatch.setattr(wh, "_JOB_OVERLAP_LOCK", threading.RLock())
    if not hasattr(wh, "_MAKE_JOB_LOCK"):
        monkeypatch.setattr(wh, "_MAKE_JOB_LOCK", threading.Lock())
    if not hasattr(wh, "_QUIET_LOOKUP_SLOTS"):
        monkeypatch.setattr(wh, "_QUIET_LOOKUP_SLOTS", threading.BoundedSemaphore(2), raising=False)
    monkeypatch.setattr(wh, "_detached_make_job", detached_checker or (lambda: None))
    monkeypatch.setattr(wh, "threading", types.SimpleNamespace(Thread=thread_class))
    encoded = json.dumps(body).encode()
    handler = object.__new__(wh._Handler)
    handler.path = "/api/v1/make"
    handler.headers = {"Content-Length": str(len(encoded))}
    handler.rfile = io.BytesIO(encoded)
    handler._auth = lambda: True
    handler._token_role = role
    result = []
    handler._json = lambda status, payload: result.append((status, payload))
    handler.do_POST()
    return result[0]


@pytest.mark.parametrize("quiet", [None, "true", 1, 0])
def test_quiet_requires_a_boolean_before_help(monkeypatch, tmp_path, quiet):
    status, payload = _post(monkeypatch, tmp_path, {"target": "help", "quiet": quiet})
    assert (status, payload) == (400, {"error": "quiet must be true or false"})


@pytest.mark.parametrize("body", [
    {"target": "fix-list", "quiet": True},
    {"target": "help", "quiet": True},
    {"target": "", "quiet": True},
    {"target": "find-similar-docs", "args": {"Q": "prior art"}, "quiet": True, "notify_route": ""},
    {"target": "find-similar-docs", "args": {"Q": "prior art"}, "quiet": True, "channel_id": ""},
    {"target": "find-similar-docs", "args": {"Q": "prior art"}, "quiet": True, "thread_ts": ""},
    {"target": "find-similar-docs", "args": {"Q": "prior art"}, "quiet": True, "response_url": ""},
])
def test_quiet_rejects_other_targets_and_any_routing_key(monkeypatch, tmp_path, body):
    status, payload = _post(monkeypatch, tmp_path, body)
    assert (status, payload) == (400, {"error": "quiet is only for find-similar-docs without Slack routing"})


def test_quiet_lookup_bypasses_make_lock_and_records_marker(monkeypatch, tmp_path):
    lock = threading.Lock()
    lock.acquire()
    monkeypatch.setattr(wh, "_JOB_OVERLAP_LOCK", threading.RLock())
    monkeypatch.setattr(wh, "_MAKE_JOB_LOCK", lock)
    status, payload = _post(monkeypatch, tmp_path, {
        "target": "find-similar-docs", "args": {"Q": "prior art", "FORMAT": "json"}, "quiet": True,
    })
    assert status == 202
    job = tmp_path / payload["job_id"]
    assert (job / "quiet").is_file()
    assert (job / "status").read_text() == "queued"
    assert not any((job / name).exists() for name in (
        "response_url", "thread_ts", "channel_id", "notify_route", "thread_source",
    ))
    assert lock.locked()
    lock.release()


def test_quiet_capacity_and_setup_failure_release(monkeypatch, tmp_path):
    slots = threading.BoundedSemaphore(2)
    monkeypatch.setattr(wh, "_QUIET_LOOKUP_SLOTS", slots, raising=False)
    slots.acquire()
    slots.acquire()
    status, payload = _post(monkeypatch, tmp_path, {
        "target": "find-similar-docs", "args": {"Q": "prior art"}, "quiet": True,
    })
    assert (status, payload) == (409, {"error": "quiet lookup capacity reached"})
    slots.release()
    slots.release()

    class _FailingThread:
        def __init__(self, **kwargs):
            pass

        def start(self):
            raise RuntimeError("thread start failed")

    monkeypatch.setattr(wh, "threading", types.SimpleNamespace(Thread=_FailingThread))
    with pytest.raises(RuntimeError, match="thread start failed"):
        _post(monkeypatch, tmp_path, {
            "target": "find-similar-docs", "args": {"Q": "prior art"}, "quiet": True,
        }, thread_class=_FailingThread)
    assert slots.acquire(blocking=False)
    assert slots.acquire(blocking=False)
    slots.release()
    slots.release()


def test_detached_quiet_job_does_not_block_normal_job(monkeypatch, tmp_path):
    job = tmp_path / "a1b2c3d4"
    job.mkdir()
    (job / "status").write_text("detached")
    (job / "quiet").touch()
    monkeypatch.setattr(wh, "JOB_DIR", tmp_path)
    assert wh._detached_make_job() is None


def test_normal_make_still_obeys_lock_and_ignores_detached_quiet_job(monkeypatch, tmp_path):
    detached = tmp_path / "a1b2c3d4"
    detached.mkdir()
    (detached / "target").write_text("find-similar-docs")
    (detached / "status").write_text("detached")
    (detached / "quiet").touch()
    monkeypatch.setattr(wh, "_JOB_OVERLAP_LOCK", threading.RLock())
    lock = threading.Lock()
    lock.acquire()
    monkeypatch.setattr(wh, "_MAKE_JOB_LOCK", lock)
    status, payload = _post(
        monkeypatch, tmp_path, {"target": "fix-list"}, detached_checker=wh._detached_make_job,
    )
    assert (status, payload) == (409, {"error": "a /k3dm job is already running"})
    assert lock.locked()


def test_notify_job_returns_before_slack_or_delivery_record(monkeypatch, tmp_path):
    job = tmp_path / "a1b2c3d4"
    job.mkdir()
    (job / "quiet").touch()
    monkeypatch.setattr(wh, "JOB_DIR", tmp_path)
    calls = []
    monkeypatch.setattr(wh, "_record_notification_delivery", lambda *args, **kwargs: calls.append(args), raising=False)
    monkeypatch.setattr(wh, "_post_slack_bot", lambda *args, **kwargs: calls.append(args))
    assert wh._notify_job(job.name, "should stay quiet") is False
    assert calls == []


def test_stale_quiet_job_does_not_post_through_real_notify_job(monkeypatch, tmp_path):
    job = tmp_path / "a1b2c3d4"
    job.mkdir()
    (job / "quiet").touch()
    (job / "target").write_text("find-similar-docs")
    (job / "status").write_text("queued")
    monkeypatch.setattr(wh, "JOB_DIR", tmp_path)
    monkeypatch.setattr(config, "JOB_DIR", tmp_path)
    monkeypatch.setattr(wh, "SLACK_BOT_TOKEN", "test-token")
    monkeypatch.setattr(wh, "SLACK_CHANNEL_ID", "CDEFAULT1")
    posts = []
    monkeypatch.setattr(wh, "_post_slack_bot", lambda *args, **kwargs: posts.append(args))
    wh._clear_stale_jobs()
    assert (job / "status").read_text() == "lost"
    assert posts == []


def test_quiet_status_output_keeps_json_over_2000_chars(monkeypatch, tmp_path):
    job = tmp_path / "a1b2c3d4"
    job.mkdir()
    (job / "quiet").touch()
    (job / "status").write_text("success")
    (job / "target").write_text("find-similar-docs")
    docs = [{"score": 0.9, "path": f"docs/{i}", "title": "x" * 110, "url": "https://example.test"} for i in range(12)]
    (job / "make.log").write_text(json.dumps(docs, indent=2))
    (job / "exit_code").write_text("0")
    monkeypatch.setattr(wh, "JOB_DIR", tmp_path)
    monkeypatch.setattr(config, "JOB_DIR", tmp_path)
    handler = object.__new__(wh._Handler)
    handler.path = "/api/v1/status/a1b2c3d4"
    handler.headers = {}
    handler._auth = lambda: True
    handler._token_role = "reader"
    result = []
    handler._json = lambda status, payload: result.append((status, payload))
    handler.do_GET()
    assert result[0][0] == 200, result[0]
    assert len(result[0][1]["output"]) > 2000
    assert json.loads(result[0][1]["output"]) == docs


def test_lifecycle_quiet_skips_notifications_timer_and_releases_quiet_slot(monkeypatch, tmp_path):
    job = tmp_path / "a1b2c3d4"
    job.mkdir()
    monkeypatch.setattr(lifecycle, "JOB_DIR", tmp_path)
    notices = []
    lifecycle._notify_job = lambda *args: notices.append(args)
    def spawn(cmd, output, cwd=None, env=None):
        Path(output).write_text("[]")
        return lifecycle.os.posix_spawn("/usr/bin/true", ["true"], dict(env or {}))

    lifecycle._spawn_job = spawn
    slot_released = []
    lifecycle._helpers = {"make_job_lock": threading.Lock(), "quiet_lookup_slots": types.SimpleNamespace(release=lambda: slot_released.append(True))}
    timers = []
    monkeypatch.setattr(lifecycle.threading, "Timer", lambda *args, **kwargs: timers.append(args))
    monkeypatch.setattr(lifecycle.os, "waitpid", lambda pid, flags: (pid, 0))
    monkeypatch.setattr(lifecycle.os, "WIFEXITED", lambda status: True)
    monkeypatch.setattr(lifecycle.os, "WEXITSTATUS", lambda status: 0)
    monkeypatch.setattr(lifecycle.commands, "record_pid", lambda *args, **kwargs: None)
    monkeypatch.setattr(lifecycle.commands, "set_status", lambda *args, **kwargs: None)
    lifecycle._run_make_target(job.name, ["find-similar-docs", "Q=prior art"], 10, "reader", quiet=True)
    assert notices == []
    assert timers == []
    assert slot_released == [True]


def test_lifecycle_normal_job_keeps_notifications_timer_and_make_lock(monkeypatch, tmp_path):
    job = tmp_path / "a1b2c3d5"
    job.mkdir()
    monkeypatch.setattr(lifecycle, "JOB_DIR", tmp_path)
    notices = []
    lifecycle._notify_job = lambda *args: notices.append(args)

    def spawn(cmd, output, cwd=None, env=None):
        Path(output).write_text("[]")
        return 321

    lifecycle._spawn_job = spawn
    lock = threading.Lock()
    lock.acquire()
    lifecycle._helpers = {"make_job_lock": lock, "quiet_lookup_slots": threading.BoundedSemaphore(2)}
    timers = []
    monkeypatch.setattr(lifecycle.threading, "Timer", lambda *args, **kwargs: types.SimpleNamespace(
        daemon=False, start=lambda: timers.append(args), cancel=lambda: None,
    ))
    monkeypatch.setattr(lifecycle.os, "waitpid", lambda pid, flags: (pid, 0))
    monkeypatch.setattr(lifecycle.os, "WIFEXITED", lambda status: True)
    monkeypatch.setattr(lifecycle.os, "WEXITSTATUS", lambda status: 0)
    monkeypatch.setattr(lifecycle.commands, "record_pid", lambda *args, **kwargs: None)
    monkeypatch.setattr(lifecycle.commands, "set_status", lambda *args, **kwargs: None)
    lifecycle._run_make_target(job.name, ["fix-list"], 10, "reader")
    assert len(notices) == 2
    assert len(timers) == 1
    assert not lock.locked()


def test_lifecycle_quiet_spawn_failure_releases_slot_not_make_lock(monkeypatch, tmp_path):
    job = tmp_path / "a1b2c3d6"
    job.mkdir()
    monkeypatch.setattr(lifecycle, "JOB_DIR", tmp_path)
    lock = threading.Lock()
    lock.acquire()
    slots = threading.BoundedSemaphore(2)
    slots.acquire()
    lifecycle._helpers = {"make_job_lock": lock, "quiet_lookup_slots": slots}
    lifecycle._notify_job = lambda *_args: pytest.fail("quiet job notified")
    lifecycle._spawn_job = lambda *_args, **_kwargs: (_ for _ in ()).throw(RuntimeError("spawn failed"))
    with pytest.raises(RuntimeError, match="spawn failed"):
        lifecycle._run_make_target(job.name, ["find-similar-docs", "Q=prior art"], 10, "reader", quiet=True)
    assert lock.locked()
    assert slots.acquire(blocking=False)
    assert slots.acquire(blocking=False)
    slots.release()
    slots.release()

