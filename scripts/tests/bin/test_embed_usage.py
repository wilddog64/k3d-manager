"""Hermetic tests for the best-effort local Gemini usage ledger."""

import os
import sqlite3
import subprocess
import sys
import threading
import time
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
from hermes import embed_usage  # noqa: E402


def _stamp(value):
    return datetime.fromisoformat(value).replace(tzinfo=ZoneInfo("America/Los_Angeles")).timestamp()


def test_record_today_and_atomic_multi_process_additions(tmp_path, monkeypatch):
    target = tmp_path / "usage.sqlite"
    monkeypatch.setenv("K3DM_EMBED_USAGE", str(target))
    noon = _stamp("2026-12-28T12:00:00")
    script = (
        "import sys; sys.path.insert(0, 'scripts/lib'); "
        "from hermes.embed_usage import record; "
        f"[record('sent', now={noon!r}) for _ in range(200)]"
    )
    env = os.environ.copy()
    env["K3DM_EMBED_USAGE"] = str(target)
    env["PYTHONPATH"] = str(ROOT / "scripts" / "lib")
    procs = [subprocess.Popen([sys.executable, "-c", script], cwd=ROOT, env=env) for _ in range(2)]
    assert target.parent == tmp_path, "counter fixture must target this test's scratch directory"
    assert all(proc.wait(timeout=20) == 0 for proc in procs)
    assert embed_usage.today(_stamp("2026-12-28T12:00:00"))["sent"] == 400


@pytest.mark.parametrize("first,second", [
    ("2026-12-28T23:59:00", "2026-12-29T00:01:00"),
    ("2026-03-08T23:59:00", "2026-03-09T00:01:00"),
    ("2026-11-01T23:59:00", "2026-11-02T00:01:00"),
])
def test_pacific_day_boundaries(first, second):
    embed_usage.record("sent", now=_stamp(first))
    embed_usage.record("ok", now=_stamp(second))
    assert embed_usage.today(_stamp(first))["sent"] == 1
    assert embed_usage.today(_stamp(first))["ok"] == 0
    assert embed_usage.today(_stamp(second))["ok"] == 1


def test_missing_read_never_creates_file(tmp_path, monkeypatch):
    target = tmp_path / "absent" / "usage.sqlite"
    monkeypatch.setenv("K3DM_EMBED_USAGE", str(target))
    assert target.parent == tmp_path / "absent", "read fixture must target a scratch path"
    assert embed_usage.today() is None
    assert not target.exists()


def test_default_path_uses_scratch_home_when_environment_override_is_absent(tmp_path, monkeypatch):
    monkeypatch.delenv("K3DM_EMBED_USAGE", raising=False)
    monkeypatch.setenv("HOME", str(tmp_path))
    embed_usage.record("sent")
    target = tmp_path / ".cache" / "k3dm" / "embedding-usage.sqlite"
    assert target.parent == tmp_path / ".cache" / "k3dm", "default path must be under scratch HOME"
    assert target.exists()


def test_classifies_quota_names_without_storing_them():
    assert embed_usage.classify(429, "EmbedContentRequestsPerDayPerProjectPerModel-FreeTier") == "day_limit"
    assert embed_usage.classify(429, "EmbedContentRequestsPerMinutePerProject") == "minute_limit"
    assert embed_usage.classify(429, None) == "other_limit"
    assert embed_usage.classify(500, "EmbedContentRequestsPerDay") == "error"


def test_failed_write_is_suppressed_then_retried(tmp_path, monkeypatch, capsys):
    target = tmp_path / "missing-parent" / "usage.sqlite"
    monkeypatch.setenv("K3DM_EMBED_USAGE", str(target))
    target.parent.mkdir()
    target.write_text("not a sqlite database")
    assert target.parent == tmp_path / "missing-parent", "fault fixture must target a scratch path"
    embed_usage.record("sent")
    first = capsys.readouterr().err
    embed_usage.record("ok")
    second = capsys.readouterr().err
    assert first.count("embedding usage counter unavailable") == 1
    assert second == ""
    target.unlink()
    monotonic = [embed_usage.time.monotonic()]
    monkeypatch.setattr(embed_usage.time, "monotonic", lambda: monotonic[0])
    monotonic[0] += 301
    embed_usage.record("error")
    assert capsys.readouterr().err == ""
    assert embed_usage.today()["error"] == 1


