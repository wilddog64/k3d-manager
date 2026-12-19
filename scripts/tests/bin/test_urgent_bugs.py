import json
import os
import subprocess
import sys
from datetime import date
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
from urgent_bugs import _dispatch_rows, render_urgent_bugs


def _bug(root, name, priority="P1", status="OPEN", waiting="dispatch", extra=""):
    assert root.resolve() != ROOT.resolve()
    folder = root / "docs" / "bugs"
    folder.mkdir(parents=True, exist_ok=True)
    (folder / name).write_text(
        f"# CANARY title\n**Status:** {status}\n**Priority:** {priority}\n"
        f"**Waiting on:** {waiting}\n{extra}\n## Problem\nCANARY body\n",
        encoding="utf-8",
    )


def _run(root, worktrees, rows=[]):
    return render_urgent_bugs(root, rows, worktrees, date(2026, 12, 19))


def _spec_pointer(root, worktrees, slug, content):
    spec = root / "docs" / "plans" / f"{slug}.md"
    spec.parent.mkdir(parents=True, exist_ok=True)
    spec.write_text(content, encoding="utf-8")
    run = worktrees / "v1.51.0" / f"{slug}.run"
    run.mkdir(parents=True, exist_ok=True)
    (run / "spec").write_text(f"docs/plans/{slug}.md\n", encoding="utf-8")


def test_lists_open_p0_and_p1_p0_first_then_oldest(tmp_path):
    _bug(tmp_path, "2026-12-18-p1.md", "P1")
    _bug(tmp_path, "2026-12-10-p0.md", "P0")
    _bug(tmp_path, "2026-12-12-p0.md", "P0")
    _bug(tmp_path, "2026-12-01-p2.md", "P2")
    _bug(tmp_path, "2026-12-01-closed.md", "P0", "LANDED")
    out = _run(tmp_path, tmp_path / "worktrees")
    assert out.splitlines() == [
        "Open P0/P1 bugs (read from docs/bugs at session start):",
        "- P0, 9 days: 2026-12-10-p0.md — NO FIX IN PROGRESS, waiting on: dispatch",
        "- P0, 7 days: 2026-12-12-p0.md — NO FIX IN PROGRESS, waiting on: dispatch",
        "- P1, 1 day: 2026-12-18-p1.md — no fix in progress, waiting on: dispatch",
        "Rule: if a P0 has no running build, raise it with the operator before any other work, whatever the handoff says.",
    ]
    for path in (tmp_path / "docs/bugs").glob("*.md"):
        path.unlink()
    for i in range(60):
        _bug(tmp_path, f"2026-12-{(i % 19) + 1:02d}-long-{i:02d}-{'x' * 150}.md", "P0")
    out = _run(tmp_path, tmp_path / "worktrees")
    assert "and 30 more" in out and len(out) < 9000


def test_p0_without_a_fix_is_raised(tmp_path):
    _bug(tmp_path, "2026-12-19-risk.md", "P0")
    out = _run(tmp_path, tmp_path / "worktrees")
    assert "NO FIX IN PROGRESS" in out and "Rule:" in out
    rows = [{"version": "v1.51.0", "slug": "fix-risk", "project": "k3d-manager", "role": "build", "exited": False}]
    _spec_pointer(tmp_path, tmp_path / "worktrees", "fix-risk", "# Fix\n**Bug:** docs/bugs/2026-12-19-risk.md\n")
    out = _run(tmp_path, tmp_path / "worktrees", rows)
    assert "build running (fix-risk)" in out and "Rule:" not in out


def test_only_a_running_build_is_a_fix(tmp_path):
    _bug(tmp_path, "2026-12-19-risk.md", "P0")
    for role, exited, rc, expected in [("review", False, None, "NO FIX IN PROGRESS"), ("verify", False, None, "NO FIX IN PROGRESS"), ("build", True, 0, "build finished, not landed"), ("build", True, 1, "build failed")]:
        rows = [{"version": "v1.51.0", "slug": "attempt", "project": "k3d-manager", "role": role, "exited": exited, "exit_rc": rc}]
        _spec_pointer(tmp_path, tmp_path / "worktrees", "attempt", "**Fixes:** docs/bugs/2026-12-19-risk.md")
        out = _run(tmp_path, tmp_path / "worktrees", rows)
        assert expected in out
    assert "Rule:" in _run(tmp_path, tmp_path / "worktrees", rows)
    rows = [dict(rows[0], exited=True, exit_rc=1), dict(rows[0], slug="running", exited=False)]
    _spec_pointer(tmp_path, tmp_path / "worktrees", "running", "**Fixes:** docs/bugs/2026-12-19-risk.md")
    assert "build running" in _run(tmp_path, tmp_path / "worktrees", rows)
    assert "Rule:" not in _run(tmp_path, tmp_path / "worktrees", rows)


