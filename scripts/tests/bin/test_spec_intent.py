import os
import shutil
import subprocess
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))

import json

import pytest

from scripts.lib import spec_intent
from scripts.lib.approval_source import approval_code


def check(path, *, start_date=spec_intent.dt.date(2026, 12, 30), **options):
    """The tests of the form use the last day before an approval needs a source."""
    return spec_intent.check(path, start_date=start_date, **options)


def _spec(tmp_path: Path, filed: str, evidence: str, approved: str = "") -> Path:
    root = tmp_path / "scratch-specs"
    root.mkdir(exist_ok=True)
    path = root / "fixture.md"
    path.write_text(
        f"**Filed:** {filed}\n{approved}\n## Acceptance\n```yaml\n"
        f"must: []\nmust_not: []\nevidence:\n{evidence}\n```\n",
        encoding="utf-8",
    )
    assert root != Path(__file__).resolve().parents[3] / "docs/plans"
    return path


def test_approved_recent_spec_passes(tmp_path):
    path = _spec(
        tmp_path,
        "2026-11-07",
        "  - id: E1\n    intent: >-\n      You will see a result. It failed if absent.\n",
        "**Intent approved:** operator, 2026-11-07",
    )
    assert check(path) == []


def test_missing_evidence_intent_names_gap(tmp_path):
    path = _spec(tmp_path, "2026-11-08", "  - id: E1\n    kind: offline\n")
    assert check(path) == [
        "evidence item E1 is missing intent",
        "missing **Intent approved:** header",
    ]


def test_empty_block_intent_is_missing(tmp_path):
    path = _spec(
        tmp_path,
        "2026-11-08",
        "  - id: E1\n    intent: >-\n\n",
        "**Intent approved:** operator, 2026-11-08",
    )
    assert check(path) == ["evidence item E1 is missing intent"]


def test_intents_without_approval_are_refused(tmp_path):
    path = _spec(tmp_path, "2026-11-08", "  - id: E1\n    intent: visible result\n")
    assert check(path) == ["missing **Intent approved:** header"]


def test_start_date_before_rule_date_is_exempt(tmp_path):
    path = _spec(tmp_path, "2026-11-06", "  - id: E1\n")
    from datetime import date

    assert check(path, start_date=date(2026, 11, 7)) == []
    assert check(path, start_date=date(2026, 11, 8)) == [
        "evidence item E1 is missing intent",
        "missing **Intent approved:** header",
    ]


def test_start_date_is_used_when_filed_is_absent(tmp_path):
    path = _spec(tmp_path, "2026-11-08", "  - id: E1\n")
    text = path.read_text(encoding="utf-8").replace("**Filed:** 2026-11-08\n", "")
    path.write_text(text, encoding="utf-8")
    from datetime import date

    assert check(path, start_date=date(2026, 11, 6)) == []


def test_positive_control_accepts_complete_recent_spec(tmp_path):
    path = _spec(
        tmp_path,
        "2026-11-08",
        "  - id: E1\n    intent: visible result\n",
        "**Intent approved:** operator, 2026-11-08",
    )
    assert check(path) == []


def test_operator_header_without_source_is_refused_from_rule_start(tmp_path):
    from datetime import date

    path = _spec(
        tmp_path,
        "2026-12-28",
        "  - id: E1\n    kind: offline\n    intent: A bound check.\n",
        "**Intent approved:** operator, 2026-12-28",
    )
    projects = tmp_path / "scratch-claude-projects"
    projects.mkdir()
    gaps = check(path, name="docs/bugs/fixture.md", start_date=date(2026, 12, 31), projects_dir=projects)
    assert len(gaps) == 1 and "no plain yes of the operator found for checks-" in gaps[0]


def test_old_filed_date_without_intent_is_refused_today(tmp_path):
    path = _spec(tmp_path, "2026-10-26", "  - id: E1\n")
    assert check(path) == [
        "evidence item E1 is missing intent",
        "missing **Intent approved:** header",
    ]


