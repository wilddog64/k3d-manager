import importlib.machinery
import importlib.util
import json
import os
import signal
import sys
import time
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib"))
from hermes import inventory_push

ROOT = Path(__file__).resolve().parents[3]
loader = importlib.machinery.SourceFileLoader("k3dm_hermes_inventory", str(ROOT / "bin" / "k3dm-hermes"))
spec = importlib.util.spec_from_loader("k3dm_hermes_inventory", loader)
k3dm_hermes = importlib.util.module_from_spec(spec)
loader.exec_module(k3dm_hermes)


@pytest.mark.parametrize("raw", ["+360", "3_60", "59", ""])
def test_interval_is_strict_and_disabled_precedes_validation(raw):
    assert inventory_push.configured_interval({"K3DM_HERMES_INVENTORY_INTERVAL_MIN": raw}) == (None, True)
    assert inventory_push.configured_interval({"K3DM_HERMES_INVENTORY_ENABLED": "0",
                                               "K3DM_HERMES_INVENTORY_INTERVAL_MIN": raw}) == (None, False)


@pytest.mark.parametrize("state", [{}, {"inventory_last_attempt": True},
                                    {"inventory_last_attempt": "NaN"},
                                    {"inventory_last_attempt": "Infinity"},
                                    {"inventory_last_attempt": "bad"}])
def test_bad_or_missing_attempt_is_due_even_before_interval(state):
    assert inventory_push.due(state, 1000, 21600)


def test_interval_defaults_and_due_boundary():
    assert inventory_push.configured_interval({}) == (21600, False)
    assert not inventory_push.due({"inventory_last_attempt": 1000}, 22599, 21600)
    assert inventory_push.due({"inventory_last_attempt": 1000}, 22600, 21600)


@pytest.mark.parametrize("runner, expected", [
    (lambda *_a, **_k: 0, "ok"), (lambda *_a, **_k: 3, "failed"),
    (lambda *_a, **_k: (_ for _ in ()).throw(TimeoutError()), "error"),
    (lambda *_a, **_k: (_ for _ in ()).throw(RuntimeError("private output")), "error"),
])
def test_run_records_bounded_result_without_exception_text(tmp_path, runner, expected):
    observed = {}
    def invoke(argv, **kwargs):
        observed.update(argv=argv, **kwargs)
        return runner(argv, **kwargs)
    ticks = iter([2.0, 3.5])
    result = inventory_push.run(tmp_path, 21600, runner=invoke, clock=lambda: next(ticks))
    assert observed["argv"] == [str(tmp_path / "bin/k3dm-component-inventory"), "--push", "--max-age", "21600"]
    assert observed["timeout"] == 120
    assert result["outcome"] == expected
    assert result["duration_seconds"] == 1.5
    assert "output" not in result and "private output" not in json.dumps(result)


def test_run_classifies_subprocess_timeout(tmp_path):
    result = inventory_push.run(tmp_path, 21600,
                                runner=lambda *_a, **_k: (_ for _ in ()).throw(
                                    inventory_push.subprocess.TimeoutExpired("cmd", 120)),
                                clock=lambda: 5)
    assert result["outcome"] == "timeout" and result["rc"] is None


def test_spawn_kills_process_group_on_timeout(tmp_path):
    pidfile = tmp_path / "child.pid"
    script = tmp_path / "parent.sh"
    script.write_text(f"#!/bin/sh\nsleep 30 &\necho $! > '{pidfile}'\nsleep 30\n")
    script.chmod(0o700)
    started = time.monotonic()
    with pytest.raises(inventory_push.subprocess.TimeoutExpired):
        inventory_push._spawn(["/bin/sh", str(script)], tmp_path, 0.5)
    assert time.monotonic() - started < 5
    child_pid = int(pidfile.read_text())
    assert child_pid > 0
    try:
        deadline = time.monotonic() + 2
        while time.monotonic() < deadline:
            try:
                os.kill(child_pid, 0)
            except ProcessLookupError:
                break
            time.sleep(0.05)
        else:
            pytest.fail("background child survived process-group timeout")
    finally:
        try:
            os.kill(child_pid, signal.SIGKILL)
        except ProcessLookupError:
            pass


def test_spawn_discards_tool_streams_and_starts_isolated_session(monkeypatch, tmp_path):
    captured = {}
    class Child:
        pid = 12345
        def wait(self, **_kwargs):
            return 0
    def popen(argv, **kwargs):
        captured.update(argv=argv, **kwargs)
        return Child()
    monkeypatch.setattr(inventory_push.subprocess, "Popen", popen)
    assert inventory_push._spawn(["tool"], tmp_path, 120) == 0
    assert captured["stdout"] is inventory_push.subprocess.DEVNULL
    assert captured["stderr"] is inventory_push.subprocess.DEVNULL
    assert captured["stdin"] is inventory_push.subprocess.DEVNULL
    assert captured["start_new_session"] is True


def test_publish_inventory_persists_attempt_before_runner_and_records_result(tmp_path, monkeypatch):
    state_path = tmp_path / "state.json"
    monkeypatch.delenv("K3DM_HERMES_INVENTORY_ENABLED", raising=False)
    monkeypatch.delenv("K3DM_HERMES_INVENTORY_INTERVAL_MIN", raising=False)
    state = {}
    def runner(argv, **kwargs):
        assert json.loads(state_path.read_text())["inventory_last_attempt"] == 50000
        assert argv[-1] == "21600"
        assert kwargs["timeout"] == 120
        return 0
    k3dm_hermes._publish_inventory(state, state_path, 50000, runner=runner)
    assert state["inventory_last_result"]["outcome"] == "ok"
    assert state["inventory_last_result"]["rc"] == 0
    assert state["inventory_last_result"]["at"] == 50000
    assert inventory_push.due(json.loads(state_path.read_text()), 50001, 21600) is False


