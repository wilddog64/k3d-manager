"""Offline tests for the latest test run record."""

import importlib.util
import json
import os
from pathlib import Path
import stat

ROOT = Path(__file__).resolve().parents[3]
import sys
sys.path.insert(0, str(ROOT / "scripts/lib"))
SPEC = importlib.util.spec_from_file_location("test_runs", ROOT / "scripts/lib/test_runs.py")
RUNS = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(RUNS)


def record(missing=False, failed=0):
    stages = {"test", "test-bin"} if missing else {"test", "test-bin", "test-python"}
    parsed = {"completed_stages": stages, "failed": failed, "total": 5,
              "suites": {"suite.bats": {"ok": 5 - failed, "not_ok": failed}}, "failures": []}
    return RUNS.build_record(parsed, 0, ["test", "test-bin", "test-python"], 3, now=100)


def test_write_latest_permissions_previous_and_safe_load(tmp_path, monkeypatch):
    target = tmp_path / "test-runs"
    monkeypatch.setattr(RUNS, "TEST_RUNS_DIR", target)
    assert str(target).startswith(str(tmp_path))
    RUNS.write_latest(record())
    assert stat.S_IMODE(target.stat().st_mode) == 0o700
    assert stat.S_IMODE((target / "latest.json").stat().st_mode) == 0o600
    RUNS.write_latest(record(missing=True))
    assert json.loads((target / "previous.json").read_text())["classification"] == "passed"
    assert RUNS.load_latest(now=100)[0]["classification"] == "incomplete"


def test_missing_stage_classification_and_failures():
    assert record(missing=True)["classification"] == "incomplete"
    assert record(missing=True)["run_complete"] is False
    failed = record(missing=True, failed=1)
    assert failed["classification"] == "failed"
    assert failed["run_complete"] is False


def test_unsafe_files_are_corrupt(tmp_path, monkeypatch):
    target = tmp_path / "test-runs"
    target.mkdir(mode=0o700)
    monkeypatch.setattr(RUNS, "TEST_RUNS_DIR", target)
    valid = record()
    content = json.dumps(valid)
    outside = target / "outside"
    outside.write_text(content)
    outside.chmod(0o600)
    (target / "latest.json").symlink_to(target / "outside")
    # Keep O_NOFOLLOW from masking a regression that removes the lstat safety check.
    real_open = RUNS.os.open
    nofollow = getattr(RUNS.os, "O_NOFOLLOW", 0)
    monkeypatch.setattr(RUNS.os, "open", lambda path, flags, *args, **kwargs:
                        real_open(path, flags & ~nofollow, *args, **kwargs))
    assert RUNS.load_latest() is None
    (target / "latest.json").unlink()
    latest = target / "latest.json"
    latest.write_text(content)
    latest.chmod(0o600)
    loaded = RUNS.load_latest(now=100)
    assert loaded is not None
    assert loaded[0] == valid

    latest.chmod(0o644)
    assert RUNS.load_latest(now=100) is None
    latest.write_text(content + " " * (RUNS.MAX_RECORD_BYTES + 1))
    latest.chmod(0o600)
    assert RUNS.load_latest(now=100) is None
    latest.write_text(content)
    latest.chmod(0o600)
    monkeypatch.setattr(RUNS.os, "getuid", lambda: -123)
    assert RUNS.load_latest(now=100) is None


def test_response_redacts_and_stays_bounded():
    item = record()
    item["failures"] = [{"suite": "bats", "case": str(n), "name": "failed", "reason": "token=secret"}
                        for n in range(100)]
    payload = RUNS.response_payload((item, 1))
    assert "secret" not in json.dumps(payload)
    assert len(json.dumps(payload, separators=(",", ":")).encode()) <= 16 * 1024
