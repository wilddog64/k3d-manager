"""Make-job lock is released when handler-side setup fails."""

import importlib.util
import io
import json
import sys
import threading
import types
from importlib.machinery import SourceFileLoader
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
from webhook import config  # noqa: E402

_WEBHOOK = ROOT / "bin" / "k3dm-webhook"
_spec = importlib.util.spec_from_file_location(
    "k3dm_webhook_make_lock_release", _WEBHOOK,
    loader=SourceFileLoader("k3dm_webhook_make_lock_release", str(_WEBHOOK)),
)
wh = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(wh)


class _NoopThread:
    started = 0

    def __init__(self, **_kwargs):
        pass

    def start(self):
        type(self).started += 1


@pytest.fixture
def isolated(monkeypatch, tmp_path):
    (tmp_path / "job").mkdir()
    monkeypatch.setenv("K3DM_COMMAND_LEDGER", str(tmp_path / "commands.jsonl"))
    monkeypatch.setattr(wh, "JOB_DIR", tmp_path)
    monkeypatch.setattr(config, "JOB_DIR", tmp_path)
    monkeypatch.setattr(wh.commands, "COMMAND_LEDGER", tmp_path / "commands.jsonl")
    monkeypatch.setattr(wh, "_MAKE_JOB_LOCK", threading.Lock())
    monkeypatch.setattr(wh, "_JOB_OVERLAP_LOCK", threading.RLock())
    monkeypatch.setattr(wh, "_detached_make_job", lambda: None)
    monkeypatch.setattr(wh, "_notify_job", lambda *_args, **_kwargs: None)
    monkeypatch.setattr(wh, "_start_bot_thread", lambda *_args, **_kwargs: None)
    monkeypatch.setattr(wh, "_thread_ts_for_job", lambda _job: None)
    monkeypatch.setattr(wh, "_role_allows", lambda *_args: True)
    monkeypatch.setattr(wh, "_run_make_target", lambda *_args, **_kwargs: None)
    monkeypatch.setattr(wh, "threading", types.SimpleNamespace(Thread=_NoopThread))
    _NoopThread.started = 0
    assert wh.JOB_DIR == tmp_path
    assert wh.commands.COMMAND_LEDGER == tmp_path / "commands.jsonl"
    assert not wh._MAKE_JOB_LOCK.locked()
    assert wh._start_bot_thread.__name__ == "<lambda>"
    assert wh._notify_job.__name__ == "<lambda>"
    return wh._MAKE_JOB_LOCK


def _post(monkeypatch, body, *, thread_class=None):
    encoded = json.dumps(body).encode()
    handler = object.__new__(wh._Handler)
    handler.path = "/api/v1/make"
    handler.headers = {"Content-Length": str(len(encoded))}
    handler.rfile = io.BytesIO(encoded)
    handler._auth = lambda: True
    handler._token_role = "reader"
    result = []
    handler._json = lambda status, payload: result.append((status, payload))
    monkeypatch.setattr(wh, "threading", types.SimpleNamespace(Thread=thread_class or _NoopThread))
    handler.do_POST()
    return result[0]


def _http(monkeypatch, *, body=None, thread_class=None):
    return _post(monkeypatch, body or {"target": "test-all"}, thread_class=thread_class)


def _slack():
    wh._handle_thread_command("job", "k3dm test-all", "admin", "C1")


def test_http_make_releases_lock_when_job_setup_raises(isolated, monkeypatch):
    lock = isolated
    original = wh.commands.set_status
    monkeypatch.setattr(wh.commands, "set_status", lambda *_args, **_kwargs: (_ for _ in ()).throw(OSError("disk full")))
    with pytest.raises(OSError, match="disk full"):
        _http(monkeypatch)
    assert not lock.locked()
    monkeypatch.setattr(wh.commands, "set_status", original)
    assert _http(monkeypatch)[0] == 202


def test_http_make_releases_lock_when_thread_start_raises(isolated, monkeypatch):
    lock = isolated

    class FailingThread:
        def __init__(self, **_kwargs):
            pass

        def start(self):
            raise RuntimeError("can't start new thread")

    with pytest.raises(RuntimeError, match="can't start new thread"):
        _http(monkeypatch, thread_class=FailingThread)
    assert not lock.locked()
    assert _http(monkeypatch)[0] == 202


def test_http_make_releases_lock_when_bot_thread_post_raises(isolated, monkeypatch):
    lock = isolated
    monkeypatch.setattr(wh, "SLACK_BOT_TOKEN", "test")
    monkeypatch.setattr(wh, "_start_bot_thread", lambda *_args, **_kwargs: (_ for _ in ()).throw(OSError("slack down")))
    with pytest.raises(OSError, match="slack down"):
        _http(monkeypatch, body={"target": "test-all", "channel_id": "C1"})
    assert not lock.locked()


def test_http_make_success_keeps_lock_held_for_the_worker(isolated, monkeypatch):
    lock = isolated
    assert _http(monkeypatch)[0] == 202
    assert lock.locked()
    assert _http(monkeypatch) == (409, {"error": "a /k3dm job is already running"})


def test_http_make_409_path_does_not_release_a_lock_it_never_acquired(isolated, monkeypatch):
    lock = isolated
    lock.acquire()
    assert _http(monkeypatch) == (409, {"error": "a /k3dm job is already running"})
    assert lock.locked()


def test_slack_k3dm_releases_lock_when_job_setup_raises(isolated, monkeypatch):
    lock = isolated
    original = wh.commands.set_status
    monkeypatch.setattr(wh.commands, "set_status", lambda *_args, **_kwargs: (_ for _ in ()).throw(OSError("disk full")))
    with pytest.raises(OSError, match="disk full"):
        _slack()
    assert not lock.locked()
    monkeypatch.setattr(wh.commands, "set_status", original)
    _slack()
    assert _NoopThread.started == 1


@pytest.mark.parametrize("failure", ["thread_start", "notify"])
def test_slack_k3dm_releases_lock_after_with_block_when_thread_start_or_notify_raises(isolated, monkeypatch, failure):
    lock = isolated
    if failure == "thread_start":
        class FailingThread:
            def __init__(self, **_kwargs):
                pass

            def start(self):
                raise RuntimeError("thread start failed")

        monkeypatch.setattr(wh, "threading", types.SimpleNamespace(Thread=FailingThread))
        expected = RuntimeError
    else:
        real_notify = wh._notify_job

        def failing_notify(_job, message):
            if "queued" in message:
                raise OSError("notify failed")
            return real_notify(_job, message)

        monkeypatch.setattr(wh, "_notify_job", failing_notify)
        expected = OSError
    with pytest.raises(expected):
        _slack()
    assert not lock.locked()
    monkeypatch.setattr(wh, "_notify_job", lambda *_args, **_kwargs: None)
    monkeypatch.setattr(wh, "threading", types.SimpleNamespace(Thread=_NoopThread))
    _NoopThread.started = 0
    _slack()
    assert _NoopThread.started == 1


def test_slack_k3dm_success_keeps_lock_held_and_second_request_is_refused(isolated, monkeypatch):
    lock = isolated
    _slack()
    assert _NoopThread.started == 1
    assert lock.locked()
    notices = []
    monkeypatch.setattr(wh, "_notify_job", lambda _job, message: notices.append(message))
    _slack()
    assert notices == ["⚠️ A `/k3dm` job is already running"]
    assert _NoopThread.started == 1
    assert lock.locked()
