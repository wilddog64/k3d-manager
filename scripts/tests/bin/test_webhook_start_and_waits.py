"""Regressions for webhook startup and bounded subprocess cleanup."""

import json
import importlib.util
import os
import shutil
import signal
import socket
import subprocess
import sys
import time
import threading
from importlib.machinery import SourceFileLoader
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))

from webhook import config, lifecycle, proc  # noqa: E402


def _port():
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        return listener.getsockname()[1]


def _sandbox(tmp_path, port=37991):
    root = tmp_path / "program"
    root.mkdir()
    shutil.copy2(ROOT / "bin/k3dm-webhook", root / "k3dm-webhook")
    shutil.copytree(ROOT / "scripts/lib", root / "scripts/lib")
    job_dir = tmp_path / "jobs"
    run_dir = tmp_path / "run"
    home = tmp_path / "home"
    stub_bin = tmp_path / "stub-bin"
    stub_bin.mkdir()
    security_mark = tmp_path / "security-called"
    security = stub_bin / "security"
    security.write_text(f"#!/bin/sh\nprintf called > {security_mark}\nexit 1\n")
    security.chmod(0o755)
    env = {
        "PATH": f"{stub_bin}:/usr/bin:/bin",
        "HOME": str(home),
        "K3DM_RUN_DIR": str(run_dir),
        "K3DM_JOB_DIR": str(job_dir),
        "K3DM_COMMAND_LEDGER": str(tmp_path / "commands.jsonl"),
        "K3DM_WEBHOOK_PORT": str(port),
        "KUBECONFIG": str(tmp_path / "missing-kubeconfig"),
        "SLACK_SIGNING_SECRET": "test-signing-secret",
        "K3DM_SLACK_ROLE_MAP": "{}",
        "K3DM_PUSHGATEWAY_URL": "http://127.0.0.1:9",
        "K3DM_VECTORDB_PUSHGATEWAY_URL": "http://127.0.0.1:9",
        "PYTHONPATH": str(root / "scripts/lib"),
    }
    assert Path(env["HOME"]) == home and Path(env["K3DM_JOB_DIR"]) == job_dir
    assert Path(env["K3DM_RUN_DIR"]) == run_dir
    return root, env, security_mark


def _running_job(job_dir):
    job = job_dir / "0123abcd"
    job.mkdir(parents=True)
    (job / "status").write_text("running\n")
    (job / "record.json").write_text(json.dumps({"status": "running"}))
    return job


def test_webhook_help_and_unknown_argument_are_side_effect_free(tmp_path):
    root, env, security_mark = _sandbox(tmp_path)
    job = _running_job(Path(env["K3DM_JOB_DIR"]))
    for args, code in ((["--help"], 0), (["--nonsense"], 2)):
        result = subprocess.run([sys.executable, str(root / "k3dm-webhook"), *args],
                                env=env, capture_output=True, text=True, timeout=20)
        assert result.returncode == code
        assert "usage:" in (result.stdout if code == 0 else result.stderr)
        assert (job / "status").read_text().strip() == "running"
        assert not security_mark.exists()
        assert not Path(env["K3DM_RUN_DIR"]).exists()


def test_webhook_refuses_taken_port_before_touching_jobs(tmp_path):
    port = _port()
    root, env, _ = _sandbox(tmp_path, port=port)
    job = _running_job(Path(env["K3DM_JOB_DIR"]))
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", port))
        listener.listen()
        result = subprocess.run([sys.executable, str(root / "k3dm-webhook")],
                                env=env, capture_output=True, text=True, timeout=20)
    assert result.returncode == 1
    assert f"cannot bind port {env['K3DM_WEBHOOK_PORT']} (address already in use), nothing was changed" in result.stderr
    assert (job / "status").read_text().strip() == "running"
    assert not Path(env["K3DM_RUN_DIR"]).exists() and not Path(env["HOME"]).exists()
    assert not (root / ".ask-sandbox").exists()


