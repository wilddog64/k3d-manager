"""Offline acceptance tests for the operator waiting queue."""

import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts/lib"))
import waiting_queue as queue  # noqa: E402


FIXTURES = ROOT / "scripts/tests/fixtures/waiting"
ENTRY = ROOT / "bin/k3dm-waiting"


@pytest.fixture(autouse=True)
def _scratch_state(monkeypatch, tmp_path):
    home = tmp_path / "home"
    state = tmp_path / "state"
    home.mkdir()
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setenv("XDG_STATE_HOME", str(state))
    store = state / "k3d-manager/waiting/questions.json"
    assert store.is_relative_to(tmp_path)


def _ledger_root(tmp_path, fixture="ledger-real.jsonl"):
    root = tmp_path / "worktrees"
    root.mkdir()
    shutil.copyfile(FIXTURES / fixture, root / "ledger.jsonl")
    return root


def _page_fixture(name):
    return json.loads((FIXTURES / name).read_text(encoding="utf-8"))


def _ls_remote(*branches):
    return "".join(f"{'a' * 39}{index}\trefs/heads/k3d-manager-v{branch}\n"
                   for index, branch in enumerate(branches, 1))


def test_clean_escapes_controls_and_caps():
    assert queue.clean("<!channel>\x01 <https://x|y> &") == "&lt;!channel&gt; &lt;https://x|y&gt; &amp;"
    assert len(queue.clean("x" * 101)) == 100


# agent-audit: allow assert-removed the lowest open branch in place of the highest, and tags in the lookup
def test_release_head_uses_repo_root_and_numeric_version_sort(monkeypatch, tmp_path):
    captured = []

    def run(args, **kwargs):
        captured.append(args)
        output = _ls_remote("1.9.0", "1.48.0", "1.10.0")
        output += "\n" + ("d" * 40) + " refs/tags/v1.8.0"
        return subprocess.CompletedProcess(args, 0, output, "")

    monkeypatch.setattr(queue, "_run", run)
    branch, sha = queue.release_head()
    assert branch == "k3d-manager-v1.9.0"
    assert sha == "a" * 39 + "1"
    assert captured[0][:3] == ["git", "-C", str(ROOT)]
    assert captured[0][3:] == ["ls-remote", "--heads", "--tags", "origin", "k3d-manager-v*", "v*"]


def test_release_head_takes_the_open_branch(monkeypatch):
    output = _ls_remote("1.51.2", "1.52.0") + "\n" + ("d" * 40) + " refs/tags/v1.51.1"
    monkeypatch.setattr(queue, "_run", lambda args, **kwargs:
                        subprocess.CompletedProcess(args, 0, output, ""))
    assert queue.release_head()[0] == "k3d-manager-v1.51.2"


def test_release_head_runs_independent_of_callers_repo(monkeypatch, tmp_path):
    caller_repo = tmp_path / "other-repo"
    caller_repo.mkdir()
    subprocess.run(["git", "init", "-q", str(caller_repo)], check=True)
    calls = []

    def run(args, **kwargs):
        calls.append(args)
        assert args[0:2] == ["git", "-C"]
        assert args[2] == str(ROOT)
        return subprocess.CompletedProcess(args, 0, _ls_remote("1.48.0"), "")

    monkeypatch.chdir(caller_repo)
    monkeypatch.setattr(queue, "_run", run)
    assert queue.release_head()[0] == "k3d-manager-v1.48.0"
    assert calls


def test_paginated_and_concatenated_check_runs_keep_all_pages(monkeypatch):
    monkeypatch.setenv("K3DM_WAITING_REPO", "wilddog64/k3d-manager")
    monkeypatch.setattr(queue, "release_head", lambda branch=None: ("k3d-manager-v1.48.0", "a" * 40))
    concatenated = (FIXTURES / "check-runs-real-410160bd-paginated.txt").read_text(encoding="utf-8")
    decoder = json.JSONDecoder()
    pages = []
    offset = 0
    while offset < len(concatenated):
        while offset < len(concatenated) and concatenated[offset].isspace():
            offset += 1
        if offset == len(concatenated):
            break
        page, offset = decoder.raw_decode(concatenated, offset)
        pages.append(page)
    for output in (concatenated, json.dumps(pages)):
        captured = []

        def run(args, **kwargs):
            captured.append(args)
            return subprocess.CompletedProcess(args, 0, output, "")

        monkeypatch.setattr(queue, "_run", run)
        item = queue.ci()[0]
        assert item["status"] == "ok"
        assert len(item["checks"]) == 12
        assert "Analyze (javascript-typescript)" in {check["name"] for check in item["checks"]}
        assert "--slurp" in captured[0]