def test_old_filed_date_with_complete_approval_is_accepted_today(tmp_path):
    path = _spec(
        tmp_path,
        "2026-10-26",
        "  - id: E1\n    intent: visible result\n",
        "**Intent approved:** operator, 2026-12-07",
    )
    assert check(path) == []


def test_missing_filed_line_is_gated_today(tmp_path):
    path = _spec(tmp_path, "2026-10-26", "  - id: E1\n")
    text = path.read_text(encoding="utf-8").replace("**Filed:** 2026-10-26\n", "")
    path.write_text(text, encoding="utf-8")
    assert check(path) == [
        "evidence item E1 is missing intent",
        "missing **Intent approved:** header",
    ]


def test_block_item_missing_intent_refused(tmp_path):
    path = _spec(
        tmp_path,
        "2026-11-08",
        "  - id: E1\n    kind: offline\n",
        "**Intent approved:** operator, 2026-11-08",
    )
    assert check(path) == ["evidence item E1 is missing intent"]


def test_flow_item_missing_intent_refused(tmp_path):
    path = _spec(
        tmp_path,
        "2026-11-08",
        "  - {id: E1, proves: [M1], kind: offline}\n",
        "**Intent approved:** operator, 2026-11-08",
    )
    assert check(path) == ["evidence item E1 is missing intent"]


def test_flow_item_empty_intent_refused(tmp_path):
    path = _spec(
        tmp_path,
        "2026-11-08",
        '  - {id: E1, intent: ""}\n',
        "**Intent approved:** operator, 2026-11-08",
    )
    assert check(path) == ["evidence item E1 is missing intent"]


def test_flow_item_multiline_missing_intent_refused(tmp_path):
    path = _spec(
        tmp_path,
        "2026-11-08",
        "  - {id: E1,\n     proves: [M1],\n     kind: offline}\n",
        "**Intent approved:** operator, 2026-11-08",
    )
    assert check(path) == ["evidence item E1 is missing intent"]


def test_flow_item_without_id_missing_intent_refused(tmp_path):
    path = _spec(
        tmp_path,
        "2026-11-08",
        "  - {proves: [M1], offline: true}\n",
        "**Intent approved:** operator, 2026-11-08",
    )
    assert check(path) == ["evidence item 1 is missing intent"]


def test_mixed_block_and_flow_evidence_names_failing_item(tmp_path):
    path = _spec(
        tmp_path,
        "2026-11-08",
        "  - id: E1\n    intent: visible result\n  - {kind: live}\n",
        "**Intent approved:** operator, 2026-11-08",
    )
    assert check(path) == ["evidence item 2 is missing intent"]


def test_flow_item_intent_in_quoted_text_refused(tmp_path):
    path = _spec(
        tmp_path,
        "2026-11-08",
        '  - {id: E1, text: "the intent: is shown"}\n',
        "**Intent approved:** operator, 2026-11-08",
    )
    assert check(path) == ["evidence item E1 is missing intent"]


def test_flow_item_with_intent_accepted(tmp_path):
    path = _spec(
        tmp_path,
        "2026-11-08",
        '  - {id: E1, intent: "You will see a result."}\n',
        "**Intent approved:** operator, 2026-11-08",
    )
    assert check(path) == []


def test_intent_approved_header_trailing_note_refused(tmp_path):
    path = _spec(
        tmp_path,
        "2026-11-08",
        "  - id: E1\n    intent: visible result\n",
        '**Intent approved:** operator, 2026-11-08 ("approved")',
    )
    assert check(path) == [
        "**Intent approved:** line must end at the date (operator, YYYY-MM-DD); put any note on another line"
    ]


def test_intent_approved_header_pending_refused(tmp_path):
    path = _spec(
        tmp_path,
        "2026-11-08",
        "  - id: E1\n    intent: visible result\n",
        "**Intent approved:** pending — operator",
    )
    assert check(path) == ["missing **Intent approved:** header"]


def test_unreadable_evidence_item_refused(tmp_path):
    path = _spec(
        tmp_path,
        "2026-11-08",
        "  - {id: E1, proves: [M1]\n",
        "**Intent approved:** operator, 2026-11-08",
    )
    assert check(path) == ["evidence item E1 is not a mapping the checker can read"]


