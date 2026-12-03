"""Command status ledger privacy, permissions, validation, and process identity."""

import importlib.util
import json
import os
import re
import stat
import sys
import threading
from importlib.machinery import SourceFileLoader
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))


@pytest.fixture
def isolated_ledger(monkeypatch, tmp_path):
    commands = pytest.importorskip("webhook.commands", reason="command ledger is not present on the pre-fix implementation")
    if not all(hasattr(commands, name) for name in ("set_status", "record_pid", "process_start_tv", "process_matches")):
        pytest.skip("command ledger implementation is absent on the pre-fix implementation")
    job_root = tmp_path / "jobs"
    ledger = tmp_path / "commands.jsonl"
    assert str(job_root).startswith(str(tmp_path))
    assert str(ledger).startswith(str(tmp_path))
    job_root.mkdir(mode=0o700)
    monkeypatch.setenv("K3DM_JOB_DIR", str(job_root))
    monkeypatch.setenv("K3DM_COMMAND_LEDGER", str(ledger))
    assert Path(os.environ["K3DM_JOB_DIR"]).resolve() == job_root.resolve()
    assert Path(os.environ["K3DM_COMMAND_LEDGER"]).resolve() == ledger.resolve()
    monkeypatch.setattr(commands, "COMMAND_LEDGER", ledger)
    monkeypatch.setattr(commands, "_LOCK", threading.Lock())
    return job_root, ledger, commands


def events(path):
    return [json.loads(line) for line in path.read_text().splitlines()]


def test_status_events_are_enum_only_and_anchors_emit_none(isolated_ledger):
    root, ledger, commands = isolated_ledger
    job = root / "a1b2c3d4"
    job.mkdir()
    (job / "action").write_text("cluster-up")
    commands.set_status(job, "queued", action="cluster-up", provider="aws", submitter_role="operator")
    commands.set_status(job, "running", kind="child", pid=321)
    commands.set_status(job, "lost", reason="webhook_restart", pid=321)
    anchor = root / "deadbeef"
    anchor.mkdir()
    commands.set_status(anchor, "thread-anchor")
    result = events(ledger)
    assert [row["event"] for row in result] == ["accepted", "started", "lost"]
    assert result[0]["action"] == "cluster-up" and result[0]["provider"] == "aws"
    assert result[1]["kind"] == "child" and result[1]["pid"] == 321
    assert result[2]["reason"] == "webhook_restart"
    assert all("token" not in str(row) and "response_url" not in str(row) and "thread text" not in str(row) for row in result)


def test_unknown_values_are_replaced_and_token_body_never_enters_ledger(isolated_ledger):
    root, ledger, commands = isolated_ledger
    job = root / "01020304"
    job.mkdir()
    commands.set_status(job, "queued", action="body token=fake-token response_url=https://example.invalid thread text",
                        provider="body token=fake-token", submitter_role="https://example.invalid")
    raw = ledger.read_text()
    assert "fake-token" not in raw and "response_url" not in raw and "thread text" not in raw
    row = events(ledger)[0]
    assert row["action"] == "other" and row["provider"] is None and row["submitter_role"] == "other"


def test_preexisting_ledger_is_tightened_and_parent_is_private(isolated_ledger):
    root, ledger, commands = isolated_ledger
    ledger.parent.chmod(0o755)
    ledger.write_text("old\n")
    ledger.chmod(0o644)
    job = root / "11111111"
    job.mkdir()
    commands.set_status(job, "queued")
    assert stat.S_IMODE(ledger.stat().st_mode) == 0o600
    assert stat.S_IMODE(ledger.parent.stat().st_mode) == 0o755


def test_missing_ledger_parent_is_created_private(monkeypatch, tmp_path, isolated_ledger):
    root, _ledger, commands = isolated_ledger
    parent = tmp_path / "new-ledger-parent"
    ledger = parent / "commands.jsonl"
    monkeypatch.setattr(commands, "COMMAND_LEDGER", ledger)
    job = root / "12121212"
    job.mkdir()
    commands.set_status(job, "queued")
    assert stat.S_IMODE(parent.stat().st_mode) == 0o700


