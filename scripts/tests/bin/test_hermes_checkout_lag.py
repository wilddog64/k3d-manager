import importlib.util
from importlib.machinery import SourceFileLoader
import os
from pathlib import Path
import subprocess
from datetime import datetime, timedelta

import pytest
# agent-audit: allow assert-removed newest-release assertions retargeted to deploy/hub one for one (deploy/hub batch, N6)

ROOT = Path(__file__).resolve().parents[3]
SPEC = importlib.util.spec_from_loader(
    "hermes_checkout_lag", SourceFileLoader("hermes_checkout_lag", str(ROOT / "bin/k3dm-hermes")))
hermes = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(hermes)


def git(path, *args):
    return subprocess.run(["git", *args], cwd=path, check=True, capture_output=True, text=True).stdout.strip()


@pytest.fixture
def origin_and_clone(tmp_path, monkeypatch):
    origin = tmp_path / "origin.git"
    seed = tmp_path / "seed"
    clone = tmp_path / "clone"
    origin.mkdir()
    subprocess.run(["git", "init", "--bare", str(origin)], check=True, capture_output=True)
    subprocess.run(["git", "init", str(seed)], check=True, capture_output=True)
    git(seed, "config", "user.email", "test@example.invalid")
    git(seed, "config", "user.name", "test")
    (seed / "code.txt").write_text("base\n")
    (seed / "docs").mkdir()
    (seed / "docs" / "base.md").write_text("base\n")
    git(seed, "add", ".")
    git(seed, "commit", "-m", "base")
    git(seed, "branch", "-M", "k3d-manager-v1.43.14")
    git(seed, "remote", "add", "origin", str(origin))
    git(seed, "push", "-u", "origin", "HEAD")
    git(seed, "push", "origin", "HEAD:refs/heads/deploy/hub")
    subprocess.run(["git", f"--git-dir={origin}", "symbolic-ref", "HEAD",
                    "refs/heads/k3d-manager-v1.43.14"], check=True)
    git(seed, "clone", str(origin), str(clone))
    git(clone, "config", "user.email", "test@example.invalid")
    git(clone, "config", "user.name", "test")
    monkeypatch.setattr(hermes, "ROOT", clone)
    monkeypatch.setenv("K3DM_VECTORDB_PUSHGATEWAY_URL", "http://127.0.0.1:9")
    return origin, seed, clone


@pytest.fixture
def older_branch_behind(origin_and_clone):
    origin, seed, clone = origin_and_clone
    base = git(seed, "rev-parse", "HEAD")
    for index in (1, 2):
        with (seed / "code.txt").open("a") as stream:
            stream.write(f"code update {index}\n")
        git(seed, "add", "code.txt")
        git(seed, "commit", "-m", f"code update {index}")
    git(seed, "push", "origin", "HEAD")
    git(seed, "push", "origin", f"{base}:refs/heads/k3d-manager-v1.43.100")
    return origin, seed, clone


def refresh_with_capture(monkeypatch, clone, fail_older_fetch=False):
    real_run = hermes.subprocess.run
    fetches = []
    lag_payloads = []
    index_metrics = []

    class Response:
        def close(self):
            pass

    def run(command, **kwargs):
        if command[0] == "git" and len(command) > 1 and command[1] == "fetch":
            fetches.append((command, kwargs))
            if (fail_older_fetch and
                    command[-1] == "+refs/heads/deploy/hub:refs/remotes/origin/deploy/hub"):
                return type("R", (), {"returncode": 1, "stdout": "", "stderr": "fetch failed"})()
            return real_run(command, **kwargs)
        if command[0] == "git":
            return real_run(command, **kwargs)
        if "index-docs.py" in command[0]:
            return type("R", (), {"returncode": 0,
                                   "stdout": "1 embedded\n0 from cache\n0 pruned\n0 remaining\n",
                                   "stderr": ""})()
        raise AssertionError(f"unexpected subprocess target: {command}")

    def capture_push(request, timeout):
        assert request.full_url.endswith("/metrics/job/k3dm-hub-checkout")
        assert timeout == 5
        lag_payloads.append(request.data.decode())
        return Response()

    monkeypatch.setattr(hermes.subprocess, "run", run)
    monkeypatch.setattr(hermes.urllib.request, "urlopen", capture_push)
    monkeypatch.setattr(hermes, "_push_index_metrics", lambda metrics: index_metrics.append(dict(metrics)))
    assert hermes.ROOT == clone
    state = {"retrieval_probe_last_attempt": 1000}
    result = hermes._refresh_index(state, now=1000)
    return state, result, fetches, lag_payloads, index_metrics