def test_keyed_flow_items_with_intent_accepted(tmp_path):
    path = _spec(
        tmp_path,
        "2026-11-08",
        '  - E1: {proves: [M1, N1], offline: true, intent: "a rollback keeps CVE image pins ..."}\n'
        '  - E2: {proves: [M2, N3], offline: true, intent: "before you type promote, you see ..."}\n',
        "**Intent approved:** operator, 2026-11-08",
    )
    assert check(path) == []


def test_keyed_flow_item_missing_intent_refused(tmp_path):
    path = _spec(
        tmp_path,
        "2026-11-08",
        "  - E3: {proves: [M1], offline: true}\n",
        "**Intent approved:** operator, 2026-11-08",
    )
    assert check(path) == ["evidence item E3 is missing intent"]


def test_mixed_keyed_flow_and_block_evidence_names_failing_item(tmp_path):
    path = _spec(
        tmp_path,
        "2026-11-08",
        '  - E1: {proves: [M1], offline: true, intent: "visible result"}\n'
        "  - id: E2\n"
        "    kind: offline\n",
        "**Intent approved:** operator, 2026-11-08",
    )
    assert check(path) == ["evidence item E2 is missing intent"]


def test_keyed_flow_item_unreadable_refused(tmp_path):
    path = _spec(
        tmp_path,
        "2026-11-08",
        "  - E4: {proves: [M1]\n",
        "**Intent approved:** operator, 2026-11-08",
    )
    assert check(path) == ["evidence item E4 is not a mapping the checker can read"]


def test_checker_subprocess_without_yaml_dependency(tmp_path):
    module = tmp_path / "spec_intent.py"
    source = (Path(__file__).resolve().parents[2] / "lib/spec_intent.py").read_text(
        encoding="utf-8"
    )
    if os.environ.get("SPEC_INTENT_CHECKER_BASELINE") == "1":
        source = source.replace(
            "from __future__ import annotations\n",
            "from __future__ import annotations\n\nimport yaml\n",
            1,
        )
        module.write_text(source, encoding="utf-8")
    # The program reads today's date. This test is about the yaml import, so the later rule stays out of it.
    rule = "SOURCE_RULE_DATE = dt.date(2026, 12, 31)"
    assert source.count(rule) == 1
    source = source.replace(rule, "SOURCE_RULE_DATE = dt.date.max")
    module.write_text(source, encoding="utf-8")
    shutil.copy2(Path(__file__).resolve().parents[2] / "lib/approval_source.py", tmp_path / "approval_source.py")
    isolated = shutil.which("python3")
    assert isolated
    poison = tmp_path / "no-yaml"
    poison.mkdir()
    (poison / "yaml.py").write_text("raise ImportError('yaml must not be imported')\n")
    env = os.environ.copy()
    env["PYTHONPATH"] = str(poison)

    old = _spec(tmp_path, "2026-11-07", "not: valid: yaml: [", "")
    old_result = subprocess.run(
        [isolated, "-I", str(module), str(old)], capture_output=True, text=True, env=env
    )
    assert old_result.returncode == 1, old_result.stdout + old_result.stderr
    assert "spec-intent:" in old_result.stderr
    # agent-audit: allow assert-removed the old-spec assertion now expects a refusal; the no-yaml-import point is kept
    assert "yaml must not be imported" not in old_result.stdout + old_result.stderr

    recent = _spec(
        tmp_path,
        "2026-11-08",
        "  - id: E1\n    intent: >-\n      Visible result.\n",
        "**Intent approved:** operator, 2026-11-08",
    )
    recent_result = subprocess.run(
        [isolated, "-I", str(module), str(recent)], capture_output=True, text=True, env=env
    )
    assert recent_result.returncode == 0, recent_result.stdout + recent_result.stderr


