"""Offline tests for paper-cut grouping and draft preparation."""

import ast
import importlib.util
import json
import os
import socket
import subprocess
import sys
import types
from datetime import datetime, timedelta, timezone
from importlib.machinery import SourceFileLoader
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
import bugdraft
import papercut
import papercut_group as pg

SPEC = importlib.util.spec_from_loader(
    "papercut_cli", SourceFileLoader("papercut_cli", str(ROOT / "bin" / "k3dm-papercut"))
)
CLI = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(CLI)
NOW = datetime(2026, 12, 12, tzinfo=timezone.utc)


def setup_scratch(tmp_path, monkeypatch, *, store=None, intake=None, repo=None):
    store = store or tmp_path / "store"
    home = tmp_path / "home"
    intake = intake or tmp_path / "intake"
    repo = repo or tmp_path / "repo"
    for path in (store, home, intake, repo):
        assert Path(path).resolve().is_relative_to(tmp_path.resolve())
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setenv("K3DM_PAPERCUT_DIR", str(store))
    monkeypatch.setenv("K3DM_BUGDRAFT_DIR", str(intake))
    monkeypatch.setenv("K3DM_REPO_ROOT", str(repo))
    return Path(store), Path(home), Path(intake), Path(repo)


def record(i=0, **changes):
    fields = dict(v=1, ts=(NOW - timedelta(seconds=i + 1)).strftime("%Y-%m-%dT%H:%M:%SZ"), source="hook",
                  repo="k3d-manager", tool="make", sub="", cat="no-such-target", exit=2, n=1,
                  sig="a" * 16, session="sess000%d" % (i % 2 + 1), call="call000%d" % (i + 1), run="")
    fields.update(changes)
    return papercut.validate(fields)


def write_records(store, records):
    store.mkdir(parents=True, exist_ok=True)
    (store / "papercuts.jsonl").write_text("".join(papercut.dumps(rec) + "\n" for rec in records), encoding="utf-8")


def tree_snapshot(root):
    return sorted((str(path.relative_to(root)), path.stat().st_mode, path.stat().st_mtime_ns,
                   path.read_bytes() if path.is_file() else None) for path in root.rglob("*"))


def test_group_keys_windows_and_thresholds():
    g = pg.group([record(0), record(1), record(2)], NOW)[0]
    assert (g["count"], g["sessions"]) == (3, 2) and pg.qualifies(g)
    same_session = pg.group([record(i, session="sess0001") for i in range(3)], NOW)[0]
    assert same_session["sessions"] == 1 and not pg.qualifies(same_session)
    assert not pg.qualifies(pg.group([record(0), record(1)], NOW)[0])
    unknown = pg.group([record(i, session="") for i in range(3)], NOW)[0]
    assert unknown["count"] == 3 and unknown["sessions"] == 0 and not pg.qualifies(unknown)
    one_known = pg.group([record(0, session=""), record(1, session=""), record(2, session="sess0001")], NOW)[0]
    assert one_known["sessions"] == 1 and not pg.qualifies(one_known)
    mixed = pg.group([record(0, session=""), record(1, session="sess0001"), record(2, session="sess0002")], NOW)[0]
    assert mixed["sessions"] == 2 and pg.qualifies(mixed)
    assert pg.group([record(0, ts="2026-11-28T00:00:00Z")], NOW)
    assert not pg.group([record(0, ts="2026-11-27T23:59:59Z")], NOW)
    assert not pg.group([record(0, ts="2026-12-13T00:00:00Z")], NOW)
    duplicate = record(0)
    once = pg.group([duplicate, duplicate], NOW)[0]
    twice = pg.group([duplicate, record(0, ts="2026-12-11T23:59:58Z")], NOW)[0]
    assert once["count"] == 1 and twice["count"] == 2
    assert pg.qualifies(g, min_count=2, min_sessions=1)
    assert not pg.qualifies({"count": 5, "sessions": 1}, min_count=6, min_sessions=1)
    assert pg.qualifies({"count": 5, "sessions": 1}, min_count=5, min_sessions=1)
    for change in ({"sig": "b" * 16}, {"exit": 1}, {"cat": "other-failure"},
                   {"tool": "k3dm-codex-dispatch", "sub": "land"}, {"tool": "git", "sub": "commit"}):
        changed = pg.group([record(0), record(1, **change)], NOW)
        assert len(changed) == 2 and all(item["count"] == 1 for item in changed)