def test_refresh_lag_count_uses_fetched_older_upstream_when_newer_release_exists(
        older_branch_behind, monkeypatch):
    _origin, seed, clone = older_branch_behind
    state, _result, fetches, lag_payloads, index_metrics = refresh_with_capture(monkeypatch, clone)
    assert len(lag_payloads) == 1
    assert 'code_commits_behind{branch="deploy/hub"} 0' in lag_payloads[0]
    assert len(fetches) == 2
    assert fetches[0][0][-1] == "+refs/heads/k3d-manager-v1.43.100:refs/remotes/origin/k3d-manager-v1.43.100"
    assert fetches[1][0][-1] == "+refs/heads/deploy/hub:refs/remotes/origin/deploy/hub"
    assert fetches[0][1]["timeout"] == fetches[1][1]["timeout"] == 60
    assert fetches[0][1]["env"] is fetches[1][1]["env"]
    assert index_metrics[0]["result"] == "success"
    git(seed, "push", "origin", "HEAD:refs/heads/deploy/hub")
    next_state, _result, _fetches, next_payloads, _metrics = refresh_with_capture(monkeypatch, clone)
    assert 'code_commits_behind{branch="deploy/hub"} 2' in next_payloads[0]
    assert next_state["index_ref"] == state["index_ref"] == "origin/k3d-manager-v1.43.100"


def test_failed_older_upstream_fetch_skips_lag_without_changing_index_result(
        older_branch_behind, monkeypatch):
    _origin, _seed, clone = older_branch_behind
    _state, _result, fetches, lag_payloads, index_metrics = refresh_with_capture(
        monkeypatch, clone, fail_older_fetch=True)
    assert len(fetches) == 2
    assert lag_payloads == []
    assert index_metrics[0]["result"] == "success"


def test_refresh_on_newest_branch_fetches_once(older_branch_behind, monkeypatch):
    _origin, _seed, clone = older_branch_behind
    git(clone, "fetch", "origin",
        "+refs/heads/k3d-manager-v1.43.100:refs/remotes/origin/k3d-manager-v1.43.100")
    git(clone, "switch", "--track", "-c", "k3d-manager-v1.43.100", "origin/k3d-manager-v1.43.100")
    _state, _result, fetches, lag_payloads, index_metrics = refresh_with_capture(monkeypatch, clone)
    assert len(fetches) == 2
    assert fetches[0][0][-1] == "+refs/heads/k3d-manager-v1.43.100:refs/remotes/origin/k3d-manager-v1.43.100"
    assert fetches[1][0][-1] == "+refs/heads/deploy/hub:refs/remotes/origin/deploy/hub"
    assert 'code_commits_behind{branch="deploy/hub"} 0' in lag_payloads[0]
    assert index_metrics[0]["result"] == "success"