def _make_usage_db(target):
    with sqlite3.connect(target) as db:
        db.execute(
            "CREATE TABLE usage(day TEXT, kind TEXT, n INTEGER, updated REAL, "
            "PRIMARY KEY(day, kind))"
        )


def test_busy_records_are_kept_and_written_once(tmp_path, monkeypatch, capsys):
    target = tmp_path / "usage.sqlite"
    monkeypatch.setenv("K3DM_EMBED_USAGE", str(target))
    assert target.parent == tmp_path, "busy fixture must target a scratch path"
    _make_usage_db(target)
    holder = sqlite3.connect(target)
    holder.execute("BEGIN IMMEDIATE")
    started = time.monotonic()
    for _ in range(3):
        embed_usage.record("sent")
    assert time.monotonic() - started < 2
    assert capsys.readouterr().err == ""
    holder.rollback()
    holder.close()
    embed_usage.record("sent")
    assert embed_usage.today()["sent"] == 4
    assert capsys.readouterr().err == ""


def test_many_calls_on_a_busy_database_wait_only_once(tmp_path, monkeypatch):
    target = tmp_path / "usage.sqlite"
    monkeypatch.setenv("K3DM_EMBED_USAGE", str(target))
    assert target.parent == tmp_path, "many-calls fixture must target a scratch path"
    _make_usage_db(target)
    holder = sqlite3.connect(target)
    holder.execute("BEGIN IMMEDIATE")
    started = time.monotonic()
    for _ in range(50):
        embed_usage.record("sent")
    assert time.monotonic() - started < 2
    holder.rollback()
    holder.close()
    embed_usage.record("sent")
    assert embed_usage.today()["sent"] == 51


def test_successful_retry_forgets_kept_counts(tmp_path, monkeypatch):
    target = tmp_path / "usage.sqlite"
    monkeypatch.setenv("K3DM_EMBED_USAGE", str(target))
    assert target.parent == tmp_path, "retry fixture must target a scratch path"
    _make_usage_db(target)
    holder = sqlite3.connect(target)
    holder.execute("BEGIN IMMEDIATE")
    for _ in range(3):
        embed_usage.record("sent", now=_stamp("2026-12-28T12:00:00"))
    holder.rollback()
    holder.close()
    embed_usage.record("sent", now=_stamp("2026-12-28T12:01:00"))
    assert embed_usage.today(_stamp("2026-12-28T12:00:00"))["sent"] == 4
    embed_usage.record("sent", now=_stamp("2026-12-28T12:02:00"))
    assert embed_usage.today(_stamp("2026-12-28T12:00:00"))["sent"] == 5


def test_pending_count_keeps_its_original_day(tmp_path, monkeypatch):
    target = tmp_path / "usage.sqlite"
    monkeypatch.setenv("K3DM_EMBED_USAGE", str(target))
    assert target.parent == tmp_path, "day fixture must target a scratch path"
    _make_usage_db(target)
    holder = sqlite3.connect(target)
    holder.execute("BEGIN IMMEDIATE")
    embed_usage.record("sent", now=_stamp("2026-12-28T23:59:00"))
    holder.rollback()
    holder.close()
    embed_usage.record("ok", now=_stamp("2026-12-29T00:01:00"))
    assert embed_usage.today(_stamp("2026-12-28T12:00:00"))["sent"] == 1
    assert embed_usage.today(_stamp("2026-12-29T12:00:00"))["sent"] == 0
    assert embed_usage.today(_stamp("2026-12-29T12:00:00"))["ok"] == 1