def test_dispatches_real_ledger_match_expected_lifecycle_and_dispatch_open(monkeypatch, tmp_path):
    root = _ledger_root(tmp_path)
    monkeypatch.setenv("K3DM_WORKTREE_ROOT", str(root))
    got = {item["slug"] for item in queue.dispatches()}
    assert got == {
        "review-tsd-pr12",
        "hub-dr-drill-prefix-exited-before-resume",
        "hub-dr-drill-prefix-resumed-then-exited",
    }
    result = subprocess.run([str(ROOT / "bin/k3dm-codex-dispatch"), "open"], cwd=tmp_path,
                            env={**os.environ, "K3DM_WORKTREE_ROOT": str(root)}, text=True,
                            capture_output=True, check=False)
    assert result.returncode in (0, 1)
    open_slugs = {line.split()[1] for line in result.stdout.splitlines() if len(line.split()) >= 2}
    rows = {}
    for line in (root / "ledger.jsonl").read_text(encoding="utf-8").splitlines():
        event = json.loads(line)
        rows.setdefault(event["slug"], []).append(event)
    eligible = set()
    for slug in open_slugs:
        events = rows[slug]
        roles = [e.get("role") for e in events if e.get("event") in ("start", "link") and e.get("role")]
        life = [e.get("event") for e in events if e.get("event") in ("start", "resume", "codex_exit", "agent_exit")]
        if (not roles or roles[-1] not in ("review", "verify")) and life[-1] in ("codex_exit", "agent_exit"):
            eligible.add(slug)
    assert got == eligible


def test_sources_report_unknown_error_class_only(monkeypatch, tmp_path):
    root = _ledger_root(tmp_path, "ledger-real.jsonl")
    monkeypatch.setenv("K3DM_WORKTREE_ROOT", str(root))

    def fail(args, **kwargs):
        raise RuntimeError("https://secret.example/token=FAKE")

    monkeypatch.setattr(queue, "release_head", lambda branch=None: fail([], **{}))
    monkeypatch.setattr(queue, "_run", fail)
    monkeypatch.setenv("K3DM_PROJECTS_LIST", str(tmp_path / "missing.list"))
    items = queue.collect()
    assert [(item["source"], item["error"]) for item in items if item["status"] == "unknown"] == [
        ("ci", "RuntimeError"), ("prs", "FileNotFoundError")]
    assert "FAKE" not in json.dumps(items)
    assert [item["status"] for item in queue.collect(offline=True) if item["source"] in ("ci", "prs")] == [
        "skipped", "skipped"]


def test_pr_source_filters_drafts_and_non_release_heads_and_fails_closed(monkeypatch, tmp_path):
    projects = tmp_path / "projects.list"
    projects.write_text("one|.|org/one|tag|main\ntwo|.|org/two|tag|main\n", encoding="utf-8")
    monkeypatch.setenv("K3DM_PROJECTS_LIST", str(projects))
    pulls = [
        {"number": 1, "title": "draft", "url": "https://github.com/org/one/pull/1", "isDraft": True,
         "headRefName": "v1.0.0"},
        {"number": 2, "title": "feature", "url": "https://github.com/org/one/pull/2", "isDraft": False,
         "headRefName": "feature/test"},
        {"number": 3, "title": "release", "url": "https://github.com/org/one/pull/3", "isDraft": False,
         "headRefName": "k3d-manager-v1.48.0"},
        {"number": 4, "title": "tag release", "url": "https://github.com/org/two/pull/4", "isDraft": False,
         "headRefName": "v0.0.11a"},
    ]

    def run(args, **kwargs):
        assert args[:3] == ["gh", "pr", "list"]
        return subprocess.CompletedProcess(args, 0, json.dumps(pulls[:3] if args[4] == "org/one" else pulls[3:]), "")

    monkeypatch.setattr(queue, "_run", run)
    result = queue.prs()
    assert [(item["repo"], item["number"]) for item in result] == [("org/one", 3), ("org/two", 4)]
    projects.write_text("one|.|bad/repo/name|tag|main\n", encoding="utf-8")
    monkeypatch.setattr(queue, "ci", lambda branch=None: [])
    monkeypatch.setattr(queue, "dispatches", lambda: [])
    items = queue.collect()
    assert [(item["source"], item.get("error")) for item in items if item["status"] == "unknown"] == [
        ("prs", "ValueError")]