def test_lag_publishes_code_count_excluding_docs(origin_and_clone, monkeypatch):
    _origin, seed, clone = origin_and_clone
    (seed / "docs" / "new.md").write_text("doc\n")
    git(seed, "add", "docs/new.md"); git(seed, "commit", "-m", "doc")
    (seed / "code.txt").write_text("code\n")
    git(seed, "add", "code.txt"); git(seed, "commit", "-m", "code")
    git(seed, "push", "origin", "HEAD:refs/heads/deploy/hub")
    git(clone, "fetch", "origin", "+refs/heads/deploy/hub:refs/remotes/origin/deploy/hub")
    captured = []

    class Response:
        def close(self):
            pass

    def capture(request, timeout):
        assert request.full_url == "http://127.0.0.1:9/metrics/job/k3dm-hub-checkout"
        captured.append(request.data.decode())
        return Response()

    monkeypatch.setattr(hermes.urllib.request, "urlopen", capture)
    hermes._push_checkout_lag("origin/deploy/hub")
    assert 'code_commits_behind{branch="deploy/hub"} 1' in captured[0]
    assert "k3dm_hub_checkout_last_check_timestamp_seconds" in captured[0]
    assert "k3dm_hub_checkout_on_newest_release" not in captured[0]


# agent-audit: allow assert-removed _newest_release_branch is now _current_release_branch; same expected values
def test_current_release_uses_numeric_version_and_never_downgrades(origin_and_clone, monkeypatch):
    origin, seed, _clone = origin_and_clone
    git(seed, "push", "origin", "HEAD:refs/heads/k3d-manager-v1.43.9")
    git(seed, "push", "origin", "HEAD:refs/heads/k3d-manager-v1.43.100")
    env = os.environ.copy()
    assert hermes._current_release_branch("k3d-manager-v1.43.14", env) == "k3d-manager-v1.43.100"
    assert hermes._current_release_branch("k3d-manager-v1.43.101", env) == "k3d-manager-v1.43.101"
    assert hermes._current_release_branch("unparseable", env) == "unparseable"


def test_newest_release_lookup_failure_keeps_current(origin_and_clone, monkeypatch):
    _origin, _seed, _clone = origin_and_clone
    monkeypatch.setattr(hermes.subprocess, "run", lambda *_a, **_k:
                        type("R", (), {"returncode": 1, "stdout": "", "stderr": "offline"})())
    assert hermes._current_release_branch("k3d-manager-v1.43.14", os.environ.copy()) == "k3d-manager-v1.43.14"


def test_the_open_branch_wins_over_a_higher_current(origin_and_clone):
    _origin, seed, _clone = origin_and_clone
    git(seed, "tag", "v1.43.13")
    git(seed, "push", "origin", "refs/tags/v1.43.13")
    git(seed, "push", "origin", "HEAD:refs/heads/k3d-manager-v1.43.15")
    selected = hermes._current_release_branch("k3d-manager-v1.43.15", os.environ.copy())
    assert selected == "k3d-manager-v1.43.14"


def test_lookup_failure_keeps_current_with_two_open(origin_and_clone, monkeypatch):
    _origin, seed, _clone = origin_and_clone
    git(seed, "tag", "v1.43.13")
    git(seed, "push", "origin", "refs/tags/v1.43.13")
    git(seed, "push", "origin", "HEAD:refs/heads/k3d-manager-v1.43.15")
    monkeypatch.setattr(hermes.subprocess, "run", lambda *_a, **_k:
                        type("R", (), {"returncode": 1, "stdout": "", "stderr": "offline"})())
    failures = []
    assert hermes._current_release_branch("k3d-manager-v1.43.14", os.environ.copy(), failures) == "k3d-manager-v1.43.14"
    assert failures == [True]


def test_no_answer_keeps_current_and_is_no_failure(origin_and_clone):
    _origin, seed, _clone = origin_and_clone
    git(seed, "tag", "v1.43.20")
    git(seed, "push", "origin", "refs/tags/v1.43.20")
    failures = []
    assert hermes._current_release_branch("k3d-manager-v1.43.14", os.environ.copy(), failures) == "k3d-manager-v1.43.14"
    assert failures == []


def test_unsafe_branch_and_git_or_gateway_failures_publish_nothing(origin_and_clone, monkeypatch):
    published = []
    monkeypatch.setattr(hermes.subprocess, "run", lambda *_a, **_k: type("R", (), {"returncode": 1, "stdout": ""})())
    monkeypatch.setattr(hermes.urllib.request, "urlopen", lambda *_a, **_k: published.append(1))
    hermes._push_checkout_lag('x"bad')
    hermes._push_checkout_lag("origin/x")
    assert published == []