def test_fix_found_through_bug_or_parent_field_only(tmp_path):
    _bug(tmp_path, "2026-12-19-risk.md", "P0")
    for field in ("Bug", "Bugs", "Fixes", "Parent"):
        rows = [{"version": "v1.51.0", "slug": "attempt", "project": "tw-stock-demo", "role": "build", "exited": False}]
        _spec_pointer(tmp_path, tmp_path / "worktrees", "attempt", f"header text **{field}:** docs/bugs/2026-12-19-risk.md\n")
        assert "build running" in _run(tmp_path, tmp_path / "worktrees", rows)
        _spec_pointer(tmp_path, tmp_path / "worktrees", "attempt", "**Prior art:** docs/bugs/2026-12-19-risk.md\n")
        assert "NO FIX IN PROGRESS" in _run(tmp_path, tmp_path / "worktrees", rows)
        _spec_pointer(tmp_path, tmp_path / "worktrees", "attempt", "## Body\n**Bug:** docs/bugs/2026-12-19-risk.md\n")
        assert "NO FIX IN PROGRESS" in _run(tmp_path, tmp_path / "worktrees", rows)
    run = tmp_path / "worktrees/v1.51.0/direct.run"
    run.mkdir(parents=True)
    (run / "spec").write_text("docs/bugs/2026-12-19-risk.md\n")
    rows = [{"version": "v1.51.0", "slug": "direct", "project": "k3d-manager", "role": "build", "exited": False}]
    assert "build running (direct)" in _run(tmp_path, tmp_path / "worktrees", rows)

    _bug(tmp_path, "2026-12-10-x.md", "P0")
    _bug(tmp_path, "2026-12-12-y.md", "P0")
    rows = [{"version": "v1.51.0", "slug": "attempt", "project": "k3d-manager", "role": "build", "exited": False}]
    specs = [
        ("direction 2c). **Bug:** [`2026-12-10-x.md`](../bugs/2026-12-10-x.md) (P0, contained)\n**Depends on:** child\n**Prior art:** docs/bugs/2026-12-12-y.md\n", {"2026-12-10-x.md"}),
        (" **Parent:** `docs/bugs/2026-12-12-y.md`. Replaces child 2 (the Approve card).\n**Prior art:** docs/bugs/2026-12-10-x.md\n", {"2026-12-12-y.md"}),
        ("**Bugs:** docs/bugs/2026-12-10-x.md, docs/bugs/2026-12-12-y.md\n", {"2026-12-10-x.md", "2026-12-12-y.md"}),
        ("**Bugs:** docs/bugs/2026-12-10-x.md\ndocs/bugs/2026-12-12-y.md\n", {"2026-12-10-x.md", "2026-12-12-y.md"}),
    ]
    for content, matched in specs:
        _spec_pointer(tmp_path, tmp_path / "worktrees", "attempt", content)
        out = _run(tmp_path, tmp_path / "worktrees", rows)
        for name in ("2026-12-10-x.md", "2026-12-12-y.md"):
            if name in matched:
                assert "build running (attempt)" in next(line for line in out.splitlines() if name in line)
            else:
                assert "NO FIX IN PROGRESS" in next(line for line in out.splitlines() if name in line)


def test_age_counts_from_the_file_name(tmp_path):
    _bug(tmp_path, "2026-12-12-age.md", "P1", waiting="dispatch — since 2026-12-19")
    _bug(tmp_path, "2026-02-30-bad.md", "P1")
    out = _run(tmp_path, tmp_path / "worktrees")
    assert "age unknown" in out.splitlines()[1]
    assert "7 days" in out.splitlines()[2]


def test_open_bug_without_priority_is_named(tmp_path):
    _bug(tmp_path, "2026-12-19-missing.md", "TBD")
    (tmp_path / "docs/bugs/2026-12-19-parent.md").write_text("**Status:** OPEN\n**Priority:** TBD\n**Parent:** P0 note\n")
    archive = tmp_path / "docs/bugs/archive"
    archive.mkdir()
    (archive / "2020-01-01-archive.md").write_text("**Status:** OPEN\n")
    (tmp_path / "docs/bugs/2026-12-19-title.md").write_text(
        "# Dispatch `## Files` table names\n**Status:** OPEN\n**Priority:** P3\n",
        encoding="utf-8",
    )
    (tmp_path / "docs/bugs/2026-12-19-body-status.md").write_text(
        "# Legacy status\n**Priority:** TBD\n## Status\nFixed in v1.2.3\n",
        encoding="utf-8",
    )
    (tmp_path / "docs/bugs/2026-12-19-open-no-priority.md").write_text(
        "# Open legacy bug\n**Status:** OPEN\n## Problem\nStill open\n",
        encoding="utf-8",
    )
    out = _run(tmp_path, tmp_path / "worktrees")
    assert "3 open bug(s) without a valid priority" in out
    assert "2026-12-19-missing.md" in out and "2026-12-19-parent.md" in out
    assert "2026-12-19-open-no-priority.md" in out
    assert "2026-12-19-title.md" not in out and "2026-12-19-body-status.md" not in out
    assert "2020-01-01-archive.md" not in out


