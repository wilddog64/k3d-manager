"""Offline coverage for the read-only decision digest."""

import datetime as dt
import importlib.util
import json
import os
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts/lib"))
import decision_digest  # noqa: E402


def test_approval_forms_and_unknown_values():
    cases = [
        ('**Approval:** operator, 2026-12-28: "yes"', "operator", "2026-12-28", "yes"),
        ('**Approval:** EXPLICIT 2026-12-28 "ship it"', "operator", "2026-12-28", "ship it"),
        ('**Approval:** Approved 2026-12-28', "operator", "2026-12-28", None),
        ('**Intent approved:** operator, 2026-12-28', "operator", "2026-12-28", None),
        ('**Approval:** standing approval, 2026-12-28', "standing", "2026-12-28", None),
        ('**Intent approved:** standing approval, 2026-12-28', "standing", "2026-12-28", None),
        ('**Approval:** Claude\n**Intent approved:** standing approval, 2026-12-28', "standing", "2026-12-28", None),
        ('**Approval:** operator, 2026-02-30, 2026-03-01: "a"', "operator", "2026-03-01", "a"),
        ('**Approval:** pending', "pending", None, None),
        ('**Intent approved:** pending', "pending", None, None),
    ]
    for line, state, date, quote in cases:
        assert decision_digest.approval(line) == {"state": state, "date": date, "quote": quote}
    for text in ('**Approval:** Claude, 2026-12-28', '**Approval:** drafted 2026-12-28',
                 '**Approval:** not approved 2026-12-28', '**Approval:** operator, 2026-02-30',
                 '**Status:** operator approved 2026-12-28'):
        assert decision_digest.approval(text)["state"] == "none"


def _event(ts, event, repo="k3d-manager", version="v1.52.0", slug="job", spec="docs/plans/a.md"):
    return {"ts": ts, "event": event, "repo": repo, "version": version, "slug": slug, "spec": spec}


def test_landings_choose_newest_matching_start_and_skip_broken_lines():
    lines = [json.dumps(_event(1, "start", spec="old.md")), "no json",
             json.dumps(_event(2, "start", spec="new.md")), json.dumps(_event(3, "land")),
             json.dumps(_event(4, "start", spec="later.md"))]
    rows, broken = decision_digest.landings(lines, dt.datetime.fromtimestamp(0, dt.timezone.utc))
    assert broken == 1
    assert rows[0]["spec"] == "new.md"


def test_landing_window_uses_exact_hours():
    now = dt.datetime(2026, 12, 28, 12, tzinfo=dt.timezone.utc)
    lines = [json.dumps(_event((now - dt.timedelta(days=6, hours=23)).timestamp(), "land", slug="inside")),
             json.dumps(_event((now - dt.timedelta(days=7, hours=1)).timestamp(), "land", slug="outside"))]
    rows, _ = decision_digest.landings(lines, now - dt.timedelta(days=7))
    assert [row["slug"] for row in rows] == ["inside"]


def test_build_sections_and_missing_approval_controls(tmp_path):
    (tmp_path / "docs/plans").mkdir(parents=True)
    (tmp_path / "docs/bugs").mkdir()
    (tmp_path / "docs/plans/a.md").write_text('# Approved\n**Approval:** operator, 2026-12-27: "yes"\n**Status:** Draft\n')
    (tmp_path / "docs/plans/b.md").write_text('# Pending\n**Approval:** pending\n**Status:** Draft\n')
    (tmp_path / "docs/plans/c.md").write_text('# Standing\n**Intent approved:** standing approval, 2026-12-27\n**Status:** LANDED\n')
    ledger = tmp_path / "ledger.jsonl"
    base = dt.datetime(2026, 12, 27, tzinfo=dt.timezone.utc).timestamp()
    events = [_event(base, "start", slug="a", spec="docs/plans/a.md"),
              _event(base + 1, "land", slug="a"),
              _event(base + 2, "start", slug="b", spec="docs/plans/b.md"),
              _event(base + 3, "land", slug="b"),
              _event(base + 4, "start", slug="c", spec="docs/plans/c.md"),
              _event(base + 5, "land", slug="c"),
              _event(base + 6, "start", slug="gone", spec="docs/plans/gone.md"),
              _event(base + 7, "land", slug="gone"),
              _event(base + 8, "land", repo="another-repo", slug="other")]
    ledger.write_text("\n".join(json.dumps(event) for event in events) + "\n")
    data = decision_digest.build(tmp_path, dt.datetime.fromtimestamp(0, dt.timezone.utc), ledger_path=ledger,
                                 queue_items=[], now=dt.datetime(2026, 12, 28, tzinfo=dt.timezone.utc))
    assert data["counts"]["approved"] == 1
    assert len(data["sections"]["unapproved"]) == 2
    assert data["standing"] == 1
    assert any("another-repo: 1" in row for row in data["sections"]["landed"])
    assert any("docs/plans/gone.md" in row for row in data["sections"]["landed"])


def _plan(root, name, *lines):
    folder = root / "docs/plans"
    folder.mkdir(parents=True, exist_ok=True)
    (folder / name).write_text("\n".join(lines) + "\n")


NOW = dt.datetime(2026, 12, 28, 12, tzinfo=dt.timezone.utc)


def _digest(root, events=(), days=7, **more):
    ledger = root / "ledger.jsonl"
    ledger.write_text("".join((event if isinstance(event, str) else json.dumps(event)) + "\n" for event in events))
    return decision_digest.build(root, NOW - dt.timedelta(days=days), now=NOW, queue_items=[],
                                 **{"ledger_path": ledger, **more})