def test_unreachable_gateway_does_not_escape(origin_and_clone, monkeypatch):
    _origin, _seed, _clone = origin_and_clone
    monkeypatch.setattr(hermes.subprocess, "run", lambda *_a, **_k:
                        type("R", (), {"returncode": 0, "stdout": "0\n"})())
    monkeypatch.setattr(hermes.urllib.request, "urlopen", lambda *_a, **_k: (_ for _ in ()).throw(OSError("offline")))
    assert hermes._push_checkout_lag("origin/deploy/hub") is None


def test_paused_refresh_still_publishes_checkout_lag(origin_and_clone, monkeypatch):
    _origin, _seed, _clone = origin_and_clone
    monkeypatch.delenv("K3DM_INDEX_REF", raising=False)
    monkeypatch.setattr(hermes, "_index_ref", lambda: ("origin/k3d-manager-v1.43.14", "k3d-manager-v1.43.14"))
    monkeypatch.setattr(hermes, "_current_release_branch", lambda current, _env, _failed=None: current)
    monkeypatch.setattr(hermes.subprocess, "run", lambda *_a, **_k:
                        type("R", (), {"returncode": 0, "stdout": "", "stderr": ""})())
    lag = []
    monkeypatch.setattr(hermes, "_push_checkout_lag", lambda *args: lag.append(args))
    monkeypatch.setattr(hermes, "_push_index_metrics", lambda _metrics: None)
    state = {"index_paused_until": 200}
    assert hermes._refresh_index(state, now=100) is None
    assert state["index_ref"] == "origin/k3d-manager-v1.43.14"
    assert lag == [("origin/deploy/hub",)]


def test_index_fetched_is_retained_on_release_fetch_failure(origin_and_clone, monkeypatch):
    _origin, _seed, clone = origin_and_clone
    previous = {"ref": "origin/k3d-manager-v1.43.13", "at": 77}
    state = {"index_fetched": previous.copy()}
    monkeypatch.setattr(hermes, "_index_ref", lambda: ("origin/k3d-manager-v1.43.14", "k3d-manager-v1.43.14"))
    real_run = hermes.subprocess.run

    def fail_release_fetch(command, **kwargs):
        if command[:2] == ["git", "fetch"] and "k3d-manager-v1.43.14" in command[-1]:
            return type("R", (), {"returncode": 1, "stdout": "", "stderr": "offline"})()
        return real_run(command, **kwargs)

    monkeypatch.setattr(hermes.subprocess, "run", fail_release_fetch)
    monkeypatch.setattr(hermes, "_push_index_metrics", lambda _metrics: None)
    hermes._refresh_index(state, now=1000)
    assert state["index_fetched"] == previous


def test_index_fetched_is_retained_on_release_lookup_failure(origin_and_clone, monkeypatch):
    _origin, _seed, clone = origin_and_clone
    previous = {"ref": "origin/k3d-manager-v1.43.13", "at": 77}
    state = {"index_fetched": previous.copy(), "index_fingerprint": "same",
             "retrieval_probe_last_attempt": 1000}
    monkeypatch.setattr(hermes, "_index_ref", lambda: ("origin/k3d-manager-v1.43.14", "k3d-manager-v1.43.14"))
    monkeypatch.setattr(hermes, "corpus_fingerprint", lambda *_a, **_k: "same")
    real_run = hermes.subprocess.run

    def fail_lookup(command, **kwargs):
        if command[:2] == ["git", "ls-remote"]:
            return type("R", (), {"returncode": 1, "stdout": "", "stderr": "offline"})()
        if command[0] != "git" and "k3dm-vectordb-status" in command[0]:
            return type("R", (), {"returncode": 0, "stdout":
                                   '{"available":true,"rows":1,"corpus_docs":1}', "stderr": ""})()
        return real_run(command, **kwargs)

    monkeypatch.setattr(hermes.subprocess, "run", fail_lookup)
    monkeypatch.setattr(hermes, "_push_checkout_lag", lambda *_args: None)
    monkeypatch.setattr(hermes, "_push_index_metrics", lambda _metrics: None)
    hermes._refresh_index(state, now=1001)
    assert state["index_fetched"] == previous