def test_prs_one_failing_repo_keeps_others(monkeypatch, tmp_path):
    projects = tmp_path / "projects.list"
    projects.write_text("one|.|org/one|tag|main\ntwo|.|org/two|tag|main\nthree|.|org/three|tag|main\n", encoding="utf-8")
    monkeypatch.setenv("K3DM_PROJECTS_LIST", str(projects))

    def run(args, **kwargs):
        repo = args[4]
        if repo == "org/one":
            raise subprocess.CalledProcessError(1, args)
        if repo == "org/two":
            return subprocess.CompletedProcess(args, 0, "[1]", "")
        return subprocess.CompletedProcess(args, 0, json.dumps([{"number": 9, "title": "release", "url": "https://github.com/org/three/pull/9",
                                                                    "isDraft": False, "headRefName": "v1.2.3"}]), "")

    monkeypatch.setattr(queue, "_run", run)
    rows = queue.prs()
    assert [(row["status"], row["repo"]) for row in rows] == [
        ("unknown", "org/one"), ("unknown", "org/two"), ("waiting", "org/three")]


def test_collect_render_has_three_exact_next_steps(monkeypatch, tmp_path):
    root = _ledger_root(tmp_path, "ledger-real.jsonl")
    ledger = root / "ledger.jsonl"
    ledger.write_text('{"event":"start","version":"v1.48.0","slug":"queued"}\n'
                      '{"event":"codex_exit","version":"v1.48.0","slug":"queued"}\n', encoding="utf-8")
    projects = tmp_path / "projects.list"
    projects.write_text("one|.|org/one|tag|main\n", encoding="utf-8")
    monkeypatch.setenv("K3DM_WORKTREE_ROOT", str(root))
    monkeypatch.setenv("K3DM_PROJECTS_LIST", str(projects))
    monkeypatch.setenv("K3DM_WAITING_REPO", "wilddog64/k3d-manager")
    monkeypatch.setattr(queue, "_run", lambda args, **kwargs: subprocess.CompletedProcess(
        args, 0, _ls_remote("1.48.0") if args[0] == "git" else
        json.dumps([_page_fixture("check-runs-derived-red-lint.json")]) if "api" in args else
        json.dumps([{"number": 44, "title": "release", "url": "https://github.com/org/one/pull/44",
                    "isDraft": False, "headRefName": "k3d-manager-v1.48.0"}]), ""))
    text = queue.render(queue.collect())
    assert text.splitlines() == [
        "ci:", "- fix red CI on k3d-manager-v1.48.0 @aaaaaaaa: lint",
        "dispatches:", "- land or abandon queued (v1.48.0)",
        "prs:", "- merge org/one#44",
    ]


def test_questions_rows_and_offline(monkeypatch, tmp_path):
    from chat_questions import add
    add("repo", "older question", now=1)
    add("repo", "newer question", now=2)
    rows = queue.collect(offline=True)
    questions = [row for row in rows if row["source"] == "questions"]
    assert [row["action"] for row in questions] == ["older question", "newer question"]
    assert set(questions[0]) == {"source", "status", "id", "project", "action", "suggest", "why", "since_ts"}
    assert queue.render(rows).endswith("questions:\n- older question\n- newer question")
    store = tmp_path / "state/k3d-manager/waiting/questions.json"
    store.parent.mkdir(parents=True, exist_ok=True)
    store.write_text("broken", encoding="utf-8")
    damaged = queue.collect(offline=True)
    assert any(row["source"] == "questions" and row["status"] == "unknown" for row in damaged)
    assert any(row["source"] == "dispatches" for row in damaged)