def test_all_existing_specs_are_exempt_as_of_this_commit():
    if os.environ.get("SPEC_INTENT_DATE_BASELINE") == "1":
        spec_intent.INTENT_RULE_DATE = spec_intent.dt.date(2026, 11, 7)
    repo = Path(__file__).resolve().parents[3]
    specs = list((repo / "docs/plans").glob("*.md")) + list((repo / "docs/bugs").glob("*.md"))
    assert specs
    assert all(path.is_file() for path in specs)
    gaps = {}
    existing = subprocess.run(
        ["git", "-C", str(repo), "ls-tree", "-r", "--name-only", "c5d28596", "--", "docs/plans", "docs/bugs"],
        check=True, capture_output=True, text=True,
    ).stdout.splitlines()
    assert len(existing) > 500
    specs = [path for path in specs if str(path.relative_to(repo)) in existing]
    baseline_date = spec_intent.dt.date.fromisoformat(subprocess.run(
        ["git", "-C", str(repo), "log", "-1", "--format=%cs", "c5d28596"],
        check=True, capture_output=True, text=True,
    ).stdout.strip())
    for path in specs:
        result = check(path, start_date=baseline_date)
        if result:
            gaps[str(path.relative_to(repo))] = result
    assert gaps == {}


def _scratch_dispatch_repo(tmp_path: Path, monkeypatch, *, baseline: bool = False):
    source_repo = Path(__file__).resolve().parents[3]
    repo = tmp_path / "dispatch-fixture"
    repo.mkdir()
    assert repo != source_repo
    (repo / "bin").mkdir()
    (repo / "scripts/lib").mkdir(parents=True)
    dispatcher = source_repo / "bin/k3dm-codex-dispatch"
    dispatcher_text = dispatcher.read_text(encoding="utf-8")
    gate = '''  local spec_intent_output spec_intent_rc
  if spec_intent_output="$(python3 "$_dispatch_script_dir/../scripts/lib/spec_intent.py" "$_dispatch_repo_root/$spec" 2>&1)"; then
    :
  else
    spec_intent_rc=$?
    if (( spec_intent_rc == 1 )); then
      _dispatch_error "refused: ${spec_intent_output}"
    fi
    _dispatch_error "spec-intent checker failed (rc ${spec_intent_rc}): ${spec_intent_output}"
  fi
'''
    if baseline:
        assert gate in dispatcher_text
        dispatcher_text = dispatcher_text.replace(gate, "", 1)
    (repo / "bin/k3dm-codex-dispatch").write_text(dispatcher_text, encoding="utf-8")
    (repo / "bin/k3dm-codex-dispatch").chmod(0o755)
    shutil.copy2(source_repo / "bin/k3dm-clean-env", repo / "bin/k3dm-clean-env")
    shutil.copytree(source_repo / "scripts/etc/worker-shell", repo / "scripts/etc/worker-shell")
    shutil.copy2(source_repo / "scripts/lib/system.sh", repo / "scripts/lib/system.sh")
    shutil.copy2(source_repo / "scripts/lib/spec_intent.py", repo / "scripts/lib/spec_intent.py")
    shutil.copy2(source_repo / "scripts/lib/approval_source.py", repo / "scripts/lib/approval_source.py")
    shutil.copytree(source_repo / "scripts/lib/foundation", repo / "scripts/lib/foundation")

    stub_bin = tmp_path / "stub-bin"
    stub_bin.mkdir()
    marker = tmp_path / "agent-started"
    stub = stub_bin / "codex"
    stub.write_text(f"#!/bin/sh\nprintf started > '{marker}'\nexit 88\n", encoding="utf-8")
    stub.chmod(0o755)
    (stub_bin / "agy").write_text(stub.read_text(encoding="utf-8"), encoding="utf-8")
    (stub_bin / "agy").chmod(0o755)

    subprocess.run(["git", "init", "-q", "-b", "k3d-manager-v1.43.15", str(repo)], check=True)
    fixture_root = subprocess.check_output(
        ["git", "-C", str(repo), "rev-parse", "--show-toplevel"], text=True
    ).strip()
    assert Path(fixture_root).resolve() == repo.resolve()
    assert Path(fixture_root).resolve() != source_repo.resolve()
    subprocess.run(["git", "-C", str(repo), "config", "user.name", "Fixture"], check=True)
    subprocess.run(["git", "-C", str(repo), "config", "user.email", "fixture@example.invalid"], check=True)
    subprocess.run(["git", "-C", str(repo), "add", "bin", "scripts"], check=True)
    subprocess.run(["git", "-C", str(repo), "commit", "-qm", "fixture dispatcher"], check=True)

    env = os.environ.copy()
    env["HOME"] = str(tmp_path / "home")
    Path(env["HOME"]).mkdir()
    env["PATH"] = f"{stub_bin}{os.pathsep}{env['PATH']}"
    monkeypatch.setenv("SPEC_INTENT_TEST_BASELINE", "1" if baseline else "0")
    return repo, marker, env