@pytest.mark.parametrize("rows", [None, "invalid"])
def test_unreadable_dispatch_list_keeps_the_bugs(tmp_path, rows):
    _bug(tmp_path, "2026-12-19-risk.md", "P0")
    out = _run(tmp_path, tmp_path / "worktrees", rows)
    assert "fix state unknown" in out and "Rule:" in out


@pytest.mark.parametrize("failure", ["missing", "exit", "bad-json", "null", "object", "timeout"])
def test_dispatch_failures_are_unknown_but_valid_exit_codes_are_accepted(tmp_path, monkeypatch, failure):
    assert tmp_path.resolve() != ROOT.resolve()
    def run(*args, **kwargs):
        if failure == "missing":
            raise FileNotFoundError
        if failure == "timeout":
            raise subprocess.TimeoutExpired(args[0], 5)
        outputs = {"exit": (2, "[]"), "bad-json": (0, "{"), "null": (0, "null"), "object": (0, "{}")}
        rc, output = outputs[failure]
        return subprocess.CompletedProcess(args[0], rc, output, "")
    monkeypatch.setattr(subprocess, "run", run)
    assert _dispatch_rows(tmp_path) is None
    for code in (0, 1):
        monkeypatch.setattr(subprocess, "run", lambda *args, _code=code, **kwargs: subprocess.CompletedProcess(args[0], _code, "[]", ""))
        assert _dispatch_rows(tmp_path) == []


def test_failure_is_said_out_loud(tmp_path):
    assert "could not run" in render_urgent_bugs(tmp_path, [], tmp_path, date(2026, 12, 19))
    hook = ROOT / ".claude/hooks/urgent-bugs.sh"
    fake_bin = tmp_path / "bin"
    fake_bin.mkdir()
    python = fake_bin / "python3"
    python.write_text("#!/bin/sh\nexit 7\n", encoding="utf-8")
    python.chmod(0o755)
    env = dict(os.environ, PATH=f"{fake_bin}:{os.environ['PATH']}", CLAUDE_PROJECT_DIR=str(tmp_path))
    result = subprocess.run([str(hook)], env=env, capture_output=True, text=True, check=False)
    assert result.returncode == 0
    assert "could not run" in json.loads(result.stdout)["hookSpecificOutput"]["additionalContext"]


def test_no_text_from_a_doc_is_printed(tmp_path):
    _bug(tmp_path, "2026-12-19-risk.md", "P0", waiting="CANARY instruction")
    worktrees = tmp_path / "worktrees"
    (worktrees / "v1.51.0/bad.run").mkdir(parents=True)
    (worktrees / "v1.51.0/bad.run/spec").write_text("../../outside.md\n")
    out = _run(tmp_path, worktrees, [{"version": "v1.51.0", "slug": "bad", "project": "k3d-manager", "role": "build"}, {"version": "..", "slug": "..", "project": "k3d-manager", "role": "build"}])
    assert "CANARY" not in out and "<unsafe file name>" not in out
    _bug(tmp_path, "2026-12-19-space name.md", "P0")
    assert "<unsafe file name>" in _run(tmp_path, tmp_path / "worktrees")


def test_silent_when_nothing_is_open(tmp_path):
    _bug(tmp_path, "2026-12-19-closed.md", "P0", "CLOSED")
    assert _run(tmp_path, tmp_path / "worktrees") == ""
    env = dict(os.environ, CLAUDE_PROJECT_DIR=str(tmp_path), K3DM_WORKTREE_ROOT=str(tmp_path / "worktrees"))
    result = subprocess.run([sys.executable, str(ROOT / "scripts/lib/urgent_bugs.py")], env=env, capture_output=True, text=True, check=False)
    assert result.returncode == 0 and result.stdout == ""


def test_hook_is_wired_for_every_start():
    config = json.loads((ROOT / ".claude/settings.json").read_text())
    groups = config["hooks"]["SessionStart"]
    assert any("urgent-bugs.sh" in hook.get("command", "") for group in groups if "matcher" not in group for hook in group["hooks"])
    assert any("check-context-size.sh" in hook.get("command", "") for group in groups if "matcher" not in group for hook in group["hooks"])
    assert any(group.get("matcher") == "clear" for group in groups)
    assert os.access(ROOT / ".claude/hooks/urgent-bugs.sh", os.X_OK)