def test_the_full_number_is_shown_and_twenty_rows(tmp_path):
    for index in range(25):
        _plan(tmp_path, f"p{index}.md", f"# Plan {index}", '**Approval:** operator, 2026-12-27: "go"', "**Status:** SPEC")
    data = _digest(tmp_path)
    part = decision_digest.render(data).split("\n\n")[0].splitlines()
    assert part[1] == "Count: 25" and part[-1] == "… and 5 more" and len(part) == 23
    assert len(data["sections"]["approved"]) == data["counts"]["approved"] == 25


def test_the_newest_landing_and_the_window_of_approvals(tmp_path):
    _plan(tmp_path, "a.md", "# In", '**Approval:** operator, 2026-12-22: "go on"', "**Status:** LANDED 2026-12-28")
    _plan(tmp_path, "b.md", "# Out", '**Approval:** operator, 2026-12-15: "go"', "**Status:** SPEC")
    at = NOW.timestamp()
    data = _digest(tmp_path, [_event(at - 300000, "start"), _event(at - 200000, "land"), _event(at - 10, "land"), "{broken"])
    day = dt.datetime.fromtimestamp(at - 10).date().isoformat()
    assert data["sections"]["approved"] == [f"2026-12-22 — go on — In — LANDED — landed {day}"]
    assert "Broken ledger lines: 1" in decision_digest.render(data)


def test_a_date_is_the_one_of_this_computer(monkeypatch):
    monkeypatch.setenv("TZ", "America/Los_Angeles")
    time.tzset()
    try:
        evening = dt.datetime(2026, 12, 29, 1, tzinfo=dt.timezone.utc)
        rows, _ = decision_digest.landings([json.dumps(_event(evening.timestamp(), "land"))], NOW)
    finally:
        monkeypatch.undo()
        time.tzset()
    assert rows[0]["date"] == "2026-12-28"


def test_what_waits_and_what_is_over(tmp_path):
    _plan(tmp_path, "2026-12-20-new.md", "# Newer", "**Approval:** pending", "**Status:** SPEC")
    _plan(tmp_path, "2026-11-01-old.md", "# Older", "**Intent approved:** pending", "**Status:** OPEN")
    _plan(tmp_path, "undated.md", "# Undated", "**Approval:** pending", "**Status:** STUB")
    for word in ("LANDED", "VERIFIED", "LIVE-VERIFIED", "CLOSED", "SUPERSEDED"):
        _plan(tmp_path, f"over-{word}.md", f"# Over {word}", "**Approval:** pending", f"**Status:** {word}, today")
    assert _digest(tmp_path)["sections"]["waiting"] == ["Older — OPEN", "Newer — SPEC", "Undated — STUB"]


def test_no_sign_of_a_document_can_steer_the_terminal(tmp_path):
    _plan(tmp_path, "a.md", "# Ti\x1b[31mtle\x07", '**Approval:** operator, 2026-12-27: "ye\x1b]0;x\x07s"', "**Status:** \x1b[2JSPEC")
    text = decision_digest.render(_digest(tmp_path))
    assert "2026-12-27" in text and not any(ord(c) < 32 and c != "\n" or 126 < ord(c) < 160 for c in text)


def test_a_queue_that_fails_is_unknown_and_the_rest_is_there(monkeypatch, capsys, tmp_path):
    spec = importlib.util.spec_from_file_location("digest_program", ROOT / "scripts/decision-digest.py")
    program = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(program)

    def broken(**_):
        raise RuntimeError("no")

    monkeypatch.setattr(program.waiting_queue, "collect", broken)
    monkeypatch.setattr(program, "ROOT", tmp_path)
    monkeypatch.setenv("K3DM_WORKTREE_ROOT", str(tmp_path))
    (tmp_path / "ledger.jsonl").write_text("")
    _plan(tmp_path, "a.md", "# Mine", f'**Approval:** operator, {dt.date.today()}: "go"', "**Status:** SPEC")
    assert program.main([]) == 0
    text = capsys.readouterr().out
    assert "unknown: RuntimeError" in text and "— go — Mine — SPEC" in text


def test_unreadable_ledger_and_queue_are_unknown(tmp_path):
    data = decision_digest.build(tmp_path, dt.datetime.now(dt.timezone.utc), ledger_path=tmp_path / "missing",
                                 queue_items=[])
    text = decision_digest.render(data)
    assert "unknown: FileNotFoundError" in text
    assert "What you asked for or approved:\nnone" in text
    assert "Landed without an approval on record:\nunknown: FileNotFoundError" in text
    assert "standing approval" not in text


def test_clean_escapes_terminal_control_sequences():
    safe = decision_digest.clean('title\x1b[31m red\x07')
    assert "\x1b" not in safe and "\x07" not in safe


def test_cli_does_not_write_and_json_has_complete_rows(tmp_path):
    script = ROOT / "scripts/decision-digest.py"
    home = tmp_path / "home"
    state = tmp_path / "state"
    home.mkdir()
    state.mkdir()
    ledger = tmp_path / "ledger.jsonl"
    ledger.write_text("")
    before = {path.relative_to(tmp_path): path.read_bytes() for path in tmp_path.rglob("*") if path.is_file()}
    env = os.environ.copy()
    env.update({"HOME": str(home), "XDG_STATE_HOME": str(state), "K3DM_WORKTREE_ROOT": str(tmp_path)})
    result = subprocess.run([sys.executable, str(script), "--days", "7", "--json", "--offline"],
                            cwd=ROOT, env=env, text=True, capture_output=True, check=False)
    assert result.returncode == 0
    after = {path.relative_to(tmp_path): path.read_bytes() for path in tmp_path.rglob("*") if path.is_file()}
    assert after == before
    assert json.loads(result.stdout)["counts"]
    bad = subprocess.run([sys.executable, str(script), "--days", "0"], cwd=ROOT, env=env,
                         text=True, capture_output=True, check=False)
    assert bad.returncode == 2