def _write_yes(folder: Path, code: str, question: str = "Do you approve?") -> Path:
    assert folder.resolve() != (Path.home() / ".claude/projects").resolve()
    folder.mkdir(parents=True, exist_ok=True)
    now = spec_intent.dt.datetime.now(spec_intent.dt.timezone.utc).isoformat()
    rows = [
        {"type": "assistant", "timestamp": now, "message": {"content": [{"type": "text", "text": f"{question} {code}"}]}},
        {"type": "user", "timestamp": now, "sessionId": "fixture", "origin": {"kind": "human"}, "promptSource": "typed",
         "entrypoint": "cli", "message": {"content": "yes"}},
    ]
    (folder / "session.jsonl").write_text("".join(json.dumps(row) + "\n" for row in rows), encoding="utf-8")
    return folder


def _code(path: Path, name: str) -> str:
    text = path.read_text(encoding="utf-8")
    items, must, must_not, problems = spec_intent._acceptance(text)
    assert not problems
    return approval_code(name, items, must, must_not, spec_intent._files(text)[0])


def _give_yes(repo: Path, env, spec: Path) -> None:
    _write_yes(Path(env["HOME"]) / ".claude/projects/test", _code(spec, "specs/fixture.md"))


def _run_dispatch(
    repo: Path, env, evidence: str, approved: str = "", filed: str = "2026-11-08"
):
    spec = repo / "specs/fixture.md"
    spec.parent.mkdir(exist_ok=True)
    spec.write_text(
        f"**Filed:** {filed}\n"
        f"{approved}\n## Files\n- `scripts/lib/spec_intent.py`\n"
        f"## Acceptance\n```yaml\nmust: []\nmust_not: []\nevidence:\n{evidence}```\n",
        encoding="utf-8",
    )
    subprocess.run(["git", "-C", str(repo), "add", "specs/fixture.md"], check=True)
    subprocess.run(["git", "-C", str(repo), "commit", "-qm", "fixture spec"], check=True)
    if "operator," in approved:
        _give_yes(repo, env, spec)
    return subprocess.run(
        [str(repo / "bin/k3dm-codex-dispatch"), "start", "--spec", "specs/fixture.md"],
        cwd=repo,
        env=env,
        capture_output=True,
        text=True,
    )


def test_dispatch_n1_refuses_missing_intent_before_agent_launch(tmp_path, monkeypatch):
    baseline = os.environ.get("SPEC_INTENT_TEST_BASELINE") == "1"
    repo, marker, env = _scratch_dispatch_repo(tmp_path, monkeypatch, baseline=baseline)
    result = _run_dispatch(repo, env, "  - id: E1\n    kind: offline\n")
    output = result.stdout + result.stderr
    assert result.returncode != 0
    assert "evidence item E1" in output
    assert not marker.exists()


def test_dispatch_n2_refuses_missing_approval_before_agent_launch(tmp_path, monkeypatch):
    baseline = os.environ.get("SPEC_INTENT_TEST_BASELINE") == "1"
    repo, marker, env = _scratch_dispatch_repo(tmp_path, monkeypatch, baseline=baseline)
    result = _run_dispatch(
        repo,
        env,
        "  - id: E1\n    intent: Visible result.\n",
    )
    output = result.stdout + result.stderr
    assert result.returncode != 0
    assert "missing **Intent approved:** header" in output
    assert not marker.exists()


