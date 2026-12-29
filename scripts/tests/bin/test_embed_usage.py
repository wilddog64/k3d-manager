"""Hermetic tests for the best-effort local Gemini usage ledger."""

import os
import subprocess
import sys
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