def test_crash_like_baseexception_keeps_attempt_persisted(tmp_path, monkeypatch):
    state_path = tmp_path / "state.json"
    monkeypatch.delenv("K3DM_HERMES_INVENTORY_ENABLED", raising=False)
    state = {}
    with pytest.raises(KeyboardInterrupt):
        k3dm_hermes._publish_inventory(
            state, state_path, 70000,
            runner=lambda *_a, **_k: (_ for _ in ()).throw(KeyboardInterrupt()))
    reloaded = json.loads(state_path.read_text())
    assert reloaded["inventory_last_attempt"] == 70000
    assert not inventory_push.due(reloaded, 70001, 21600)


def test_publish_inventory_contains_runner_exception(tmp_path, monkeypatch, capsys):
    monkeypatch.delenv("K3DM_HERMES_INVENTORY_ENABLED", raising=False)
    monkeypatch.delenv("K3DM_HERMES_INVENTORY_INTERVAL_MIN", raising=False)
    state = {}
    k3dm_hermes._publish_inventory(state, tmp_path / "state.json", 60000,
                                   runner=lambda *_a, **_k: (_ for _ in ()).throw(RuntimeError("secret")))
    assert state["inventory_last_result"]["outcome"] == "error"
    logged = capsys.readouterr().err
    assert logged == ""
    assert "secret" not in logged


def test_publish_inventory_contains_unexpected_run_error_without_text(tmp_path, monkeypatch, capsys):
    monkeypatch.delenv("K3DM_HERMES_INVENTORY_ENABLED", raising=False)
    monkeypatch.setattr(inventory_push, "run", lambda *_a, **_k:
                        (_ for _ in ()).throw(RuntimeError("private failure text")))
    state = {}
    k3dm_hermes._publish_inventory(state, tmp_path / "state.json", 61000)
    logged = capsys.readouterr().err
    assert "RuntimeError" in logged
    assert "private failure text" not in logged
    assert "inventory_last_result" not in state


def test_inventory_conftest_isolation_and_poll_positive_control(monkeypatch, tmp_path):
    assert os.environ["K3DM_COMPONENT_INVENTORY_PUSHGATEWAY_URL"] == "http://127.0.0.1:9"
    assert os.environ["XDG_CONFIG_HOME"] == str(tmp_path / ".config")
    assert os.environ["K3DM_HERMES_INVENTORY_ENABLED"] == "0"
    _prepare_poll(monkeypatch)
    calls = []
    monkeypatch.setattr(inventory_push, "_spawn", lambda argv, **kwargs: calls.append(argv) or 0)
    k3dm_hermes._poll_cycle({}, tmp_path / "state.json", now=900000, status_runner=None)
    assert calls == []
    monkeypatch.delenv("K3DM_HERMES_INVENTORY_ENABLED")
    k3dm_hermes._poll_cycle({}, tmp_path / "state.json", now=900001, status_runner=None)
    assert len(calls) == 1


def test_publish_inventory_disabled_silently_and_invalid_notices_once_per_local_day(tmp_path, monkeypatch, capsys):
    monkeypatch.setenv("K3DM_HERMES_INVENTORY_ENABLED", "0")
    state = {}
    k3dm_hermes._publish_inventory(state, tmp_path / "state.json", 100000)
    assert capsys.readouterr().err == ""
    monkeypatch.delenv("K3DM_HERMES_INVENTORY_ENABLED")
    monkeypatch.setenv("K3DM_HERMES_INVENTORY_INTERVAL_MIN", "59")
    now = 1800000000
    k3dm_hermes._publish_inventory(state, tmp_path / "state.json", now)
    first = capsys.readouterr().err
    k3dm_hermes._publish_inventory(state, tmp_path / "state.json", now + 1)
    assert first.count("invalid K3DM_HERMES_INVENTORY_INTERVAL_MIN") == 1
    assert capsys.readouterr().err == ""


def test_poll_conftest_enabled_guard_blocks_real_run(monkeypatch):
    calls = []
    monkeypatch.setattr(inventory_push, "run", lambda *_a, **_k: calls.append(True))
    assert inventory_push.configured_interval() == (None, False)
    assert calls == []


def _prepare_poll(monkeypatch):
    monkeypatch.setattr(k3dm_hermes, "_refresh_index", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_status_due", lambda *_: False)
    monkeypatch.setattr(k3dm_hermes, "_run_cycle", lambda *_a, **_k: ([], None))
    monkeypatch.setattr(k3dm_hermes, "_keychain_secret", lambda *_: "")
    monkeypatch.setattr(k3dm_hermes, "_drain_approvals", lambda *_: [])
    monkeypatch.setattr(k3dm_hermes, "token_expiry_advisory", lambda *_a, **_k: None)
    from hermes import audit
    monkeypatch.setattr(audit, "monthly_audit_advisory", lambda *_a, **_k: None)
    monkeypatch.setattr(k3dm_hermes.pager, "health_events", lambda *_: [])
    monkeypatch.setattr(k3dm_hermes.pager, "security_events", lambda *_: [])
    monkeypatch.setattr(k3dm_hermes.pager, "job_events", lambda *_: [])
    monkeypatch.setattr(k3dm_hermes, "_page", lambda *_: [])
    monkeypatch.setattr(k3dm_hermes, "_file_app_health_bugs", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_status", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_push_kine_metrics", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_push_public_endpoints", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_health_metrics", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_disk_metrics", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_orbstack_metrics", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_orbstack_notice", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_cni_ipam_metrics", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_publish_pr_checks", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_schedule_e2e", lambda *_: None)
    monkeypatch.setattr(k3dm_hermes, "_write_heartbeat_marker", lambda *_: None)

