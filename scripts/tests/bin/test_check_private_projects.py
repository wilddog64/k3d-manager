"""Offline checks for private-project document placement."""

import importlib.util
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
SPEC = importlib.util.spec_from_file_location(
    "check_private_projects", ROOT / "scripts/check-private-projects.py"
)
CHECK = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(CHECK)


def git(repo, *args):
    return subprocess.run(
        ["git", "-C", str(repo), *args], capture_output=True, text=True, check=True
    )


def scratch_repo(tmp_path, projects="tw-stock-demo|tw-stock,ai-stock\nt-rex|trex\n"):
    repo = tmp_path / "scratch-repo"
    repo.mkdir()
    (repo / "docs/plans").mkdir(parents=True)
    (repo / "docs/bugs").mkdir()
    (repo / "docs/issues").mkdir()
    (repo / "scripts/etc").mkdir(parents=True)
    (repo / "scripts/etc/projects-private.list").write_text(projects, encoding="utf-8")
    (repo / "README.md").write_text("fixture target: scratch repository\n", encoding="utf-8")
    shutil.copy2(ROOT / "scripts/check-private-projects.py", repo / "scripts/check-private-projects.py")
    git(repo, "init", "-q")
    git(repo, "config", "user.email", "test@example.invalid")
    git(repo, "config", "user.name", "Scratch Test")
    git(repo, "add", ".")
    git(repo, "commit", "-qm", "fixture base")
    return repo


def run_check(repo):
    assert repo.name == "scratch-repo", "fixture must target the scratch repository"
    return subprocess.run(
        ["python3", str(ROOT / "scripts/check-private-projects.py")],
        cwd=repo, capture_output=True, text=True, check=False,
    )


def add_doc(repo, path, text):
    target = repo / path
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(text, encoding="utf-8")
    git(repo, "add", path)
    return target


def test_new_private_project_plan_is_refused_with_destination(tmp_path):
    repo = scratch_repo(tmp_path)
    add_doc(repo, "docs/plans/tw-stock-demo-plan.md", "# Shared dashboard\n")
    result = run_check(repo)
    assert result.returncode == 1
    assert "tw-stock-demo repository" in result.stderr


def test_new_private_project_bug_title_alias_is_refused(tmp_path):
    repo = scratch_repo(tmp_path)
    add_doc(repo, "docs/bugs/new.md", "# ai-stock has a defect\n")
    result = run_check(repo)
    assert result.returncode == 1
    assert "tw-stock-demo repository" in result.stderr


@pytest.mark.parametrize("path", ["docs/plans/t-rex-plan.md", "docs/issues/trex-review.md"])
def test_private_project_header_reason_allows_new_document(tmp_path, path):
    repo = scratch_repo(tmp_path)
    add_doc(repo, path, "# Shared interface\n\n**Belongs here:** platform integration contract\n")
    assert run_check(repo).returncode == 0


def test_added_idea_row_checks_bold_title_and_accepts_reason(tmp_path):
    repo = scratch_repo(tmp_path)
    ideas = repo / "docs/ideas.md"
    ideas.parent.mkdir(parents=True, exist_ok=True)
    ideas.write_text("| Date | Idea |\n", encoding="utf-8")
    git(repo, "add", "docs/ideas.md")
    git(repo, "commit", "-qm", "ideas base")
    ideas.write_text(
        "| Date | Idea |\n| 2026-12-30 | **t-rex panel**; **Belongs here:** shared tooling contract |\n",
        encoding="utf-8",
    )
    git(repo, "add", "docs/ideas.md")
    result = run_check(repo)
    assert result.returncode == 0, result.stderr


def test_added_private_idea_row_is_refused(tmp_path):
    repo = scratch_repo(tmp_path)
    ideas = repo / "docs/ideas.md"
    ideas.parent.mkdir(parents=True, exist_ok=True)
    ideas.write_text("| Date | Idea |\n", encoding="utf-8")
    git(repo, "add", "docs/ideas.md")
    git(repo, "commit", "-qm", "ideas base")
    ideas.write_text("| Date | Idea |\n| 2026-12-30 | **t-rex add export** |\n", encoding="utf-8")
    git(repo, "add", "docs/ideas.md")
    result = run_check(repo)
    assert result.returncode == 1
    assert "t-rex repository" in result.stderr


