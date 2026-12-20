"""Bounded timeout and process-group behavior for webhook command capture."""

import os
import signal
import sys
import threading
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

from webhook import proc  # noqa: E402

G = getattr(proc, "_KILL_GRACE_SECONDS", 2)


def _wait_group_gone(pgid, deadline_sec=2.0):
    deadline = time.monotonic() + deadline_sec
    while time.monotonic() < deadline:
        try:
            os.killpg(pgid, 0)
        except ProcessLookupError:
            return True
        except PermissionError:
            pass
        time.sleep(0.05)
    try:
        os.killpg(pgid, 0)
    except ProcessLookupError:
        return True
    except PermissionError:
        pass
    return False


@pytest.fixture
def run_capture(monkeypatch):
    real_spawn = os.posix_spawn
    real_killpg = os.killpg
    real_waitpid = os.waitpid
    children = []

    def recording_spawn(path, argv, env, **kwargs):
        pid = real_spawn(path, argv, env, **kwargs)
        children.append(pid)
        return pid

    monkeypatch.setattr(proc.os, "posix_spawn", recording_spawn)

    def run(script, timeout, env=None):
        result = {}

        def invoke():
            try:
                result["value"] = proc._spawn_capture_text(
                    ["/bin/bash", "-c", script], timeout=timeout, env=env
                )
            except BaseException as exc:  # surfaced in the test thread
                result["error"] = exc

        thread = threading.Thread(target=invoke, daemon=True)
        started = time.monotonic()
        thread.start()
        thread.join(10)
        assert not thread.is_alive(), "spawn helper exceeded watchdog"
        assert "error" not in result, result.get("error")
        return result["value"], time.monotonic() - started

    yield run, children, real_killpg, real_waitpid

    for pid in children:
        try:
            real_killpg(pid, signal.SIGKILL)
        except (ProcessLookupError, OSError):
            pass
        try:
            real_waitpid(pid, os.WNOHANG)
        except ChildProcessError:
            pass


def _ready_script(tmp_path, body):
    ready = tmp_path / "ready"
    return f": > {str(ready)!r}; {body}", ready


def test_timeout_bounds_term_ignoring_child(run_capture, tmp_path):
    run, children, _, _ = run_capture
    script, ready = _ready_script(tmp_path, "trap '' TERM; sleep 30")
    (rc, _output, timed_out), elapsed = run(script, 1)
    assert ready.exists()
    assert elapsed <= 1 + 2 * G + 1
    assert timed_out is True
    assert _wait_group_gone(children[0])
    assert rc == 124


def test_timeout_kills_group_member_that_ignores_term(run_capture, tmp_path):
    run, children, _, _ = run_capture
    ready = tmp_path / "ready"
    script = f"(trap '' TERM; : > {str(ready)!r}; exec sleep 30) & sleep 30"
    (rc, _output, timed_out), elapsed = run(script, 1)
    assert ready.exists()
    assert elapsed <= 1 + 2 * G + 1
    assert timed_out is True
    assert rc == 124
    assert _wait_group_gone(children[0])


def test_timeout_term_honouring_child_returns_promptly(run_capture):
    run, _, _, _ = run_capture
    (rc, _output, timed_out), elapsed = run("sleep 30", 1)
    assert elapsed < 1 + G + 1
    assert timed_out is True
    assert rc == 124


def test_normal_exit_unchanged(run_capture):
    run, _, _, _ = run_capture
    (rc, output, timed_out), elapsed = run("echo hi; exit 3", 10)
    assert rc == 3
    assert "hi" in output
    assert timed_out is False
    assert elapsed < 5


def test_normal_exit_leaves_background_child(run_capture):
    run, children, _, _ = run_capture
    (_rc, _output, timed_out), _elapsed = run("(exec sleep 30) & exit 0", 10)
    assert timed_out is False
    os.killpg(children[0], 0)


def test_timeout_bounded_when_kill_has_no_effect(run_capture, monkeypatch):
    run, _, real_killpg, _ = run_capture
    signals = []
    monkeypatch.setattr(proc.os, "killpg", lambda _pid, sig: signals.append(sig))
    (rc, _output, timed_out), elapsed = run("sleep 30", 1)
    assert elapsed <= 1 + 2 * G + 1
    assert timed_out is True
    assert rc == 124
    assert signals[:2] == [signal.SIGTERM, signal.SIGKILL]
    monkeypatch.setattr(proc.os, "killpg", real_killpg)


def test_timeout_gives_term_handler_its_grace(run_capture):
    run, _, _, _ = run_capture
    (rc, output, timed_out), elapsed = run("trap 'echo cleaned; exit 0' TERM; sleep 30 & wait", 1)
    assert "cleaned" in output
    assert rc == 124
    assert timed_out is True
    assert elapsed < 1 + G + 1