def test_dispatch_positive_control_passes_intent_gate_before_offline_fetch_failure(
    tmp_path, monkeypatch
):
    repo, marker, env = _scratch_dispatch_repo(tmp_path, monkeypatch)
    result = _run_dispatch(
        repo,
        env,
        "  - id: E1\n    intent: Visible result.\n",
        "**Intent approved:** operator, 2026-11-08",
    )
    output = result.stdout + result.stderr
    assert result.returncode != 0
    assert "could not fetch origin/" in output
    assert "spec intent approval is required" not in output
    assert not marker.exists()


def test_dispatch_start_refuses_old_filed_spec_before_agent_launch(tmp_path, monkeypatch):
    repo, marker, env = _scratch_dispatch_repo(tmp_path, monkeypatch)
    assert repo != Path(__file__).resolve().parents[3]
    assert not marker.exists()
    refused = _run_dispatch(
        repo,
        env,
        "  - id: E1\n    kind: offline\n",
        filed="2026-10-26",
    )
    refused_output = refused.stdout + refused.stderr
    assert refused.returncode != 0
    assert "evidence item E1" in refused_output
    assert not marker.exists()

    accepted = _run_dispatch(
        repo,
        env,
        "  - id: E1\n    intent: Visible result.\n",
        "**Intent approved:** operator, 2026-12-07",
        filed="2026-10-26",
    )
    accepted_output = accepted.stdout + accepted.stderr
    assert accepted.returncode != 0
    assert "could not fetch origin/" in accepted_output
    assert "spec-intent:" not in accepted_output
    assert not marker.exists()


def test_dispatch_flow_item_missing_intent_refused_before_agent_launch(
    tmp_path, monkeypatch
):
    repo, marker, env = _scratch_dispatch_repo(tmp_path, monkeypatch)
    result = _run_dispatch(
        repo,
        env,
        "  - {id: E1, proves: [M1], kind: offline}\n",
        "**Intent approved:** operator, 2026-11-08",
    )
    output = result.stdout + result.stderr
    assert result.returncode != 0
    assert "evidence item E1" in output
    assert not marker.exists()


def test_dispatch_flow_item_positive_control_passes_intent_gate(
    tmp_path, monkeypatch
):
    repo, marker, env = _scratch_dispatch_repo(tmp_path, monkeypatch)
    result = _run_dispatch(
        repo,
        env,
        "  - {id: E1, intent: Visible result.}\n",
        "**Intent approved:** operator, 2026-11-08",
    )
    output = result.stdout + result.stderr
    assert result.returncode != 0
    assert "could not fetch origin/" in output
    assert "spec intent approval is required" not in output
    assert not marker.exists()


# Numbers refer to the tests of docs/bugs/2026-12-29-spec-gate-accepts-an-approval-nobody-gave.md.
IN_FORCE = spec_intent.dt.date(2026, 12, 31)
WORDS = "one commit undoes it; it touches no live system; no choice about access; it repairs a recorded bug"


def test_10_the_real_case_a_yes_to_another_question(tmp_path):
    path = _spec(tmp_path, "2026-12-28", "  - id: E1\n    kind: offline\n    intent: The repair works.\n",
                 "**Intent approved:** operator, 2026-12-28")
    code = _code(path, "docs/bugs/repair.md")
    logs = _write_yes(tmp_path / "logs", "", "May I run the check, read-only?")
    gaps = check(path, name="docs/bugs/repair.md", start_date=IN_FORCE, projects_dir=logs)
    assert len(gaps) == 1 and gaps[0].startswith(f"no plain yes of the operator found for {code}")
    _write_yes(logs, code)
    assert check(path, name="docs/bugs/repair.md", start_date=IN_FORCE, projects_dir=logs) == []
    assert len(check(path, name="docs/bugs/other.md", start_date=IN_FORCE, projects_dir=logs)) == 1


