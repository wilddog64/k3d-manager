import importlib.util
import json
import os
import subprocess
import sys
from datetime import datetime, timedelta, timezone
from importlib.machinery import SourceFileLoader
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
import papercut
import papercut_display


def _record(index, tool="make", sub="", cat="no-such-target", sig="", ts=None):
    return papercut.build_record(v=1, ts=ts or "2026-12-14T10:00:{:02d}Z".format(index % 60), source="skill", repo="k3d-manager",
                                 tool=tool, sub=sub, cat=cat, exit=1, n=1, sig=sig, session="session{}".format(index % 2),
                                 call="call{:06d}".format(index), run="")


def _snapshot(root):
    return {
        str(path.relative_to(root)): (path.stat().st_mode, path.stat().st_mtime_ns,
                                      path.read_bytes() if path.is_file() else None)
        for path in [root, *root.rglob("*")]
    }


def test_trex_items_fixed_text(tmp_path, monkeypatch, capsys):
    store = tmp_path / "store"
    assert store == tmp_path / "store"
    store.mkdir()
    records = [_record(i) for i in range(3)]
    notes = [{"v": 1, "id": "a" * 16, "ts": "2026-12-14T10:00:00Z", "text": "SECRET-CANARY"},
             {"v": 1, "id": "b" * 16, "ts": "2026-12-14T10:00:00Z", "text": "OTHER-CANARY"}]
    now = datetime(2026, 12, 14, 12, tzinfo=timezone.utc)
    rows = papercut_display.trex_items(records, notes, now)
    assert len(rows) == 2
    assert all(set(row) == set(papercut_display.ROW_KEYS) and papercut_display.valid_row(row) == row for row in rows)
    assert rows[0]["id"] == "papercut/" + papercut_group_id(records)
    assert rows[0]["kind"] == "attention" and rows[0]["state"] == "blocked" and rows[0]["blocked_kind"] == "review"
    assert rows[0]["since_ts"] == int(datetime(2026, 12, 14, 10, tzinfo=timezone.utc).timestamp())
    assert rows[0]["detail"] == "count 3, sessions 2, last 2026-12-14"
    assert rows[1]["title"] == "Paper cuts this week: 3, phone notes: 2"
    assert "CANARY" not in json.dumps(rows) and all(note["text"] not in json.dumps(rows) for note in notes)
    below = papercut_display.trex_items(records[:2], notes, now)
    assert len(below) == 1 and below[0]["title"] == "Paper cuts this week: 2, phone notes: 2"
    many = []
    for group_index in range(12):
        for item_index in range(3):
            number = group_index * 3 + item_index
            many.append(_record(number, sig="{:016x}".format(group_index + 1)))
    assert len([row for row in papercut_display.trex_items(many, [], now) if row["id"] != "papercut/weekly"]) == 5
    assert papercut_display.trex_items([], [], now) == []
    control = papercut_display.trex_items(records[:2], [], now)
    assert control[-1]["title"] == "Paper cuts this week: 2, phone notes: 0"

    split_records = [_record(10, ts="2026-12-13T23:00:00Z"),
                     _record(11, ts="2026-12-14T10:00:00Z"),
                     _record(12, ts="2026-12-14T11:00:00Z")]
    split = papercut_display.trex_items(split_records, [], now)[0]
    assert split["since_ts"] == int(datetime(2026, 12, 13, 23, tzinfo=timezone.utc).timestamp())
    assert split["detail"] == "count 3, sessions 2, last 2026-12-14"

    old = _record(20, ts=(now - timedelta(days=8)).strftime("%Y-%m-%dT%H:%M:%SZ"))
    boundary = _record(21, ts=(now - timedelta(days=7)).strftime("%Y-%m-%dT%H:%M:%SZ"))
    future = _record(22, ts=(now + timedelta(seconds=1)).strftime("%Y-%m-%dT%H:%M:%SZ"))
    weekly_notes = [
        {"v": 1, "id": "c" * 16, "ts": (now - timedelta(days=8)).strftime("%Y-%m-%dT%H:%M:%SZ"), "text": "old"},
        {"v": 1, "id": "d" * 16, "ts": (now - timedelta(days=7)).strftime("%Y-%m-%dT%H:%M:%SZ"), "text": "boundary"},
        {"v": 1, "id": "e" * 16, "ts": (now + timedelta(seconds=1)).strftime("%Y-%m-%dT%H:%M:%SZ"), "text": "future"},
    ]
    weekly = papercut_display.trex_items([old, boundary, future], weekly_notes, now)
    assert [row["title"] for row in weekly] == ["Paper cuts this week: 1, phone notes: 1"]
    assert papercut_display.trex_items([], [weekly_notes[1]], now)[0]["title"] == "Paper cuts this week: 0, phone notes: 1"

    report = papercut.build_record(v=1, ts="2026-12-14T10:00:00Z", source="report", repo="k3d-manager",
                                   tool="other", sub="", cat="reported", exit=None, n=4, sig="",
                                   session="", call="", run="v1.2.3/run")
    assert report is not None
    report_week = papercut_display.trex_items([report, _record(30), _record(31)], [], now)
    assert report_week[-1]["title"] == "Paper cuts this week: 6, phone notes: 0"

    populated = tmp_path / "populated"
    populated.mkdir()
    notes_path = populated / "notes.jsonl"
    stored_at = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    notes_path.write_text(json.dumps({"v": 1, "id": "f" * 16, "ts": stored_at, "text": "stored note"}) + "\n")
    notes_path.chmod(0o600)
    env = {**os.environ, "K3DM_PAPERCUT_DIR": str(populated), "HOME": str(tmp_path / "home")}
    before = _snapshot(tmp_path)
    trex_result = subprocess.run([str(ROOT / "bin/k3dm-papercut"), "trex-items"], cwd=ROOT, env=env, text=True, capture_output=True)
    notes_result = subprocess.run([str(ROOT / "bin/k3dm-papercut"), "notes"], cwd=ROOT, env=env, text=True, capture_output=True)
    assert trex_result.returncode == 0 and json.loads(trex_result.stdout)[0]["title"] == "Paper cuts this week: 0, phone notes: 1"
    assert notes_result.returncode == 0 and notes_result.stdout.endswith("stored note\n")
    assert before == _snapshot(tmp_path)

    missing = tmp_path / "missing"
    missing.mkdir()
    absent_env = {**os.environ, "K3DM_PAPERCUT_DIR": str(missing), "HOME": str(tmp_path / "home")}
    before = _snapshot(tmp_path)
    trex_result = subprocess.run([str(ROOT / "bin/k3dm-papercut"), "trex-items"], cwd=ROOT, env=absent_env, text=True, capture_output=True)
    notes_result = subprocess.run([str(ROOT / "bin/k3dm-papercut"), "notes"], cwd=ROOT, env=absent_env, text=True, capture_output=True)
    assert trex_result.returncode == 0 and trex_result.stdout == "[]\n" and trex_result.stderr == ""
    assert notes_result.returncode == 0 and notes_result.stdout.endswith("no notes\n")
    assert before == _snapshot(tmp_path)

    target = tmp_path / "symlink-target"
    target.mkdir()
    link = tmp_path / "refused-store"
    link.symlink_to(target, target_is_directory=True)
    assert link.is_symlink() and target.is_dir()
    refused_env = {**os.environ, "K3DM_PAPERCUT_DIR": str(link), "HOME": str(tmp_path / "home")}
    failed = subprocess.run([str(ROOT / "bin/k3dm-papercut"), "trex-items"], cwd=ROOT, env=refused_env, text=True, capture_output=True)
    assert failed.returncode == 0 and failed.stdout == "[]\n" and failed.stderr == ""
    loader = SourceFileLoader("papercut_cli", str(ROOT / "bin" / "k3dm-papercut"))
    cli = importlib.util.module_from_spec(importlib.util.spec_from_file_location("papercut_cli", loader.path, loader=loader))
    loader.exec_module(cli)
    monkeypatch.setenv("K3DM_PAPERCUT_DIR", str(populated))

    def broken(*_args, **_kwargs):
        raise RuntimeError("display canary")

    monkeypatch.setattr(papercut_display, "trex_items", broken)
    capsys.readouterr()
    assert cli.main(["trex-items"]) == 0
    output = capsys.readouterr()
    assert output.out == "[]\n" and output.err == ""


def papercut_group_id(records):
    import papercut_group
    return papercut_group.group(records, datetime(2026, 12, 14, 12, tzinfo=timezone.utc))[0]["id"]