def test_reports_are_listed_never_grouped(tmp_path, monkeypatch, capsys):
    store, _, _, _ = setup_scratch(tmp_path, monkeypatch)
    stamp = ["2026-12-11T00:00:05Z", "2026-12-11T00:00:04Z", "2026-12-11T00:00:03Z",
             "2026-12-11T00:00:02Z", "2026-12-11T00:00:01Z"]
    rows = [record(i, ts=stamp[i], source="report", tool="other", sub="", cat="reported", exit=None,
                   sig="", session="", call="lastmessage-%d" % (i + 1), run="v1.2.3/run%d" % (i % 3), n=i + 1)
            for i in range(5)]
    report = pg.reports(rows, NOW)
    exact = [{"run": r["run"], "call": r["call"], "n": r["n"], "ts": r["ts"]}
             for r in sorted(rows, key=lambda item: item["ts"], reverse=True)]
    assert report == {"reports": 5, "runs": 3, "rows": exact}
    many = pg.reports(rows * 3, NOW)
    assert many["reports"] == 15 and len(many["rows"]) == 10
    assert pg.reports(rows + [dict(rows[0], ts="2026-12-13T00:00:00Z"),
                              dict(rows[0], ts="2026-11-27T00:00:00Z")], NOW)["reports"] == 5
    assert pg.group(rows, NOW) == []
    write_records(store, rows)
    assert CLI.main(["groups", "--all"], now=NOW) == 0
    output = capsys.readouterr().out.splitlines()
    assert "reports: 5 reports over 3 runs in the last 14 days" in output
    assert [line for line in output if line.startswith("report ")] == [
        "report {} {} n={}".format(r["run"], r["call"], r["n"]) for r in exact]
    assert not any("count=" in line for line in output)
    hooks = [dict(item, source="hook", cat="no-such-target", sig="a" * 16, exit=2,
                  ts=(NOW - timedelta(seconds=i + 1)).strftime("%Y-%m-%dT%H:%M:%SZ"),
                  session="sess000%d" % (i % 2 + 1)) for i, item in enumerate(rows[:3])]
    assert pg.group(hooks, NOW)


def test_hand_edited_store_lines_never_reach_groups(tmp_path, monkeypatch, capsys):
    store, _, _, _ = setup_scratch(tmp_path, monkeypatch)
    valid = record(0)
    bad = [dict(valid, extra="x"), dict(valid, tool="x $(id)"), dict(valid, cat="a b"), dict(valid, sig="zz")]
    store.mkdir()
    (store / "papercuts.jsonl").write_text("\n".join(json.dumps(item) for item in [valid, *bad]) + "\n")
    assert CLI.main(["groups", "--all", "--json"], now=NOW) == 0
    stdout, stderr = capsys.readouterr()
    data = json.loads(stdout)
    assert len(data["groups"]) == 1 and data["groups"][0]["count"] == 1
    assert "skipped 4 unreadable lines" in stderr
    assert all(hostile not in stdout for hostile in ("$(id)", "a b", '"zz"'))