def test_12_the_day_of_the_start_decides(tmp_path):
    for filed in ("2026-10-01", "2027-02-01"):
        path = _spec(tmp_path, filed, "  - id: E1\n    intent: Visible.\n", f"**Intent approved:** operator, {filed}")
        assert check(path, start_date=IN_FORCE, projects_dir=tmp_path)
        assert check(path, projects_dir=tmp_path) == []


@pytest.mark.parametrize("approver", ["operator (per board)", "security lead", "test", "operators"])
def test_11_only_two_approvers(tmp_path, approver):
    path = _spec(tmp_path, "2026-12-30", "  - id: E1\n    intent: Visible.\n", f"**Intent approved:** {approver}, 2026-12-30")
    assert check(path) == ["**Intent approved:** must name exactly operator or standing approval"]


def _standing(tmp_path, *files, words=WORDS, name="docs/bugs/s.md", body=""):
    rows = "".join(f"| `{path}` | edit |\n" for path in files)
    path = tmp_path / "standing.md"
    path.write_text("# S\n\n**Intent approved:** standing approval, 2026-12-31\n"
                    + (f"**Intent approval words:** {words}\n" if words else "")
                    + (f"\n## Files\n\n| File | Change |\n|---|---|\n{rows}" if files else "") + body, encoding="utf-8")
    return check(path, name=name, start_date=IN_FORCE, projects_dir=tmp_path / "no-logs")


LISTED = ("docs/howto/x.md", "CHANGELOG.md", "scripts/tests/fixtures/x.json",
          "scripts/etc/argocd/platform-ops/grafana-dashboard-bugs.yaml")


def test_11_control_listed_files_pass_without_a_log(tmp_path):
    assert _standing(tmp_path, *LISTED) == []
    assert _standing(tmp_path, *(f"k3d-manager:{path}" for path in LISTED)) == []


@pytest.mark.parametrize("path", [
    "scripts/etc/agents/standing-approval.list", "bin/k3dm-webhook", "scripts/plugins/vault.sh", "scripts/lib/spec_intent.py",
    "scripts/lib/approval_source.py", "scripts/lib/secret_argv.py", "Makefile", ".githooks/pre-commit", ".github/workflows/ci.yml",
    ".claude/settings.json", "scripts/check-bug-status.py", "CLAUDE.md", "AGENTS.md", "GEMINI.md", "docs/process/rules.md",
    "docs/security/zero-trust.md", "docs/Process/rules.md", "security-checks:docs/x.md",
])
def test_11_the_core_is_refused(tmp_path, path):
    assert _standing(tmp_path, "docs/howto/x.md", path) == [f"standing approval cannot touch the fixed core: {path}; ask the operator"]


@pytest.mark.parametrize("path", [
    "scripts/lib/system.sh", "docs/x/../../bin/y", "docs/x/../y.md", "/docs/x.md", "docs/./x.md", "docs/x.sh", "changelog.md", "Docs/x.md",
    "scripts/tests/fixtures/run.sh", "scripts/tests/fixtures/conftest.py", "scripts/tests/bin/test_dispatch_metrics.py",
    "tw-stock-demo:docs/x.md",
])
def test_11_a_path_that_is_not_on_the_list_is_named(tmp_path, path):
    assert _standing(tmp_path, "docs/howto/x.md", path) == [f"standing approval path is not on the list: {path}; ask the operator"]


def test_11_other_projects_are_refused(tmp_path):
    assert "fixed core" in _standing(tmp_path, "docs/x.md", name="security-checks:docs/bugs/s.md")[0]
    assert "not on the list" in _standing(tmp_path, "docs/x.md", name="t-rex:docs/bugs/s.md")[0]