def test_index_fetched_renews_after_successful_release_lookup(origin_and_clone, monkeypatch):
    _origin, seed, clone = origin_and_clone
    git(seed, "push", "origin", "HEAD:refs/heads/k3d-manager-v1.43.100")
    state = {"index_fetched": {"ref": "origin/k3d-manager-v1.43.13", "at": 77},
             "index_fingerprint": "same", "retrieval_probe_last_attempt": 1000}
    monkeypatch.setattr(hermes, "_index_ref", lambda: ("origin/k3d-manager-v1.43.14", "k3d-manager-v1.43.14"))
    monkeypatch.setattr(hermes, "corpus_fingerprint", lambda *_a, **_k: "same")
    real_run = hermes.subprocess.run

    def status_ok(command, **kwargs):
        if command[0] != "git" and "k3dm-vectordb-status" in command[0]:
            return type("R", (), {"returncode": 0, "stdout":
                                   '{"available":true,"rows":1,"corpus_docs":1}', "stderr": ""})()
        return real_run(command, **kwargs)

    monkeypatch.setattr(hermes.subprocess, "run", status_ok)
    monkeypatch.setattr(hermes, "_push_checkout_lag", lambda *_args: None)
    monkeypatch.setattr(hermes, "_push_index_metrics", lambda _metrics: None)
    hermes._refresh_index(state, now=1002)
    assert state["index_fetched"] == {"ref": "origin/k3d-manager-v1.43.100", "at": 1002}


def test_urgent_bug_reader_uses_fresh_release_ref_not_worktree_or_archive(origin_and_clone):
    _origin, _seed, clone = origin_and_clone
    bugs = clone / "docs" / "bugs"
    (bugs / "archive").mkdir(parents=True)
    (bugs / "2026-12-10-origin.md").write_text("**Status:** OPEN\n**Priority:** P0\n")
    (bugs / "archive" / "old.md").write_text("**Status:** OPEN\n**Priority:** P0\n")
    git(clone, "add", "docs/bugs")
    git(clone, "commit", "-m", "bug list")
    fetched_commit = git(clone, "rev-parse", "HEAD")
    git(clone, "update-ref", "refs/remotes/origin/k3d-manager-v1.43.14", fetched_commit)
    (bugs / "2026-12-08-head-only.md").write_text("**Status:** OPEN\n**Priority:** P0\n")
    git(clone, "add", "docs/bugs/2026-12-08-head-only.md")
    git(clone, "commit", "-m", "head-only bug")
    (bugs / "2026-12-09-worktree.md").write_text("**Status:** OPEN\n**Priority:** P0\n")
    rows, ref, commit = hermes._read_urgent_bugs(
        {"index_fetched": {"ref": "origin/k3d-manager-v1.43.14", "at": 1000}}, 1001)
    assert ref == "origin/k3d-manager-v1.43.14"
    assert commit == git(clone, "rev-parse", "--short=8", ref)
    assert git(clone, "rev-parse", "HEAD") != git(clone, "rev-parse", ref)
    assert [name for name, _ in rows] == ["2026-12-10-origin.md"]


@pytest.mark.parametrize("state,now,error_name", [
    ({}, 1000, "IndexNotFresh"),
    ({"index_fetched": {"ref": "origin/k3d-manager-v1.43.14", "at": 1000}}, 1000 + 7201, "IndexNotFresh"),
    ({"index_fetched": {"ref": "origin/not-a-release", "at": 1000}}, 1001, "InvalidReleaseRef"),
])
def test_urgent_bug_reader_rejects_missing_stale_or_invalid_ref(origin_and_clone, state, now, error_name):
    error_type = getattr(hermes, error_name)
    with pytest.raises(error_type):
        hermes._read_urgent_bugs(state, now)