def test_draft_group_arguments_and_evidence(tmp_path, monkeypatch):
    _, _, intake, repo = setup_scratch(tmp_path, monkeypatch)
    (repo / "docs" / "bugs").mkdir(parents=True)
    recs = [record(i, session="sess000%d" % (i + 1), call="call000%d" % (i + 1)) for i in range(5)]
    g = pg.group(recs, NOW)[0]
    assert len(g["pointers"]) == 3
    calls = []
    def create_draft(intake_dir, repo_root, *, key, source, title, body, priority, now, extra_redact=None, lock_timeout=None):
        calls.append((key, source, title, body, priority, now))
        return "draft-id", "created"
    pg.draft_group(g, intake_dir=intake, repo_root=repo, now=NOW, create_draft=create_draft)
    patterns = [r"tool: [A-Za-z0-9-]+", r"subcommand: [A-Za-z0-9-]+", r"category: [A-Za-z0-9-]+",
                r"exit: (?:-?\d+|none)", r"signature: (?:[0-9a-f]{16}|none)", r"count: \d+",
                r"sessions: \d+", r"first: \d{4}-\d{2}-\d{2}", r"last: \d{4}-\d{2}-\d{2}",
                r"sources: (?:hook|skill|report)(?:, (?:hook|skill|report))*",
                r"pointer: session (?:[A-Za-z0-9_-]{8,64}|-) call (?:[A-Za-z0-9_-]{8,64}|-)"]
    body = calls[0][3]
    assert all(any(__import__("re").fullmatch(pattern, line) for pattern in patterns) for line in body)
    pointers = [line for line in body if line.startswith("pointer:")]
    assert len(pointers) == 3 and pointers[0].endswith("sess0005 call call0005")
    assert calls[0][0] == "papercut:" + g["id"] and calls[0][1] == "papercut"
    assert calls[0][2] == "papercut-{}-make-none-no-such-target".format(g["id"][:6])
    assert calls[0][4] is None and calls[0][5] == NOW
    pg.draft_group(g, intake_dir=intake, repo_root=repo, now=NOW + timedelta(days=7), create_draft=create_draft)
    assert calls[1][0] == calls[0][0]
    long_groups = []
    for sig, session in (("a" * 16, "sess001"), ("b" * 16, "sess002")):
        long_records = [record(i, tool="k3dm-codex-dispatch", sub="land", cat="refused-by-tool", sig=sig,
                               session=session + str(i + 1), call="call001" + str(i + 1)) for i in range(3)]
        long_groups.append(pg.group(long_records, NOW)[0])
    ids = [g["id"][:6] for g in long_groups]
    assert ids[0] != ids[1]
    titles = [pg.draft_group(g, intake_dir=intake, repo_root=repo, now=NOW, create_draft=create_draft)[0]
              for g in long_groups]
    assert titles == ["draft-id", "draft-id"]
    old_titles = [bugdraft.slugify("papercut-{}-land-refused-by-tool-{}".format(g["tool"], g["id"][:6])) for g in long_groups]
    assert old_titles[0] == old_titles[1]
    for g in long_groups:
        draft_id, status = pg.draft_group(g, intake_dir=intake, repo_root=repo, now=NOW, create_draft=bugdraft.create_draft)
        assert status == "created"
        promoted = bugdraft.promote(intake, repo, draft_id, now=NOW)
        assert promoted[0] == 0, promoted


def test_draft_one_then_seen_again(tmp_path, monkeypatch, capsys):
    store, _, intake, repo = setup_scratch(tmp_path, monkeypatch)
    bugs = repo / "docs" / "bugs"
    bugs.mkdir(parents=True)
    before_bugs = sorted(p.name for p in bugs.iterdir())
    write_records(store, [record(i) for i in range(3)])
    assert CLI.main(["draft"], now=NOW) == 0
    first = capsys.readouterr().out.splitlines()
    drafts = list((intake / "drafts").glob("*.md"))
    assert len(drafts) == 1 and drafts[0].is_file()
    draft_id = drafts[0].stem
    assert first == ["drafted {}".format(draft_id), "1 drafted, 0 seen again"]
    original = drafts[0].read_bytes()
    assert sorted(p.name for p in bugs.iterdir()) == before_bugs
    assert CLI.main(["draft"], now=NOW + timedelta(days=1)) == 0
    second = capsys.readouterr().out.splitlines()
    g = pg.group([record(i) for i in range(3)], NOW + timedelta(days=1))[0]
    assert second == ["seen again {}".format(g["id"]), "0 drafted, 1 seen again"]
    assert drafts[0].read_bytes() == original
    new_intake = tmp_path / "limited-intake"
    monkeypatch.setenv("K3DM_BUGDRAFT_DIR", str(new_intake))
    bugdraft.WAITING_LIMIT = 0
    try:
        assert CLI.main(["draft"], now=NOW + timedelta(days=1)) == 0
        assert "draft limit reached" in capsys.readouterr().out
    finally:
        bugdraft.WAITING_LIMIT = 200
    long_store, _, long_intake, long_repo = setup_scratch(tmp_path, monkeypatch, store=tmp_path / "long-store",
                                                          intake=tmp_path / "long-intake", repo=tmp_path / "long-repo")
    (long_repo / "docs" / "bugs").mkdir(parents=True)
    long_records = []
    for sig in ("a" * 16, "b" * 16):
        long_records.extend(record(i, tool="k3dm-codex-dispatch", sub="land", cat="refused-by-tool", sig=sig,
                                   session="sess000%d" % (i % 2 + 1), call="call%04d" % (i + 1)) for i in range(3))
    write_records(long_store, long_records)
    assert CLI.main(["draft"], now=NOW) == 0
    assert "2 drafted, 0 seen again" in capsys.readouterr().out
    long_drafts = list((long_intake / "drafts").glob("*.md"))
    assert len(long_drafts) == 2
    for draft_file in long_drafts:
        assert bugdraft.promote(long_intake, long_repo, draft_file.stem, now=NOW)[0] == 0


