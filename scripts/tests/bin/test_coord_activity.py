"""Synthetic Claude transcript shape, based on a structure read dated 2026-12-02."""

import importlib.util
import json
import os
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
FIXTURE = ROOT / "scripts/tests/fixtures/coord_activity"
sys.path.insert(0, str(ROOT / "scripts/lib"))
import coord_activity  # noqa: E402


def assert_fixture(path):
    assert path.exists()
    assert path.resolve().is_relative_to(FIXTURE.resolve())


def test_fixture_spans_and_dedupe():
    assert_fixture(FIXTURE)
    data = coord_activity.analyze(FIXTURE)
    rows = data["weeks"]["2026-W49"]["activities"]
    assert rows["bug"]["messages"] == 2
    assert rows["bug"]["weighted_total"] == 36
    assert rows["conversation"]["messages"] == 1
    assert rows["subagent"]["messages"] == 1
    assert data["skipped_lines"] == 1
    assert data["no_usage"] == 1
    assert "unlabelled_share" in data["weeks"]["2026-W49"]


@pytest.mark.parametrize("tool,inp,expected", [
    ({"name": "Skill"}, {"skill": "bugfix"}, "bug"),
    ({"name": "Write"}, {"file_path": "/repo/docs/bugs/x.md"}, "bug"),
    ({"name": "Edit"}, {"file_path": "/repo/docs/foo/bugs/x.md"}, "bug"),
    ({"name": "Bash"}, {"command": "find-similar-docs x"}, "bug"),
    ({"name": "Edit"}, {"file_path": "/repo/docs/plans/review-foo.md"}, "review"),
    ({"name": "Agent"}, {}, "review"),
    ({"name": "Bash"}, {"command": "codex-dispatch start x --role review"}, "review"),
    ({"name": "Bash"}, {"command": "make codex-dispatch ROLE=review"}, "review"),
    ({"name": "Write"}, {"file_path": "/repo/docs/plans/x.md"}, "spec"),
    ({"name": "Skill"}, {"skill": "spec-review"}, "spec"),
    ({"name": "Skill"}, {"skill": "verify-dispatch"}, "verify_land"),
    ({"name": "Bash"}, {"command": "python3 -m pytest x"}, "verify_land"),
    ({"name": "Bash"}, {"command": "make test-all"}, "verify_land"),
    ({"name": "Bash"}, {"command": "make codex-dispatch"}, "dispatch"),
    ({"name": "Bash"}, {"command": "gh pr view"}, "release"),
    ({"name": "Write"}, {"file_path": "/repo/memory-bank/x"}, "memory"),
])
def test_rule_positive(tool, inp, expected):
    assert coord_activity._matches(tool, inp) == expected


@pytest.mark.parametrize("tool,inp", [
    ({"name": "Bash"}, {"command": "grep pytest x"}),
    ({"name": "Bash"}, {"command": "echo make test-only"}),
    ({"name": "Write"}, {"file_path": "/repo/docs/bugs-old/x.md"}),
    ({"name": "Edit"}, {"file_path": "/repo/docs/plans/reviewer-notes.md"}),
    ({"name": "Skill"}, {"skill": "bugfixer"}),
    ({"name": "Write"}, {"file_path": "/repo/docs/plans/bugs-old/x.md"}),
    ({"name": "Bash"}, {"command": "echo codex-dispatch start x"}),
    ({"name": "Bash"}, {"command": "echo codex-dispatch land"}),
    ({"name": "Bash"}, {"command": "echo hub-promote-extra"}),
    ({"name": "Write"}, {"file_path": "/repo/memory-bank-old/x"}),
])
def test_rule_near_miss(tool, inp):
    result = coord_activity._matches(tool, inp)
    if inp.get("file_path", "").endswith(("reviewer-notes.md", "bugs-old/x.md")):
        assert result != "review"
        if inp.get("file_path", "").endswith("bugs-old/x.md"):
            assert result != "bug"
    else:
        assert result is None