def test_real_urgent_reader_freshness_failures_and_quiet_control(origin_and_clone, monkeypatch):
    from hermes import urgent_bug_reminder

    _origin, _seed, clone = origin_and_clone
    bugs = clone / "docs" / "bugs"
    bugs.mkdir(parents=True)
    now_dt = datetime.now().astimezone().replace(hour=9, minute=0, second=0, microsecond=0)
    due_day = (now_dt.date() - timedelta(days=1)).isoformat()
    (bugs / f"{due_day}-due.md").write_text("**Status:** OPEN\n**Priority:** P0\n")
    git(clone, "add", "docs/bugs")
    git(clone, "commit", "-m", "due bug")
    git(clone, "update-ref", "refs/remotes/origin/k3d-manager-v1.43.14", "HEAD")
    now = now_dt.timestamp()
    posts = []
    age_state = {"index_fetched": {"ref": "origin/k3d-manager-v1.43.14", "at": now - 7260}}
    outcome = urgent_bug_reminder.daily_reminder(
        lambda: hermes._read_urgent_bugs(age_state, now), {}, now_dt, {},
        lambda text: posts.append(text) or True)
    assert outcome == "posted" and "IndexNotFresh" in posts[-1]
    assert "without a valid priority" not in posts[-1]

    rows, _ref, _commit = hermes._read_urgent_bugs(
        {"index_fetched": {"ref": "origin/k3d-manager-v1.43.14", "at": now - 7199}}, now)
    assert any(name.endswith("-due.md") for name, _ in rows)

    cases = [
        ({}, "IndexNotFresh"),
        ({"index_fetched": {"ref": "origin/not-a-release", "at": now}}, "InvalidReleaseRef"),
        ({"index_fetched": {"ref": "origin/k3d-manager-v9.9.9", "at": now}}, "GitReadFailed"),
    ]
    for state, error_name in cases:
        posted = []
        assert urgent_bug_reminder.daily_reminder(
            lambda state=state: hermes._read_urgent_bugs(state, now), {}, now_dt, {},
            lambda text: posted.append(text) or True) == "posted"
        assert error_name in posted[0]

    empty_bug_ref = "origin/k3d-manager-v1.43.16"
    (bugs / "archive").mkdir()
    (bugs / "archive" / "old.md").write_text("archived\n")
    git(clone, "rm", "docs/bugs/*.md")
    git(clone, "add", "docs/bugs/archive/old.md")
    git(clone, "commit", "-m", "empty direct bug list")
    git(clone, "update-ref", f"refs/remotes/{empty_bug_ref}", "HEAD")
    posted = []
    assert urgent_bug_reminder.daily_reminder(
        lambda: hermes._read_urgent_bugs({"index_fetched": {"ref": empty_bug_ref, "at": now}}, now),
        {}, now_dt, {}, lambda text: posted.append(text) or True) == "posted"
    assert "EmptyBugList" in posted[0]

    real_run = hermes.subprocess.run
    def timeout_on_tree(command, **kwargs):
        if command[:3] == ["git", "ls-tree", "-z"]:
            raise subprocess.TimeoutExpired(command, 60)
        return real_run(command, **kwargs)
    monkeypatch.setattr(hermes.subprocess, "run", timeout_on_tree)
    posted = []
    assert urgent_bug_reminder.daily_reminder(
        lambda: hermes._read_urgent_bugs({"index_fetched": {"ref": "origin/k3d-manager-v1.43.14", "at": now}}, now),
        {}, now_dt, {}, lambda text: posted.append(text) or True) == "posted"
    assert "GitReadFailed" in posted[0]
    monkeypatch.setattr(hermes.subprocess, "run", real_run)

    (bugs / f"{now_dt.date().isoformat()}-today.md").write_text("**Status:** OPEN\n**Priority:** P0\n")
    git(clone, "add", "docs/bugs")
    git(clone, "commit", "-m", "today bug")
    git(clone, "update-ref", f"refs/remotes/{empty_bug_ref}", "HEAD")
    no_due_posts = []
    assert urgent_bug_reminder.daily_reminder(
        lambda: hermes._read_urgent_bugs({"index_fetched": {"ref": empty_bug_ref, "at": now}}, now),
        {}, now_dt, {}, lambda text: no_due_posts.append(text) or True) == "quiet"
    assert no_due_posts == []