def test_dry_run_and_read_only_commands_touch_nothing(tmp_path, monkeypatch, capsys):
    store, _, intake, repo = setup_scratch(tmp_path, monkeypatch)
    cases = ["absent", "world-readable", "private"]
    for case in cases:
        for path in tmp_path.iterdir():
            if path.is_dir():
                import shutil
                shutil.rmtree(path)
            else:
                path.unlink()
        store, _, intake, repo = setup_scratch(tmp_path, monkeypatch)
        if case != "absent":
            store.mkdir(mode=0o755 if case == "world-readable" else 0o700)
            recs = [record(i) for i in range(3)]
            if case == "world-readable":
                recs.append(record(4, ts="2026-09-01T00:00:00Z"))
            write_records(store, recs)
            if case == "world-readable":
                os.chmod(store, 0o755)
                os.chmod(store / "papercuts.jsonl", 0o644)
        initial = tree_snapshot(tmp_path)
        assert CLI.main(["groups"], now=NOW) == 0
        capsys.readouterr()
        assert CLI.main(["list"], now=NOW) == 0
        capsys.readouterr()
        assert CLI.main(["draft", "--dry-run"], now=NOW) == 0
        output = capsys.readouterr().out
        assert ("would draft" in output) == (case != "absent")
        assert tree_snapshot(tmp_path) == initial
        assert not intake.exists()
    # Enabled control: an expired valid record is pruned and a draft is created.
    store, _, intake, repo = setup_scratch(tmp_path, monkeypatch)
    write_records(store, [record(i) for i in range(3)] + [record(4, ts="2026-09-01T00:00:00Z")])
    assert CLI.main(["draft"], now=NOW) == 0
    capsys.readouterr()
    assert len(list((intake / "drafts").glob("*.md"))) == 1
    assert b"2026-09-01" not in (store / "papercuts.jsonl").read_bytes()