def test_11_form_of_the_spec(tmp_path):
    assert "naming the four points" in _standing(tmp_path, "docs/x.md", words="")[0]
    assert "naming the four points" in _standing(tmp_path, "docs/x.md", words="it is small")[0]
    assert "needs a Files section" in _standing(tmp_path)[0]
    assert "cannot read a path" in _standing(tmp_path, "docs/x.md", body="| all the rest | edit |\n")[0]
    assert "docs/bugs spec or name its approved plan" in _standing(tmp_path, "docs/x.md", name="docs/howto/s.md")[0]
    assert _standing(tmp_path, "docs/x.md", name="docs/plans/s.md", body="\nPart of docs/plans/parent.md.\n") == []
    assert "bin/x" in _standing(tmp_path, "docs/x.md", body="\nAlso `bin/x`.\n")[0]


@pytest.mark.parametrize("content", [
    pytest.param(None, id="missing"), pytest.param("# only a comment\n", id="empty"),
    pytest.param("k3d-manager:docs/\nk3d-manager:bin/x\n", id="core"), pytest.param("docs/\n", id="no-project"),
    pytest.param("k3d-manager:docs/\nsecurity-checks:docs/\n", id="security-checks"),
])
def test_11_a_bad_list_lets_nothing_pass(tmp_path, monkeypatch, content):
    listing = tmp_path / "standing.list"
    monkeypatch.setattr(spec_intent, "STANDING_LIST", listing)
    listing.write_text("k3d-manager:docs/\n", encoding="utf-8")
    assert _standing(tmp_path, "docs/x.md") == []
    listing.unlink()
    if content is not None:
        listing.write_text(content, encoding="utf-8")
    gaps = _standing(tmp_path, "docs/x.md")
    assert any("nothing passes" in gap for gap in gaps) and any("docs/x.md" in gap for gap in gaps)


def test_11_a_symbolic_link_is_refused(tmp_path, monkeypatch):
    root = tmp_path / "root"
    (root / "docs/real").mkdir(parents=True)
    (root / "docs/link").symlink_to(root / "docs/real")
    monkeypatch.setattr(spec_intent, "REPO_ROOT", root)
    assert _standing(tmp_path, "docs/real/x.md") == []
    assert "symbolic link" in _standing(tmp_path, "docs/link/x.md")[0]


@pytest.mark.parametrize("evidence", [
    pytest.param("  - {id: E1, kind: offline, intent: WORDS}\n", id="flow"),
    pytest.param("  - E1: {kind: offline, intent: WORDS}\n", id="keyed-flow"),
    pytest.param("  - kind: offline\n    id: E1\n    intent: >-\n      WORDS\n      and more\n", id="block-text"),
    pytest.param("  - id: E1\n    kind: offline\n    intent: Look,\n      WORDS\n", id="continued-line"),
])
def test_8_the_intent_is_bound_in_every_form(tmp_path, evidence):
    codes = set()
    for words in ("You see it", "You see nothing"):
        path = _spec(tmp_path, "2026-12-31", evidence.replace("WORDS", words))
        items = spec_intent._acceptance(path.read_text(encoding="utf-8"))[0]
        assert items[0]["id"] == "E1" and words in items[0]["intent"]
        codes.add(_code(path, "s"))
    assert len(codes) == 2


@pytest.mark.parametrize("block", [
    pytest.param("must:\n  M1: a named line\n", id="mapping"), pytest.param("must: [one, two]\n", id="flow-list"),
    pytest.param("must:\n  - one\nmust:\n  - two\n", id="twice"), pytest.param("evidence:\n  - just words\n", id="no-mapping"),
    pytest.param("evidence:\n  - id: E1\n    intent: one\n    intent: two\n", id="key-twice"),
])
def test_8_what_cannot_be_bound_is_refused(tmp_path, block):
    path = tmp_path / "s.md"
    path.write_text(f"**Intent approved:** operator, 2026-12-31\n\n## Acceptance\n\n```yaml\n{block}```\n", encoding="utf-8")
    assert any("the code cannot cover all checks" in gap for gap in check(path, start_date=IN_FORCE, projects_dir=tmp_path))


def test_8_each_path_that_the_dispatcher_allows_is_bound():
    text = "## Files\n\n| File | Change |\n|---|---|\n| `a`, `b` | like `c` |\n\n- `d`\n\n## Next\n`e`\n"
    assert spec_intent._files(text) == (["a", "b", "c", "d"], [])