def test_refresh_fetches_newest_release_docs_without_moving_head(origin_and_clone, monkeypatch):
    _origin, seed, clone = origin_and_clone
    base = git(seed, "rev-parse", "HEAD")
    git(seed, "branch", "k3d-manager-v1.43.9", base)
    git(seed, "push", "origin", "k3d-manager-v1.43.9")
    git(seed, "checkout", "-b", "k3d-manager-v1.43.100")
    (seed / "docs" / "newest.md").write_text("newest release docs\n")
    git(seed, "add", "docs/newest.md"); git(seed, "commit", "-m", "newest docs")
    git(seed, "push", "origin", "k3d-manager-v1.43.100")
    head_before = git(clone, "rev-parse", "HEAD")
    monkeypatch.delenv("K3DM_INDEX_REF", raising=False)
    monkeypatch.setattr(hermes, "corpus_fingerprint", lambda *_a, **_k: "same")
    real_run = hermes.subprocess.run

    def run(command, **kwargs):
        if command[0] == "git":
            return real_run(command, **kwargs)
        assert command[-2:] == ["--json"] or command[-1] == "--json"
        return type("R", (), {"returncode": 0, "stdout": '{"available":true,"rows":1,"corpus_docs":1}', "stderr": ""})()

    monkeypatch.setattr(hermes.subprocess, "run", run)
    monkeypatch.setattr(hermes, "_push_checkout_lag", lambda *_args: None)
    monkeypatch.setattr(hermes, "_push_index_metrics", lambda _metrics: None)
    state = {"index_fingerprint": "same", "retrieval_probe_last_attempt": 1000}
    hermes._refresh_index(state, now=1000)
    assert state["index_ref"] == "origin/k3d-manager-v1.43.100"
    assert git(clone, "show", "origin/k3d-manager-v1.43.100:docs/newest.md") == "newest release docs"
    assert git(clone, "rev-parse", "HEAD") == head_before


def test_explicit_index_ref_wins_without_remote_release_lookup(origin_and_clone, monkeypatch):
    _origin, _seed, clone = origin_and_clone
    monkeypatch.setenv("K3DM_INDEX_REF", "origin/k3d-manager-v1.43.14")
    real_run = hermes.subprocess.run
    calls = []

    def run(command, **kwargs):
        calls.append(command)
        if command[0] == "git":
            return real_run(command, **kwargs)
        return type("R", (), {"returncode": 0, "stdout": '{"available":true,"rows":1,"corpus_docs":1}', "stderr": ""})()

    monkeypatch.setattr(hermes.subprocess, "run", run)
    monkeypatch.setattr(hermes, "corpus_fingerprint", lambda *_a, **_k: "same")
    monkeypatch.setattr(hermes, "_current_release_branch", lambda *_a: pytest.fail("explicit ref must win"))
    monkeypatch.setattr(hermes, "_push_checkout_lag", lambda *_args: None)
    monkeypatch.setattr(hermes, "_push_index_metrics", lambda _metrics: None)
    state = {"index_fingerprint": "same", "retrieval_probe_last_attempt": 1000}
    hermes._refresh_index(state, now=1000)
    assert state["index_ref"] == "origin/k3d-manager-v1.43.14"
    fetch_calls = [command for command in calls if command[:2] == ["git", "fetch"]]
    assert fetch_calls == [
        ["git", "fetch", "--quiet", "origin", "k3d-manager-v1.43.14"],
        ["git", "fetch", "--quiet", "origin",
         "+refs/heads/deploy/hub:refs/remotes/origin/deploy/hub"],
    ]
    assert not any(command[:3] == ["git", "ls-remote", "--heads"] for command in calls)