@pytest.mark.parametrize("fixture", ["check-runs-real-cancelled-882f516b.json",
                                      "check-runs-derived-failed-then-passed.json"])
def test_notify_does_not_send_cancelled_or_superseded_failed_attempt(monkeypatch, tmp_path, fixture):
    monkeypatch.setattr(queue, "release_head", lambda branch=None: ("k3d-manager-v1.48.0", "a" * 40))
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path / "state"))
    monkeypatch.setenv("K3DM_WAITING_REPO", "wilddog64/k3d-manager")
    data = _page_fixture(fixture)
    monkeypatch.setattr(queue, "_run", lambda args, **kwargs: subprocess.CompletedProcess(args, 0, json.dumps([data]), ""))
    monkeypatch.setenv("K3DM_WAITING_NOTIFY_BIN", "notify")
    called = []
    original_run = queue._run

    def record_notify(args, **kwargs):
        if args[0] == "notify":
            called.append(kwargs.get("input_text"))
            return subprocess.CompletedProcess(args, 0, "", "")
        return original_run(args, **kwargs)

    monkeypatch.setattr(queue, "_run", record_notify)
    assert queue.notify(script_dir=tmp_path) == []
    assert called == []
    assert not (tmp_path / "state/k3d-manager/waiting/ci-red.json").exists()


def test_state_written_after_success_and_dedupe(monkeypatch, tmp_path):
    state_home = tmp_path / "state"
    monkeypatch.setenv("XDG_STATE_HOME", str(state_home))
    item = {"source": "ci", "status": "waiting", "sha": "b" * 40, "branch": "k3d-manager-v1.48.0",
            "checks": ["check"], "url": ""}
    monkeypatch.setattr(queue, "ci", lambda branch=None: [item])
    calls = []

    def send(args, **kwargs):
        calls.append(kwargs["input_text"])
        if len(calls) == 1:
            raise subprocess.CalledProcessError(1, args)
        return subprocess.CompletedProcess(args, 0, "", "")

    monkeypatch.setattr(queue, "_run", send)
    with pytest.raises(subprocess.CalledProcessError):
        queue.notify(script_dir=tmp_path)
    state = state_home / "k3d-manager/waiting/ci-red.json"
    assert not state.exists()
    queue.notify(script_dir=tmp_path)
    queue.notify(script_dir=tmp_path)
    assert len(calls) == 2
    assert json.loads(state.read_text()) == {"sent": ["b" * 40]}
    assert state.stat().st_mode & 0o777 == 0o600
    assert state.parent.stat().st_mode & 0o777 == 0o700


def test_notify_green_and_running_send_nothing(monkeypatch, tmp_path):
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))
    for status in ("ok", "running"):
        monkeypatch.setattr(queue, "ci", lambda branch=None, status=status: [{"status": status}])
        assert queue.notify(script_dir=tmp_path) == []
    assert not (tmp_path / "k3d-manager/waiting/ci-red.json").exists()