def test_prune(tmp_path, monkeypatch, capsys):
    store, _, _, _ = setup_scratch(tmp_path, monkeypatch)
    old, recent = record(0, ts="2026-09-12T00:00:00Z"), record(1, ts="2026-09-14T00:00:00Z")
    path = store / "papercuts.jsonl"
    path.parent.mkdir()
    path.write_bytes((papercut.dumps(old) + "\n" + papercut.dumps(recent) + "\n").encode() + b"bad\n\xff\n")
    os.chmod(path, 0o600)
    assert pg.prune(store, NOW) == (1, 2)
    assert path.stat().st_mode & 0o777 == 0o600
    assert path.read_bytes().endswith(b"bad\n\xff\n")
    before = (path.stat().st_ino, path.stat().st_mtime_ns, path.read_bytes())
    assert pg.prune(store, NOW) == (0, 2)
    assert (path.stat().st_ino, path.stat().st_mtime_ns, path.read_bytes()) == before
    assert CLI.main(["prune"], now=NOW) == 0
    assert "kept 2 unreadable lines" in capsys.readouterr().out
    for failing in ("open", "read"):
        original_open, original_read = pg.os.open, pg.os.read
        unchanged = path.read_bytes()
        if failing == "open":
            def fail_data_open(target, *args, **kwargs):
                if str(target) == str(path):
                    raise OSError("private")
                return original_open(target, *args, **kwargs)
            monkeypatch.setattr(pg.os, "open", fail_data_open)
        else:
            monkeypatch.setattr(pg.os, "read", lambda *a, **k: (_ for _ in ()).throw(OSError("private")))
        try:
            try:
                pg.prune(store, NOW)
                assert False
            except OSError:
                pass
            assert path.read_bytes() == unchanged
        finally:
            monkeypatch.setattr(pg.os, "open", original_open)
            monkeypatch.setattr(pg.os, "read", original_read)
    import fcntl
    original_prune = pg.prune
    lock_path = store / "papercuts.lock"
    lock_fd = os.open(lock_path, os.O_CREAT | os.O_RDWR, 0o600)
    fcntl.flock(lock_fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    try:
        try:
            pg.prune(store, NOW, wait=0.05)
            assert False
        except TimeoutError:
            pass
        monkeypatch.setattr(pg, "prune", lambda *a, **k: (_ for _ in ()).throw(TimeoutError("private")))
        assert CLI.main(["prune"], now=NOW) == 1
        assert capsys.readouterr().out.strip() == "store busy"
        assert CLI.main(["draft"], now=NOW) == 1
        assert capsys.readouterr().out.strip() == "store busy"
    finally:
        fcntl.flock(lock_fd, fcntl.LOCK_UN)
        os.close(lock_fd)
    monkeypatch.setattr(pg, "prune", original_prune)
    assert pg.prune(tmp_path / "absent", NOW) == (0, 0)
    monkeypatch.setattr(pg, "prune", original_prune)
    monkeypatch.setenv("K3DM_PAPERCUT_DIR", str(tmp_path / "missing-store"))
    assert CLI.main(["draft"], now=NOW) == 0
    assert "no repeat paper cuts" in capsys.readouterr().out


def test_draft_makes_no_outside_calls(tmp_path, monkeypatch):
    _, _, intake, repo = setup_scratch(tmp_path, monkeypatch)
    monkeypatch.setattr(subprocess, "run", lambda *a, **k: (_ for _ in ()).throw(AssertionError("subprocess")))
    monkeypatch.setattr(subprocess, "Popen", lambda *a, **k: (_ for _ in ()).throw(AssertionError("subprocess")))
    monkeypatch.setattr(socket, "socket", lambda *a, **k: (_ for _ in ()).throw(AssertionError("socket")))
    g = pg.group([record(i) for i in range(3)], NOW)[0]
    def create_draft(intake_dir, repo_root, *, key, source, title, body, priority, now, extra_redact=None, lock_timeout=None):
        return "id", "created"
    assert pg.draft_group(g, intake_dir=intake, repo_root=repo, now=NOW, create_draft=create_draft)[1] == "created"
    tree = ast.parse((ROOT / "scripts/lib/papercut_group.py").read_text())
    blocked = {"subprocess", "socket", "urllib", "http", "ssl", "requests"}
    def imports(module):
        return [node for node in ast.walk(module) if isinstance(node, (ast.Import, ast.ImportFrom))]
    assert not [node for node in imports(tree) if
                (isinstance(node, ast.Import) and any(alias.name.split(".")[0] in blocked for alias in node.names)) or
                (isinstance(node, ast.ImportFrom) and node.module and node.module.split(".")[0] in blocked)]
    for fixture in ("import socket", "from socket import socket"):
        fake = ast.parse(fixture)
        assert any(isinstance(node, (ast.Import, ast.ImportFrom)) for node in imports(fake))
        assert any((isinstance(node, ast.Import) and any(a.name.split(".")[0] in blocked for a in node.names)) or
                   (isinstance(node, ast.ImportFrom) and node.module and node.module.split(".")[0] in blocked)
                   for node in imports(fake))


def test_groups_banner_json_and_draft_errors(tmp_path, monkeypatch, capsys):
    store, _, intake, repo = setup_scratch(tmp_path, monkeypatch)
    assert CLI.main(["groups"], now=NOW) == 0
    first_output = capsys.readouterr().out.splitlines()
    assert first_output[0] == papercut.BANNER
    assert first_output[-1] == "no repeat paper cuts in the last 14 days"
    write_records(store, [record(i) for i in range(3)])
    monkeypatch.setitem(sys.modules, "bugdraft", None)
    assert CLI.main(["groups"], now=NOW) == 0
    assert CLI.main(["draft"], now=NOW) == 2
    assert capsys.readouterr().out.splitlines()[-1] == "bugdraft not installed"
    write_records(store, [record(i) for i in range(3)])
    for error, status, expected in ((ValueError("private words"), 2, "draft store refused"),
                                    (TimeoutError("private words"), 1, "draft store busy")):
        fake = types.SimpleNamespace(create_draft=lambda intake_dir, repo_root, *, key, source, title, body,
                                     priority, now, extra_redact=None, lock_timeout=None, exc=error: (_ for _ in ()).throw(exc))
        monkeypatch.setitem(sys.modules, "bugdraft", fake)
        assert CLI.main(["draft"], now=NOW) == status
        assert capsys.readouterr().out.strip() == expected
    fake = types.SimpleNamespace(create_draft=lambda intake_dir, repo_root, *, key, source, title, body,
                                 priority, now, extra_redact=None, lock_timeout=None: (_ for _ in ()).throw(RuntimeError("private words")))
    monkeypatch.setitem(sys.modules, "bugdraft", fake)
    assert CLI.main(["draft"], now=NOW) == 1
    out = capsys.readouterr()
    assert out.err.strip() == "k3dm-papercut: RuntimeError" and "private words" not in out.err
    original_group = pg.group
    monkeypatch.setattr(pg, "group", lambda *a, **k: (_ for _ in ()).throw(ValueError("private words")))
    assert CLI.main(["groups"], now=NOW) == 1
    out = capsys.readouterr()
    assert out.err.strip() == "k3dm-papercut: ValueError" and "private words" not in out.err
    monkeypatch.setattr(pg, "group", original_group)