def test_webhook_positive_control_starts_and_serves_on_a_free_port(tmp_path):
    port = _port()
    root, env, _ = _sandbox(tmp_path, port=port)
    job = _running_job(Path(env["K3DM_JOB_DIR"]))
    process = subprocess.Popen([sys.executable, str(root / "k3dm-webhook")], env=env,
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    try:
        deadline = time.monotonic() + 10
        response = None
        while time.monotonic() < deadline:
            if process.poll() is not None:
                stdout, stderr = process.communicate()
                pytest.fail(f"webhook exited before serving: {stdout}\n{stderr}")
            try:
                from urllib.request import urlopen
                urlopen(f"http://127.0.0.1:{port}/", timeout=0.2)
            except Exception as exc:
                if getattr(exc, "code", None) is not None:
                    response = exc
                    break
                time.sleep(0.05)
            else:
                pytest.fail("unauthenticated root request unexpectedly succeeded")
        assert response is not None
        assert Path(env["K3DM_RUN_DIR"]).is_dir() and (root / ".ask-sandbox").is_dir()
        assert (job / "status").read_text().strip() == "lost"
    finally:
        if process.poll() is None:
            process.terminate()
        try:
            process.wait(timeout=3)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait(timeout=3)


def test_stop_group_does_not_signal_reaped_child(monkeypatch):
    calls = []
    monkeypatch.setattr(proc.os, "waitid", lambda *_args: (_ for _ in ()).throw(ChildProcessError()))
    monkeypatch.setattr(proc.os, "killpg", lambda *args: calls.append(args))
    assert proc.stop_group(73421, 0.01) == 0
    assert calls == []


def test_stop_group_kills_before_reaping(monkeypatch):
    order = []
    monkeypatch.setattr(proc.os, "waitid", lambda *_args: type("Info", (), {"si_pid": 0})())
    monkeypatch.setattr(proc.os, "killpg", lambda _pid, sig: order.append(sig))
    monkeypatch.setattr(proc.os, "waitpid", lambda *_args: order.append("waitpid") or (812, 9))
    monkeypatch.setattr(proc.time, "monotonic", lambda: 0)
    assert proc.stop_group(812, 0) == 9
    assert order == [signal.SIGTERM, signal.SIGKILL, "waitpid"]


def test_stop_group_kills_what_the_ended_leader_leaves(tmp_path):
    ready = tmp_path / "pids"
    # The leader ends on SIGTERM; its child ignores the signal.
    script = ("(trap '' TERM; echo up > \"$READY.child\"; exec sleep 100) & "
              "echo $! > \"$READY\"; wait")
    pid = os.posix_spawn("/bin/bash", ["/bin/bash", "-c", script],
                         {"PATH": "/usr/bin:/bin", "READY": str(ready)}, setsid=True)
    deadline = time.monotonic() + 5
    while not (tmp_path / "pids.child").exists() or not ready.exists() or not ready.read_text().strip():
        assert time.monotonic() < deadline
        time.sleep(0.01)
    child = int(ready.read_text())
    os.kill(child, 0)
    began = time.monotonic()
    assert os.WTERMSIG(proc.stop_group(pid, 10)) == signal.SIGTERM
    assert time.monotonic() - began < 5, "it does not wait for the grace time of an ended leader"
    deadline = time.monotonic() + 2
    while time.monotonic() < deadline:
        try:
            os.kill(child, 0)
        except ProcessLookupError:
            return
        time.sleep(0.02)
    os.kill(child, signal.SIGKILL)
    pytest.fail("the child of the ended leader survived")


def test_make_timeout_stops_ignoring_process_group(monkeypatch, tmp_path):
    ready = tmp_path / "pids"
    script = ("trap '' TERM; sleep 100 & child=$!; echo $child >> \"$READY\"; "
              "echo $$ >> \"$READY\"; wait")
    real_stop = proc.stop_group
    monkeypatch.setattr(lifecycle.proc, "stop_group", lambda pid, _grace: real_stop(pid, 0.2))
    job_dir = tmp_path / "jobs"
    job_dir.mkdir()
    job = job_dir / "deadbeef"
    job.mkdir()
    monkeypatch.setattr(config, "JOB_DIR", job_dir)
    monkeypatch.setattr(lifecycle, "JOB_DIR", job_dir)
    monkeypatch.setattr(lifecycle.commands, "COMMAND_LEDGER", tmp_path / "commands.jsonl")
    child_env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path / "home"),
                 "READY": str(ready), "K3DM_JOB_DIR": str(job_dir),
                 "K3DM_COMMAND_LEDGER": str(tmp_path / "commands.jsonl")}
    monkeypatch.setattr(lifecycle, "_spawn_job", lambda _cmd, _log, **_kwargs:
                        os.posix_spawn("/bin/bash", ["/bin/bash", "-c", script],
                                       child_env, setsid=True))
    monkeypatch.setattr(lifecycle, "_notify_job", lambda *_args: None)
    monkeypatch.setattr(lifecycle, "_redact_secrets", lambda text: text)
    monkeypatch.setattr(lifecycle, "_helpers", {"make_job_lock": __import__("threading").Lock()})
    lock = lifecycle._helpers["make_job_lock"]
    lock.acquire()
    result = {}
    runner = threading.Thread(
        target=lambda: result.setdefault("value", lifecycle._run_make_target(
            "deadbeef", ["test-all"], 4, "tester")))
    # _run_make_target writes its own record before the process starts.
    runner.start()
    deadline = time.monotonic() + 3
    while (not ready.exists() or len(ready.read_text().splitlines()) < 2) and time.monotonic() < deadline:
        time.sleep(0.01)
    assert len(ready.read_text().splitlines()) == 2
    runner.join(5)
    assert not runner.is_alive()
    assert (job / "exit_code").read_text() == "124"
    assert not (job / "status").read_text().strip() == "running"
    assert not lock.locked()
    pids = [int(line) for line in ready.read_text().splitlines() if line.strip()]
    assert len(pids) == 2
    for child_pid in pids:
        deadline = time.monotonic() + 2
        while time.monotonic() < deadline:
            try:
                os.kill(child_pid, 0)
            except ProcessLookupError:
                break
            time.sleep(0.05)
        else:
            pytest.fail(f"process {child_pid} survived the group timeout")