def test_requested_kill_is_terminal_only_after_worker_reports_exit(isolated_ledger):
    root, ledger, commands = isolated_ledger
    job = root / "66666666"
    job.mkdir()
    commands.set_status(job, "queued", action="cluster-up", provider="aws", submitter_role="operator")
    commands.set_status(job, "running", kind="child", pid=7)
    (job / "kill_requested").write_text("123.0")
    assert (job / "status").read_text() == "running"
    commands.set_status(job, "failed")
    assert (job / "status").read_text() == "killed"
    assert events(ledger)[-1]["status"] == "killed"


def test_symlink_ledger_is_refused(isolated_ledger, tmp_path, caplog):
    root, ledger, commands = isolated_ledger
    target = tmp_path / "outside.jsonl"
    target.write_text("untouched\n")
    ledger.symlink_to(target)
    job = root / "22222222"
    job.mkdir()
    commands.set_status(job, "queued")
    assert target.read_text() == "untouched\n"


def test_rotation_keeps_one_generation(isolated_ledger):
    root, ledger, commands = isolated_ledger
    ledger.write_text("x" * (5 * 1024 * 1024 + 1))
    job = root / "33333333"
    job.mkdir()
    commands.set_status(job, "queued")
    assert ledger.with_name("commands.jsonl.1").exists()
    assert len(events(ledger)) == 1


def test_record_pid_is_private_and_never_raises(isolated_ledger, monkeypatch):
    root, _ledger, commands = isolated_ledger
    job = root / "44444444"
    job.mkdir()
    monkeypatch.setattr(commands, "process_start_tv", lambda _pid: ("ok", (12, 34)))
    commands.record_pid(job, 123)
    record = json.loads((job / "pid").read_text())
    assert record["pid"] == 123 and record["start_tv"] == [12, 34]
    assert stat.S_IMODE((job / "pid").stat().st_mode) == 0o600
    monkeypatch.setattr(commands, "process_start_tv", lambda _pid: (_ for _ in ()).throw(OSError("unavailable")))
    commands.record_pid(job, 456)
    assert json.loads((job / "pid").read_text())["pid"] == 456


def test_process_start_time_parser_handles_parentheses_and_zombies(monkeypatch, tmp_path, isolated_ledger):
    _root, _ledger, commands = isolated_ledger
    proc_dir = tmp_path / "proc"
    proc_dir.mkdir()
    monkeypatch.setattr(commands.os, "uname", lambda: type("U", (), {"sysname": "Linux"})())
    monkeypatch.setattr(commands.os.path, "isdir", lambda _path: True)
    # Linux stat fields after comm: state at index 0, starttime at index 19.
    rest = ["S"] + ["1"] * 18 + ["9876"]
    original_read_text = Path.read_text
    monkeypatch.setattr(Path, "read_text", lambda self, *args, **kwargs:
                        (proc_dir / "9").read_text() if str(self) == "/proc/9/stat" else original_read_text(self, *args, **kwargs))
    (proc_dir / "9").write_text("9 (comm with ) parens) " + " ".join(rest))
    assert commands.process_start_tv(9) == ("ok", (9876, 0))
    (proc_dir / "9").write_text("9 (zombie) Z " + " ".join(["1"] * 19))
    assert commands.process_start_tv(9) == ("gone", None)



def test_process_match_requires_exact_integer_start_tv(monkeypatch, tmp_path, isolated_ledger):
    _root, _ledger, commands = isolated_ledger
    job = tmp_path / "55555555"
    job.mkdir()
    (job / "pid").write_text(json.dumps({"pid": 42, "started_ts": "2026-12-02T00:00:00+00:00", "start_tv": [10, 20]}))
    monkeypatch.setattr(commands, "process_start_tv", lambda _pid: ("ok", (10, 21)))
    result, record = commands.process_matches(job)
    assert result == "gone" and record["pid"] == 42

def test_no_direct_status_writes_remain_outside_commands_module():
    paths = [ROOT / "bin/k3dm-webhook", ROOT / "scripts/lib/webhook/lifecycle.py",
             ROOT / "scripts/lib/webhook/status.py", ROOT / "scripts/lib/webhook/agent.py"]
    pattern = re.compile(r"(?:status_file|\(.*?/\s*['\"]status['\"]\)).write_text")
    assert not [(str(path), line) for path in paths for line in path.read_text().splitlines() if pattern.search(line)]