@pytest.mark.parametrize("command,expected", [
    ('cd /repo; bin/k3dm-codex-dispatch land --slug s --test "make test"', "verify_land"),
    ("git push -q origin b && bin/k3dm-codex-dispatch start --spec docs/plans/p.md --slug s", "dispatch"),
    ("/repo/bin/k3dm-codex-dispatch start --spec p --role review --parent s", "review"),
    ("bin/k3dm-codex-dispatch status s 2>&1 | tail -3", "dispatch"),
    ("cd /x\nbin/k3dm-codex-dispatch mark --slug s --state offline_tested", "verify_land"),
    ("W=/x; cd $W; env -i HOME=/h PATH=/p TZ=UTC python3 -m pytest -q t.py", "verify_land"),
    ("env -i HOME=/h PATH=/p bash --norc --noprofile -c 'bats a.bats'", "verify_land"),
    ("TZ=UTC /opt/homebrew/bin/bats a.bats", "verify_land"),
    ("cd /repo; gh pr view 5 --json state", "release"),
    ("( cd /x; TZ=UTC bats a.bats )", "verify_land"),
    ("{ bin/k3dm-codex-dispatch status s; }", "dispatch"),
    ("for s in a b; do bin/k3dm-codex-dispatch mark --slug $s --state offline_tested; done", "verify_land"),
    ("timeout 600 bin/k3dm-codex-dispatch land --slug s --no-test", "verify_land"),
    ("gh pr view 5 && bin/k3dm-codex-dispatch land --slug s", "verify_land"),
    ("bin/k3dm-codex-dispatch status s && bin/k3dm-codex-dispatch land --slug s", "verify_land"),
    ("bats a.bats && make find-similar-docs Q=x", "bug"),
    ("sleep 1 & bin/k3dm-codex-dispatch start --spec p", "dispatch"),
    ("/bin/bash -lc 'bats a.bats'", "verify_land"),
    ("env -u FOO -C /repo bats a.bats", "verify_land"),
    ("timeout -s TERM 600 bats a.bats", "verify_land"),
])
def test_real_command_shapes(command, expected):
    assert coord_activity._matches({"name": "Bash"}, {"command": command}) == expected


@pytest.mark.parametrize("command", [
    "echo bin/k3dm-codex-dispatch land",
    "grep pytest x",
    "cat bin/k3dm-codex-dispatch",
    "echo make test-only",
    "git log -- docs/bugs",
    "for f in a; do echo bats; done",
    "cat > /x <<'EOF'\nbats a.bats\nbin/k3dm-codex-dispatch land --slug s\nEOF",
    "python3 - <<EOF\nbats x\nEOF",
])
def test_real_command_near_misses(command):
    assert coord_activity._matches({"name": "Bash"}, {"command": command}) is None


def test_output_redaction_and_no_writes(tmp_path):
    assert_fixture(FIXTURE)
    before = sorted(str(p.relative_to(FIXTURE)) for p in FIXTURE.rglob("*"))
    scratch_before = sorted(str(p.relative_to(tmp_path)) for p in tmp_path.rglob("*"))
    env = dict(os.environ, HOME=str(tmp_path), PYTHONDONTWRITEBYTECODE="1", TZ="UTC")
    result = subprocess.run([str(ROOT / "bin/k3dm-coord-activity"), "--json", "--project-dir", str(FIXTURE)],
                            cwd=tmp_path, env=env, capture_output=True, text=True, check=True)
    after = sorted(str(p.relative_to(FIXTURE)) for p in FIXTURE.rglob("*"))
    scratch_after = sorted(str(p.relative_to(tmp_path)) for p in tmp_path.rglob("*"))
    output = result.stdout + result.stderr
    for canary in ("CANARY_PRIVATE_TEXT", "FAKE_SECRET_TOKEN", "/repo/docs/bugs/private.md",
                   "session-secret", "SESSION_PRIVATE_ID", "THIS_UNPARSEABLE_CANARY",
                   str(FIXTURE), "session.jsonl"):
        assert canary not in output
    assert before == after
    assert scratch_before == scratch_after
    scratch = subprocess.run([str(ROOT / "bin/k3dm-coord-activity"), "--json"], cwd=ROOT,
                             env=env, capture_output=True, text=True, check=True)
    assert json.loads(scratch.stdout)["weeks"] == {}


def test_since_filters_utc():
    assert_fixture(FIXTURE)
    assert "2026-W49" in coord_activity.analyze(
        FIXTURE, since=__import__("datetime").date(2026, 12, 2)
    )["weeks"]
    assert coord_activity.analyze(FIXTURE, since=__import__("datetime").date(2026, 12, 4))["weeks"] == {}


def test_rollup_parity():
    assert_fixture(FIXTURE)
    from importlib.machinery import SourceFileLoader

    loader = SourceFileLoader("dispatch_metrics", str(ROOT / "bin/k3dm-dispatch-metrics"))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    context = {}
    module._claude_rollup(FIXTURE, FIXTURE.parent / "metrics-cache.json", context)
    records = json.loads((FIXTURE.parent / "metrics-cache.json").read_text())["records"]
    expected = sum(r["input"] + r["output"] + r["cache_5m"] + r["cache_1h"] + r["cache_read"]
                   for r in records.values() if r["model"] != "<synthetic>")
    actual = sum(row["input"] + row["output"] + row["cache_creation"] + row["cache_read"]
                 for value in coord_activity.analyze(FIXTURE)["weeks"].values()
                 for row in value["activities"].values())
    assert actual == expected
    (FIXTURE.parent / "metrics-cache.json").unlink(missing_ok=True)