def test_make_wait_treats_reaped_child_as_ended(monkeypatch, tmp_path):
    job_dir = tmp_path / "jobs"
    job_dir.mkdir()
    job = job_dir / "deadbeef"
    job.mkdir()
    monkeypatch.setattr(config, "JOB_DIR", job_dir)
    monkeypatch.setattr(lifecycle, "JOB_DIR", job_dir)
    monkeypatch.setattr(lifecycle.commands, "COMMAND_LEDGER", tmp_path / "commands.jsonl")
    monkeypatch.setattr(lifecycle, "_spawn_job", lambda *_args, **_kwargs: 78341)
    monkeypatch.setattr(lifecycle.os, "waitpid",
                        lambda *_args: (_ for _ in ()).throw(ChildProcessError()))
    monkeypatch.setattr(lifecycle, "_notify_job", lambda *_args: None)
    monkeypatch.setattr(lifecycle, "_redact_secrets", lambda text: text)
    lock = threading.Lock()
    lock.acquire()
    monkeypatch.setattr(lifecycle, "_helpers", {"make_job_lock": lock})
    lifecycle._run_make_target("deadbeef", ["test-all"], 30, "tester")
    assert (job / "status").read_text().strip() == "failed"  # agent-audit: allow assert-removed an unknown result is a failure now; both asserts are replaced, none dropped
    assert (job / "exit_code").read_text() == "1"
    assert not lock.locked()


def test_vectordb_cli_has_help_and_rejects_unknown_without_publishing(tmp_path):
    gateway = socket.create_server(("127.0.0.1", 0))
    gateway.settimeout(0.2)
    url = "http://127.0.0.1:%d" % gateway.getsockname()[1]
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path / "home"),
           "K3DM_VECTORDB_PUSHGATEWAY_URL": url, "K3DM_PUSHGATEWAY_URL": url,
           "K3DM_PROJECTS_LIST": str(tmp_path / "projects.list")}
    script = ROOT / "bin/k3dm-vectordb-metrics"
    for args, code in ((["--help"], 0), (["--nonsense"], 2)):
        result = subprocess.run([sys.executable, str(script), *args], env=env,
                                capture_output=True, text=True, timeout=20)
        assert result.returncode == code
        assert "usage:" in (result.stdout if code == 0 else result.stderr)
        with pytest.raises(TimeoutError):
            gateway.accept()
    gateway.close()


def test_vectordb_publish_positive_control_uses_configured_endpoint(monkeypatch):
    loader = SourceFileLoader("vectordb_metrics_positive_control",
                              str(ROOT / "bin/k3dm-vectordb-metrics"))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    metrics = importlib.util.module_from_spec(spec)
    loader.exec_module(metrics)
    monkeypatch.setenv("K3DM_VECTORDB_PUSHGATEWAY_URL", "http://pushgateway.test")
    requests = []

    class Response:
        status = 200

        def __enter__(self):
            return self

        def __exit__(self, *_args):
            return False

    def urlopen(request, **_kwargs):
        requests.append(request)
        return Response()

    monkeypatch.setattr(metrics.urllib.request, "urlopen", urlopen)
    assert metrics.publish({}) is True
    assert len(requests) == 2
    assert requests[0] == "http://pushgateway.test/-/healthy"
    assert requests[1].full_url == "http://pushgateway.test/metrics/job/k3dm-vectordb"


def test_posix_spawn_capture_removes_temporary_output(tmp_path, monkeypatch):
    loader = SourceFileLoader("webhook_entry_for_timeout", str(ROOT / "bin/k3dm-webhook"))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    wh = importlib.util.module_from_spec(spec)
    loader.exec_module(wh)
    run_dir = tmp_path / "run"
    monkeypatch.setattr(wh, "RUN_DIR", run_dir)
    assert wh.RUN_DIR == run_dir
    output, timed_out = wh._posix_spawn_capture(
        ["/bin/bash", "-c", "trap '' TERM; sleep 100 & child=$!; echo $child; "
         "echo before; wait"], 0.2,
        env={"PATH": "/usr/bin:/bin", "HOME": str(tmp_path / "home")})
    assert timed_out is True and "before" in output
    child_pid = int(output.splitlines()[0])
    deadline = time.monotonic() + 2
    while time.monotonic() < deadline:
        try:
            os.kill(child_pid, 0)
        except ProcessLookupError:
            break
        time.sleep(0.05)
    else:
        pytest.fail(f"captured command child {child_pid} survived the timeout")
    assert list(run_dir.iterdir()) == []
    output, timed_out = wh._posix_spawn_capture(["/bin/echo", "normal"], 2,
                                                env={"PATH": "/usr/bin:/bin"})
    assert (output, timed_out) == ("normal", False)
    assert list(run_dir.iterdir()) == []
    output, timed_out = wh._posix_spawn_capture([str(tmp_path / "missing")], 2,
                                                env={"PATH": "/usr/bin:/bin"})
    assert output.startswith("spawn error:") and timed_out is False
    assert list(run_dir.iterdir()) == []