def _make_cli_sandbox(tmp_path):
    """Create a minimal repository copy and assert the fixture target before running it."""
    scratch = tmp_path / "scratch"
    home = scratch / "home"
    home.mkdir(parents=True)
    repo = scratch / "repo"
    (repo / "bin").mkdir(parents=True)
    (repo / "scripts/lib/hermes").mkdir(parents=True)
    (repo / "scripts/lib/webhook").mkdir(parents=True)
    (repo / "scripts/etc").mkdir(parents=True)
    shutil.copyfile(ENTRY, repo / "bin/k3dm-waiting")
    (repo / "bin/k3dm-waiting").chmod(0o755)
    shutil.copyfile(ROOT / "scripts/lib/waiting_queue.py", repo / "scripts/lib/waiting_queue.py")
    shutil.copyfile(ROOT / "scripts/lib/release_branches.py", repo / "scripts/lib/release_branches.py")
    shutil.copyfile(ROOT / "scripts/lib/chat_questions.py", repo / "scripts/lib/chat_questions.py")
    shutil.copyfile(ROOT / "scripts/lib/webhook/__init__.py", repo / "scripts/lib/webhook/__init__.py")
    shutil.copyfile(ROOT / "scripts/lib/webhook/redact.py", repo / "scripts/lib/webhook/redact.py")
    shutil.copyfile(ROOT / "scripts/lib/hermes/pr_checks.py", repo / "scripts/lib/hermes/pr_checks.py")
    shutil.copyfile(ROOT / "scripts/etc/projects.list", repo / "scripts/etc/projects.list")
    assert (repo / "bin/k3dm-waiting").is_file()
    assert (repo / "scripts/lib/waiting_queue.py").is_file()
    root = scratch / "worktrees"
    root.mkdir(parents=True)
    (root / "ledger.jsonl").write_text("", encoding="utf-8")
    projects = scratch / "projects.list"
    projects.write_text("one|.|org/one|tag|main\n", encoding="utf-8")
    bindir = scratch / "stub-bin"
    bindir.mkdir()
    git_stub = bindir / "git"
    git_capture = scratch / "git-args.txt"
    git_capture.write_text("", encoding="utf-8")
    git_stub.write_text("#!/bin/sh\nprintf '%s\\n' \"$*\" >> \"$GIT_CAPTURE\"\nprintf '%s\\trefs/heads/k3d-manager-v1.48.0\\n' \"$WAIT_SHA\"\n", encoding="utf-8")
    gh_stub = bindir / "gh"
    gh_stub.write_text(
        "#!/usr/bin/env python3\nimport json, os, sys\n"
        "args=sys.argv[1:]\n"
        "if 'api' in args:\n"
        "  if os.environ.get('GH_FAIL'):\n"
        "    print('token=FAKE_SECRET', file=sys.stderr); sys.exit(4)\n"
        "  print(json.dumps([json.load(open(os.environ['WAIT_CHECKS']))]))\n"
        "else:\n"
        "  print(json.dumps(json.load(open(os.environ['WAIT_PRS']))))\n", encoding="utf-8")
    notify = bindir / "notify"
    notify.write_text("#!/bin/sh\ncat >> \"$CAPTURE\"\n[ \"${SEND_FAIL:-}\" != 1 ]\n", encoding="utf-8")
    for path in (git_stub, gh_stub, notify):
        path.chmod(0o755)
    checks = scratch / "checks.json"
    checks.write_text(json.dumps(_page_fixture("check-runs-real-410160bd.json")), encoding="utf-8")
    prs = scratch / "prs.json"
    prs.write_text("[]", encoding="utf-8")
    capture = scratch / "message.txt"
    capture.write_text("", encoding="utf-8")
    env = os.environ.copy()
    env.update({"HOME": str(home), "PATH": f"{bindir}:{os.environ['PATH']}", "PYTHONDONTWRITEBYTECODE": "1",
                "XDG_STATE_HOME": str(home / ".local/state"), "K3DM_WORKTREE_ROOT": str(root),
                "K3DM_PROJECTS_LIST": str(projects), "K3DM_WAITING_NOTIFY_BIN": str(notify),
                "WAIT_SHA": "c" * 40, "WAIT_CHECKS": str(checks), "WAIT_PRS": str(prs),
                "CAPTURE": str(capture), "GIT_CAPTURE": str(git_capture)})
    return scratch, home, repo, env, checks, prs, capture


def _files_under(path):
    return {entry.relative_to(path).as_posix() for entry in path.rglob("*") if entry.is_file()}