def _exit_writer(target):
    script = (
        "from hermes.embed_usage import record; "
        f"record('sent', now={_stamp('2026-12-28T12:00:00')!r})"
    )
    env = os.environ.copy()
    env["K3DM_EMBED_USAGE"] = str(target)
    env["PYTHONPATH"] = str(ROOT / "scripts" / "lib")
    return subprocess.Popen([sys.executable, "-c", script], cwd=ROOT, env=env, stderr=subprocess.PIPE)


def test_exit_flush_writes_when_lock_is_released(tmp_path):
    target = tmp_path / "usage.sqlite"
    assert target.parent == tmp_path, "exit fixture must target a scratch path"
    _make_usage_db(target)
    holder = sqlite3.connect(target)
    holder.execute("BEGIN IMMEDIATE")
    proc = _exit_writer(target)
    time.sleep(1)
    holder.rollback()
    holder.close()
    _, stderr = proc.communicate(timeout=5)
    assert proc.returncode == 0
    assert stderr == b""
    with sqlite3.connect(target) as db:
        assert db.execute("SELECT n FROM usage WHERE kind='sent'").fetchone()[0] == 1


def test_exit_flush_stops_after_bounded_wait_when_lock_remains(tmp_path):
    target = tmp_path / "usage.sqlite"
    assert target.parent == tmp_path, "bounded exit fixture must target a scratch path"
    _make_usage_db(target)
    holder = sqlite3.connect(target)
    holder.execute("BEGIN IMMEDIATE")
    proc = _exit_writer(target)
    started = time.monotonic()
    _, stderr = proc.communicate(timeout=5)
    elapsed = time.monotonic() - started
    holder.rollback()
    holder.close()
    assert proc.returncode == 0
    assert elapsed < 5
    assert stderr.decode().count("embedding usage counter unavailable: OperationalError") == 1


def test_today_on_busy_database_does_not_disable_next_record(tmp_path, monkeypatch):
    target = tmp_path / "usage.sqlite"
    monkeypatch.setenv("K3DM_EMBED_USAGE", str(target))
    assert target.parent == tmp_path, "read fixture must target a scratch path"
    _make_usage_db(target)
    holder = sqlite3.connect(target)
    holder.execute("BEGIN EXCLUSIVE")
    assert embed_usage.today() is None
    holder.rollback()
    holder.close()
    embed_usage.record("sent")
    assert embed_usage.today()["sent"] == 1


def test_threads_wait_side_by_side_on_a_busy_database(tmp_path, monkeypatch, capsys):
    target = tmp_path / "usage.sqlite"
    monkeypatch.setenv("K3DM_EMBED_USAGE", str(target))
    assert target.parent == tmp_path, "thread fixture must target a scratch path"
    _make_usage_db(target)
    holder = sqlite3.connect(target)
    holder.execute("BEGIN IMMEDIATE")
    waits = []

    def call():
        started = time.monotonic()
        embed_usage.record("sent")
        waits.append(time.monotonic() - started)

    threads = [threading.Thread(target=call) for _ in range(8)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    holder.rollback()
    holder.close()
    assert len(waits) == 8 and max(waits) < 2, waits
    embed_usage.record("sent")
    assert embed_usage.today()["sent"] == 9
    assert capsys.readouterr().err == ""


def test_a_commit_stopped_by_a_reader_is_counted_once(tmp_path, monkeypatch, capsys):
    target = tmp_path / "usage.sqlite"
    monkeypatch.setenv("K3DM_EMBED_USAGE", str(target))
    assert target.parent == tmp_path, "commit fixture must target a scratch path"
    embed_usage.record("ok")
    reader = sqlite3.connect(target)
    reader.execute("BEGIN")
    assert reader.execute("SELECT n FROM usage").fetchone()[0] == 1
    embed_usage.record("sent")
    reader.rollback()
    reader.close()
    assert embed_usage.today()["sent"] == 0
    embed_usage.record("sent")
    assert embed_usage.today()["sent"] == 2
    assert capsys.readouterr().err == ""