def test_body_only_project_mention_passes(tmp_path):
    repo = scratch_repo(tmp_path)
    add_doc(repo, "docs/plans/shared-dashboard.md", "# Shared dashboard\n\nIntegration with t-rex.\n")
    assert run_check(repo).returncode == 0


def test_edit_and_delete_of_old_document_pass(tmp_path):
    repo = scratch_repo(tmp_path)
    add_doc(repo, "docs/plans/shared-plan.md", "# Shared plan\n")
    git(repo, "commit", "-qm", "old document")
    plan = repo / "docs/plans/shared-plan.md"
    plan.write_text("# Shared plan\nEdited; tw-stock integration noted in the body.\n", encoding="utf-8")
    git(repo, "add", "docs/plans/shared-plan.md")
    assert run_check(repo).returncode == 0
    git(repo, "reset", "-q", "HEAD")
    plan.unlink()
    git(repo, "add", "-u")
    assert run_check(repo).returncode == 0


def test_rename_of_old_document_is_not_new(tmp_path):
    repo = scratch_repo(tmp_path)
    add_doc(repo, "docs/plans/old.md", "# Tw stock historical plan\n")
    git(repo, "commit", "-qm", "old document")
    git(repo, "mv", "docs/plans/old.md", "docs/plans/tw-stock-renamed.md")
    result = run_check(repo)
    assert result.returncode == 0, result.stderr


@pytest.mark.parametrize("projects", [None, "  # only a comment\n\n"])
def test_missing_or_empty_project_list_fails_closed(tmp_path, projects):
    repo = scratch_repo(tmp_path)
    listing = repo / "scripts/etc/projects-private.list"
    if projects is None:
        listing.unlink()
    else:
        listing.write_text(projects, encoding="utf-8")
        git(repo, "add", str(listing.relative_to(repo)))
    result = run_check(repo)
    assert result.returncode == 1
    assert "missing or empty" in result.stderr


def test_pre_commit_hook_runs_private_project_check(tmp_path):
    repo = scratch_repo(tmp_path)
    (repo / ".githooks").mkdir()
    hook = repo / ".githooks/pre-commit"
    real = (ROOT / ".githooks/pre-commit").read_text(encoding="utf-8")
    start = real.index("# New private-project specs belong")
    block = real[start:real.index("\n# Guard:", start)]
    hook.write_text("#!/usr/bin/env bash\nset -euo pipefail\n" + block + "\n", encoding="utf-8")
    hook.chmod(0o755)
    add_doc(repo, "docs/plans/t-rex.md", "# Plan\n")
    result = subprocess.run([str(hook)], cwd=repo, capture_output=True, text=True, check=False)
    assert result.returncode == 1
    assert "t-rex repository" in result.stderr

    assert "must live in their own repository" in result.stderr


def test_changed_status_of_an_old_idea_row_passes(tmp_path):
    repo = scratch_repo(tmp_path)
    ideas = repo / "docs/ideas.md"
    ideas.write_text("| Date | Idea | Status |\n| 2026-12-13 | **t-rex old idea** | new |\n", encoding="utf-8")
    git(repo, "add", "docs/ideas.md")
    git(repo, "commit", "-qm", "ideas base")
    ideas.write_text("| Date | Idea | Status |\n| 2026-12-13 | **t-rex old idea** | dropped |\n", encoding="utf-8")
    git(repo, "add", "docs/ideas.md")
    assert run_check(repo).returncode == 0


def test_special_name_and_file_missing_from_the_folder_are_refused(tmp_path):
    repo = scratch_repo(tmp_path)
    add_doc(repo, "docs/bugs/\u53f0-t-rex.md", "# A defect\n")
    assert run_check(repo).returncode == 1
    git(repo, "reset", "-q", "--hard", "HEAD")
    add_doc(repo, "docs/bugs/plain.md", "# t-rex has a defect\n").unlink()
    assert run_check(repo).returncode == 1


@pytest.mark.parametrize("text", [
    "# Shared interface\n\n**Belongs here:** two words\n",
    "# Shared interface\n\n**Belongs here:**\n",
])
def test_a_reason_under_three_words_is_refused(tmp_path, text):
    repo = scratch_repo(tmp_path)
    add_doc(repo, "docs/plans/t-rex-plan.md", text)
    assert run_check(repo).returncode == 1


def test_a_name_in_capital_letters_is_refused(tmp_path):
    repo = scratch_repo(tmp_path)
    add_doc(repo, "docs/bugs/new.md", "# T-REX loses a pane\n")
    assert run_check(repo).returncode == 1