def test_cli_modes_write_only_ci_red_state_and_red_success_is_positive_control(tmp_path):
    scratch, home, repo, env, checks, prs, capture = _make_cli_sandbox(tmp_path)
    assert home.is_dir() and repo.is_dir()
    baseline = _files_under(scratch)
    modes = [ ["--json"], ["--offline"], ["--branch", "k3d-manager-v1.48.0"], [],
              ["--notify-ci-red"] ]
    for mode in modes:
        result = subprocess.run([str(repo / "bin/k3dm-waiting"), *mode], cwd=scratch,
                                env=env, capture_output=True, text=True, check=True)
        if mode == ["--json"]:
            json.loads(result.stdout)
    assert "k3d-manager-v1.48.0" in (scratch / "git-args.txt").read_text(encoding="utf-8")
    state = home / ".local/state/k3d-manager/waiting/ci-red.json"
    assert _files_under(scratch) == baseline
    checks.write_text(json.dumps(_page_fixture("check-runs-derived-red-lint.json")), encoding="utf-8")
    baseline = _files_under(scratch)
    failed = subprocess.run([str(repo / "bin/k3dm-waiting"), "--notify-ci-red"], cwd=scratch,
                            env={**env, "SEND_FAIL": "1"}, capture_output=True, text=True, check=False)
    assert failed.returncode == 0
    assert _files_under(scratch) == baseline
    success = subprocess.run([str(repo / "bin/k3dm-waiting"), "--notify-ci-red"], cwd=scratch,
                             env=env, capture_output=True, text=True, check=True)
    assert success.returncode == 0
    assert _files_under(scratch) - baseline == {state.relative_to(scratch).as_posix()}
    assert "Red CI:" in capture.read_text(encoding="utf-8")


def test_cli_n6_escapes_error_titles_checks_and_slack_message(tmp_path):
    scratch, home, repo, env, checks, prs, capture = _make_cli_sandbox(tmp_path)
    prs.write_text(json.dumps([{"number": 9, "title": "<!channel> <https://x|y>\x01" + "T" * 120,
                                "url": "https://github.com/org/one/pull/9", "isDraft": False,
                                "headRefName": "v0.0.11a"}]), encoding="utf-8")
    malicious = _page_fixture("check-runs-derived-red-lint.json")
    lint = next(run for run in malicious["check_runs"] if run["name"] == "lint")
    lint["name"] = "<!channel> <https://x|y>\x01" + "N" * 120
    checks.write_text(json.dumps(malicious), encoding="utf-8")
    plain = subprocess.run([str(repo / "bin/k3dm-waiting")], cwd=scratch, env=env,
                           capture_output=True, text=True, check=True)
    structured = subprocess.run([str(repo / "bin/k3dm-waiting"), "--json"], cwd=scratch, env=env,
                                capture_output=True, text=True, check=True)
    payload = json.loads(structured.stdout)
    joined = plain.stdout + structured.stdout
    assert "<!channel>" not in joined and "<https://x|y>" not in joined and "FAKE_SECRET" not in joined
    assert "&lt;!channel&gt;" in structured.stdout and "&lt;https://x|y&gt;" in structured.stdout
    assert len(next(item["title"] for item in payload if item["source"] == "prs")) == 100
    subprocess.run([str(repo / "bin/k3dm-waiting"), "--notify-ci-red"], cwd=scratch, env=env,
                   capture_output=True, text=True, check=True)
    message = capture.read_text(encoding="utf-8")
    assert "&lt;!channel&gt;" in message and "&lt;https://x|y&gt;" in message
    assert "<!channel>" not in message and "<https://x|y>" not in message and "\x01" not in message
    message_checks = message.split(" — ", 1)[1].split(" https://github.com", 1)[0].strip()
    assert len(message_checks) <= 100
    failed = subprocess.run([str(repo / "bin/k3dm-waiting"), "--json"], cwd=scratch,
                            env={**env, "GH_FAIL": "1"}, capture_output=True, text=True, check=True)
    assert '"error": "CalledProcessError"' in failed.stdout
    assert "FAKE_SECRET" not in failed.stdout + failed.stderr
    failed_text = subprocess.run([str(repo / "bin/k3dm-waiting")], cwd=scratch,
                                 env={**env, "GH_FAIL": "1"}, capture_output=True, text=True, check=True)
    assert "unknown ci: CalledProcessError" in failed_text.stdout
    assert "FAKE_SECRET" not in failed_text.stdout + failed_text.stderr


def test_branch_validation_and_offline_dispatch(monkeypatch, tmp_path):
    with pytest.raises(ValueError):
        queue.release_head("main")
    root = _ledger_root(tmp_path)
    monkeypatch.setenv("K3DM_WORKTREE_ROOT", str(root))
    items = queue.collect(offline=True)
    assert [(item["source"], item["status"]) for item in items if item["source"] in ("ci", "prs")] == [
        ("ci", "skipped"), ("prs", "skipped")]
