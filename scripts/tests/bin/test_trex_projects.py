"""End to end contract tests for per-repository t-rex facts."""
import json
import os
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts/lib"))
SHA_A, SHA_B, SHA_C = "a" * 40, "b" * 40, "c" * 40


class FakeRunner:
    def __init__(self, world):
        self.world = world
        self.calls = []
        self.refs = {}
        self.origins = {}
        self.checks = {}
        self.objects = {}
        self.fetchable = set()
        self.ahead_counts = {}
        self.place_value = SHA_A
        self.place_error = False
        self.fail_refs = set()
        self.fail_gh = set()
        self.delays = {}
        self.logs = {}
        self.fail_logs = set()

    def __call__(self, args, timeout, **kwargs):
        self.calls.append((list(args), timeout))
        if args and args[0] == "ssh":
            if self.place_error:
                raise RuntimeError("ssh failed")
            return self.place_value or ""
        if args and args[0] == "gh":
            endpoint = args[-1]
            if "/logs" in endpoint:
                job_id = endpoint.split("/jobs/", 1)[1].split("/", 1)[0]
                if job_id in self.fail_logs:
                    raise RuntimeError("log unavailable")
                return self.logs.get(job_id, "")
            owner_repo = endpoint.split("repos/", 1)[1].split("/commits/", 1)[0]
            commit = endpoint.split("/commits/", 1)[1].split("/check-runs", 1)[0]
            if (owner_repo, commit) in self.fail_gh:
                raise RuntimeError("gh unavailable")
            rows = self.checks.get((owner_repo, commit), self.checks.get((owner_repo, "*"), [
                {"id": 1, "name": "ci", "status": "completed", "conclusion": "success"}]))
            return json.dumps([{"check_runs": rows}])
        if args and args[0] == "git":
            repo = Path(args[args.index("-C") + 1]) if "-C" in args else None
            rest = args[args.index("-C") + 2:] if "-C" in args else args[1:]
            if rest[:3] == ["config", "--get", "core.sshCommand"]:
                raise RuntimeError("not configured")
            if rest[:3] == ["remote", "get-url", "origin"]:
                return self.origins.get(repo, "https://github.com/owner/demo.git") + "\n"
            if rest[:1] == ["ls-remote"]:
                if repo in self.fail_refs:
                    raise RuntimeError("refs unavailable")
                return self.refs.get(repo, f"{SHA_A} refs/heads/main\n")
            if rest[:2] == ["cat-file", "-e"]:
                commit = rest[2].split("^", 1)[0]
                if commit not in self.objects.get(repo, {SHA_A, SHA_B, SHA_C}):
                    raise RuntimeError("object missing")
                return ""
            if "fetch" in rest:
                commit = rest[-1]
                if commit not in self.fetchable:
                    raise RuntimeError("fetch unavailable")
                self.objects.setdefault(repo, set()).add(commit)
                return ""
            if rest[:2] == ["rev-list", "--count"]:
                pair = tuple(rest[2].split(".."))
                if pair in self.ahead_counts:
                    value = self.ahead_counts[pair]
                    if isinstance(value, Exception):
                        raise value
                    return f"{value}\n"
                return "1\n"
        raise AssertionError(f"unexpected command: {args!r}")

    def count(self, executable):
        return sum(1 for args, _ in self.calls if args and args[0] == executable)


@pytest.fixture(autouse=True)
def isolated_state(tmp_path, monkeypatch):
    home, state = tmp_path / "home", tmp_path / "state"
    home.mkdir()
    state.mkdir()
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setenv("XDG_STATE_HOME", str(state))
    worktrees = tmp_path / "worktrees"
    worktrees.mkdir()
    monkeypatch.setenv("K3DM_WORKTREE_ROOT", str(worktrees))
    assert os.environ["HOME"] == str(home) and os.environ["XDG_STATE_HOME"] == str(state)
    assert worktrees.is_dir()


@pytest.fixture
def world_factory(tmp_path, monkeypatch):
    import trex_projects as tp

    counter = 0

    def make(names=("demo",), schemes=None, list_paths=None, places=None):
        nonlocal counter
        counter += 1
        base = tmp_path / f"world-{counter}"
        root = base / "repo-root"
        clones = {name: base / "clones" / name for name in names}
        for clone in clones.values():
            clone.mkdir(parents=True)
        (root / "docs/bugs").mkdir(parents=True)
        (root / "scripts/lib").mkdir(parents=True)
        (root / "docs/bugs/2026-12-01-baseline.md").write_text("**Status:** CLOSED\n**Priority:** P2\n")
        ledger_root = base / "worktrees"
        ledger_root.mkdir()
        (ledger_root / "ledger.jsonl").write_text("")
        projects = base / "projects.list"
        paths = list_paths or {}
        scheme_map = schemes or {}
        project_lines = []
        for name in names:
            local = paths.get(name, str(clones[name]))
            project_lines.append(f"{name}|{local}|public/{name}|{scheme_map.get(name, 'tag')}|main")
        projects.write_text("\n".join(project_lines) + "\n")
        place_file = base / "project-places.list"
        place_file.write_text(places if places is not None else "")
        monkeypatch.setenv("K3DM_PROJECTS_LIST", str(projects))
        monkeypatch.setenv("K3DM_PROJECT_PLACES_LIST", str(place_file))
        monkeypatch.setenv("K3DM_WORKTREE_ROOT", str(ledger_root))
        monkeypatch.setattr(tp, "__file__", str(root / "scripts/lib/trex_projects.py"))
        cache = Path(os.environ["XDG_STATE_HOME"]) / "k3d-manager/trex/projects.json"
        cache.unlink(missing_ok=True)
        runner = FakeRunner(None)
        runner.world = {"root": root, "base": base, "clones": clones, "projects": projects,
                        "places": place_file, "ledger": ledger_root / "ledger.jsonl", "cache": cache,
                        "names": names, "module": tp}
        def select():
            monkeypatch.setenv("K3DM_PROJECTS_LIST", str(projects))
            monkeypatch.setenv("K3DM_PROJECT_PLACES_LIST", str(place_file))
            monkeypatch.setenv("K3DM_WORKTREE_ROOT", str(ledger_root))
        for clone in clones.values():
            runner.origins[clone] = "https://github.com/owner/demo.git"
            runner.objects[clone] = {SHA_A, SHA_B, SHA_C}
        return runner.world | {"runner": runner, "collect": tp.collect, "select": select}

    return make


def run(world, now=10_000, **kwargs):
    world["select"]()
    return world["collect"](runner=world["runner"], now=now, **kwargs)


def by_name(rows):
    return {row["name"]: row for row in rows}


def put_refs(world, name, *refs):
    clone = world["clones"][name]
    world["runner"].refs[clone] = "\n".join(f"{sha} {ref}" for sha, ref in refs) + "\n"


def ci_rows(*items):
    return [dict(item) for item in items]


def check_row(row, name):
    return next(item for item in row["promote"]["checks"] if item["name"] == name)


def test_version_is_newest_unreleased_branch(world_factory):
    w = world_factory(schemes={"demo": "tag"})
    put_refs(w, "demo", (SHA_A, "refs/heads/v0.0.9"), (SHA_B, "refs/heads/v0.0.21"),
             (SHA_C, "refs/tags/v0.0.4"), (SHA_A, "refs/tags/v0.0.21^{}"), (SHA_C, "refs/heads/main"))
    row = by_name(run(w))["demo"]
    assert (row["version"], row["released"], row["head"]) == ("v0.0.21", "v0.0.4", SHA_B)

    w = world_factory()
    put_refs(w, "demo", (SHA_A, "refs/heads/v0.0.9"), (SHA_B, "refs/tags/v0.0.21"), (SHA_C, "refs/heads/main"))
    assert by_name(run(w))["demo"]["head"] == SHA_C
    w = world_factory()
    put_refs(w, "demo", (SHA_C, "refs/heads/main"))
    row = by_name(run(w))["demo"]
    assert row["version"] is None and row["released"] is None and row["head"] == SHA_C
    w = world_factory(names=("k3d-manager",), schemes={"k3d-manager": "branch"})
    w["runner"].origins[w["clones"]["k3d-manager"]] = "https://github.com/owner/k3d-manager.git"
    w["runner"].refs[w["clones"]["k3d-manager"]] = (
        f"{SHA_A} refs/heads/k3d-manager-v0.0.9\n{SHA_B} refs/heads/k3d-manager-v0.0.21\n"
        f"{SHA_C} refs/heads/main\n")
    branch_row = by_name(run(w))["k3d-manager"]
    assert branch_row["version"] == "v0.0.21" and branch_row["head"] == SHA_B

    w = world_factory()
    put_refs(w, "demo", (SHA_A, "refs/tags/v0.0.4^{}"))
    row = by_name(run(w))["demo"]
    assert row["version"] is None and row["head"] is None
    assert row["ci"]["state"] == "unknown" and row["promote"]["state"] == "unknown"
    w = world_factory(places="demo|kgi-vm|demo-host\n")
    put_refs(w, "demo", (SHA_A, "refs/tags/v0.0.4"))
    row = by_name(run(w))["demo"]
    assert row["head"] is None and row["ci"]["state"] == "unknown" and row["promote"]["state"] == "unknown"


def test_ci_states(world_factory):
    scenarios = [
        (ci_rows({"id": 1, "name": "skip", "status": "completed", "conclusion": "skipped"},
                 {"id": 2, "name": "neutral", "status": "completed", "conclusion": "neutral"}), "passed", "ready"),
        (ci_rows({"id": 1, "name": "run", "status": "in_progress"}), "running", "not_ready"),
        (ci_rows({"id": 1, "name": "bad", "status": "completed", "conclusion": "failure"},
                 {"id": 2, "name": "run", "status": "queued"}), "failed", "not_ready"),
        (ci_rows({"id": 1, "name": "cancel", "status": "completed", "conclusion": "cancelled"}), "failed", "not_ready"),
        (ci_rows({"id": 1, "name": "null", "status": "completed", "conclusion": None}), "failed", "not_ready"),
        ([], "none", "not_ready"),
    ]
    for checks, ci_state, promote in scenarios:
        w = world_factory(places="demo|hub|hub-ref\n")
        put_refs(w, "demo", (SHA_B, "refs/heads/main"), (SHA_A, "refs/heads/deploy/hub"))
        w["runner"].checks[("owner/demo", SHA_B)] = checks
        w["runner"].ahead_counts[(SHA_A, SHA_B)] = 1
        row = by_name(run(w))["demo"]
        assert row["ci"]["state"] == ci_state and row["promote"]["state"] == promote
        if ci_state == "passed":
            assert check_row(row, "ci")["detail"] == "2 checks passed"
        if ci_state == "running":
            assert check_row(row, "ci")["detail"] == "still running"
        if ci_state == "failed":
            assert check_row(row, "ci")["detail"] == "1 of 2 checks failed" if len(checks) == 2 else \
                check_row(row, "ci")["detail"] == "1 of 1 checks failed"
    w = world_factory(places="demo|hub|hub-ref\n")
    put_refs(w, "demo", (SHA_B, "refs/heads/main"), (SHA_A, "refs/heads/deploy/hub"))
    w["runner"].fail_gh.add(("owner/demo", SHA_B))
    row = by_name(run(w))["demo"]
    assert row["ci"] == {"state": "unknown", "passed": None, "total": None}
    assert row["promote"]["state"] == "unknown"
    w = world_factory(places="demo|hub|hub-ref\n")
    put_refs(w, "demo", (SHA_B, "refs/heads/main"), (SHA_A, "refs/heads/deploy/hub"))
    w["runner"].checks[("owner/demo", SHA_B)] = ci_rows(
        {"id": 1, "name": "same", "status": "completed", "conclusion": "failure"},
        {"id": 2, "name": "same", "status": "completed", "conclusion": "success"})
    row = by_name(run(w))["demo"]
    assert row["ci"]["state"] == "passed" and row["ci"]["passed"] == 1 and row["ci"]["total"] == 1


def test_ci_asked_by_commit_at_clone_origin(world_factory):
    w = world_factory()
    clone = w["clones"]["demo"]
    w["runner"].origins[clone] = "https://github.com/private-owner/private-clone.git"
    put_refs(w, "demo", (SHA_B, "refs/heads/main"))
    rows = run(w)
    output = json.dumps(rows)
    api_calls = [args[-1] for args, _ in w["runner"].calls if args[0] == "gh"]
    assert api_calls == [f"repos/private-owner/private-clone/commits/{SHA_B}/check-runs?per_page=100"]
    assert "private-owner" not in output and "github.com" not in output
    w = world_factory()
    put_refs(w, "demo", (SHA_B, "refs/heads/main"))
    original = w["runner"]
    class OriginFailsOnlyForCi:
        def __init__(self):
            self.remote_reads = 0
        def __call__(self, args, timeout, **kwargs):
            if args[0] == "git" and args[-3:] == ["remote", "get-url", "origin"]:
                self.remote_reads += 1
                if self.remote_reads == 2:
                    raise RuntimeError("origin unreadable")
            return original(args, timeout, **kwargs)
    w["select"]()
    row = by_name(w["collect"](runner=OriginFailsOnlyForCi(), now=10_000))["demo"]
    assert row["head"] == SHA_B and row["ci"]["state"] == "unknown"
    w = world_factory()
    clone = w["clones"]["demo"]
    w["runner"].origins[clone] = "https://gitlab.com/owner/demo.git"
    row = by_name(run(w))["demo"]
    assert row["ci"]["state"] == "unknown" and row["version"] is None


def test_promote_ready_needs_three_passes(world_factory):
    w = world_factory(places="demo|hub|hub-ref\n")
    put_refs(w, "demo", (SHA_B, "refs/heads/main"), (SHA_A, "refs/heads/deploy/hub"))
    w["runner"].ahead_counts[(SHA_A, SHA_B)] = 1
    assert by_name(run(w))["demo"]["promote"]["state"] == "ready"
    w = world_factory(places="demo|hub|hub-ref\n")
    put_refs(w, "demo", (SHA_B, "refs/heads/main"), (SHA_A, "refs/heads/deploy/hub"))
    w["runner"].checks[("owner/demo", SHA_B)] = ci_rows({"id": 1, "name": "x", "status": "completed", "conclusion": "failure"})
    w["runner"].ahead_counts[(SHA_A, SHA_B)] = 1
    assert by_name(run(w))["demo"]["promote"]["state"] == "not_ready"
    w = world_factory(places="demo|hub|hub-ref\n")
    put_refs(w, "demo", (SHA_B, "refs/heads/main"), (SHA_A, "refs/heads/deploy/hub"))
    w["runner"].ahead_counts[(SHA_A, SHA_B)] = 1
    w["ledger"].write_text(json.dumps({"event": "start", "version": "v1", "slug": "x", "project": "demo"}) + "\n" +
                           json.dumps({"event": "codex_exit", "version": "v1", "slug": "x"}) + "\n")
    assert by_name(run(w))["demo"]["promote"]["state"] == "not_ready"
    w = world_factory(places="demo|hub|hub-ref\n")
    put_refs(w, "demo", (SHA_B, "refs/heads/main"), (SHA_A, "refs/heads/deploy/hub"))
    w["runner"].ahead_counts[(SHA_A, SHA_B)] = 1
    (w["root"] / "docs/bugs/2026-12-18-open.md").write_text("**Project:** demo\n**Status:** OPEN\n**Priority:** P1\n")
    assert by_name(run(w))["demo"]["promote"]["state"] == "not_ready"
    for unknown in ("ci", "dispatches", "bugs"):
        w = world_factory(places="demo|hub|hub-ref\n")
        put_refs(w, "demo", (SHA_B, "refs/heads/main"), (SHA_A, "refs/heads/deploy/hub"))
        w["runner"].ahead_counts[(SHA_A, SHA_B)] = 1
        if unknown == "ci":
            w["runner"].fail_gh.add(("owner/demo", SHA_B))
        elif unknown == "dispatches":
            w["ledger"].unlink()
        else:
            (w["root"] / "docs/bugs/2026-12-01-baseline.md").unlink()
        row = by_name(run(w))["demo"]
        assert row["promote"]["state"] == "unknown"
        assert check_row(row, unknown)["result"] == "unknown"


def test_unreadable_place_is_unknown(world_factory):
    for commit, revcount in ((None, 1), ("abc", 1), (SHA_A, RuntimeError("rev-list failed")), (SHA_A, 0)):
        w = world_factory(places="demo|hub|hub-ref\n")
        put_refs(w, "demo", (SHA_B, "refs/heads/main"), (commit or SHA_C, "refs/heads/deploy/hub"))
        if commit is None:
            w["runner"].refs[w["clones"]["demo"]] = f"{SHA_B} refs/heads/main\n"
        elif commit == "abc":
            w["runner"].refs[w["clones"]["demo"]] = f"{SHA_B} refs/heads/main\nabc refs/heads/deploy/hub\n"
        else:
            w["runner"].objects[w["clones"]["demo"]] = {SHA_A, SHA_B, SHA_C}
            w["runner"].ahead_counts[(commit, SHA_B)] = revcount
        row = by_name(run(w))["demo"]
        assert row["promote"]["state"] == "unknown" and row["places"][0]["ahead"] is None, (commit, revcount, row)


def test_place_names_are_checked(world_factory):
    import trex_projects as tp

    w = world_factory(names=("demo", "kgi", "hub", "m4"))
    for place in ("-oProxyCommand=x", "-v", "", "a b", "a;b", "user@host", "host\t", "host\x1b"):
        w["places"].write_text(f"demo|{place}|demo-host\n")
        assert tp._places(w["places"], {"demo"}) == ({}, False), repr(place)
    w["places"].write_text("demo|kgi-vm|demo-host\nkgi|hub|hub-ref\nhub|m4.local|hub-ref\n")
    rows, ok = tp._places(w["places"], {"demo", "kgi", "hub", "m4"})
    assert ok and rows == {"demo": ("kgi-vm", "demo-host"), "kgi": ("hub", "hub-ref"),
                          "hub": ("m4.local", "hub-ref")}


def test_a_place_name_with_a_hyphen_never_reaches_ssh(world_factory):
    w = world_factory(places="demo|-oProxyCommand=x|demo-host\n")
    row = by_name(run(w))["demo"]
    assert row["promote"]["state"] == "unknown"
    assert w["runner"].count("ssh") == 0
    w = world_factory(places="demo|kgi-vm|demo-host\n")
    put_refs(w, "demo", (SHA_B, "refs/heads/main"), (SHA_A, "refs/heads/deploy/demo"))
    w["runner"].ahead_counts[(SHA_A, SHA_B)] = 1
    row = by_name(run(w))["demo"]
    assert row["promote"]["state"] == "ready"
    assert w["runner"].count("ssh") == 1


def test_nothing_and_not_used(world_factory):
    w = world_factory(places="demo|hub|hub-ref\n")
    put_refs(w, "demo", (SHA_A, "refs/heads/main"), (SHA_A, "refs/heads/deploy/hub"))
    row = by_name(run(w))["demo"]
    assert row["promote"]["state"] == "nothing" and row["places"][0]["ahead"] == 0
    assert row["places"][0]["checked_ts"] == 10_000
    w = world_factory()
    put_refs(w, "demo", (SHA_A, "refs/heads/main"))
    assert by_name(run(w))["demo"]["promote"]["state"] == "not_used"
    for contents in (None, "demo|hub|unknown\n", "unknown|x|demo-host\n", "demo|a|hub-ref\ndemo|b|hub-ref\n"):
        w = world_factory(names=("demo", "other"), places="")
        if contents is None:
            w["places"].unlink()
        else:
            w["places"].write_text(contents)
        for name in w["names"]:
            put_refs(w, name, (SHA_A, "refs/heads/main"))
        assert all(row["promote"]["state"] == "unknown" for row in run(w))


def test_bug_belongs_to_repo(world_factory):
    cases = [
        ("2026-12-01-generic.md", "**Repo:** t-rex\n**Status:** OPEN\n**Priority:** P1\n", {"t-rex"}),
        ("2026-12-01-two.md", "**Repos:** demo, t-rex\n**Status:** OPEN\n**Priority:** P1\n", {"demo", "t-rex"}),
        ("2026-12-01-generic.md", "**Reported by:** t-rex\n**Status:** OPEN\n**Priority:** P1\n", {"k3d-manager"}),
        ("2026-12-01-tw-stock-bug.md", "**Status:** OPEN\n**Priority:** P1\n", {"tw-stock-demo"}),
        ("2026-12-01-tw-stocks-bug.md", "**Status:** OPEN\n**Priority:** P1\n", {"k3d-manager"}),
        ("2026-12-01-k3dm-trex-source-bug.md", "**Status:** OPEN\n**Priority:** P1\n", {"k3d-manager"}),
        ("2026-12-01-demo-p2.md", "**Project:** demo\n**Status:** OPEN\n**Priority:** P2 (was P1)\n", set()),
        ("2026-12-01-demo-landed.md", "**Project:** demo\n**Status:** LANDED\n**Priority:** P1\n", set()),
        ("2026-12-01-demo-reopened.md", "**Project:** demo\n**Status:** REOPENED\n**Priority:** P1\n", {"demo"}),
        ("2026-12-01-demo-no-priority.md", "**Project:** demo\n**Status:** OPEN\n", {"demo"}),
        ("2026-12-01-demo-closed.md", "**Project:** demo\n**Status:** CLOSED\n", set()),
        ("2026-10-31-demo-old.md", "**Project:** demo\n", set()),
        ("2026-11-01-demo-new.md", "**Project:** demo\n", {"demo"}),
    ]
    names = ("k3d-manager", "tw-stock-demo", "t-rex", "demo")
    for filename, content, failing in cases:
        w = world_factory(names=names)
        bugs = w["root"] / "docs/bugs"
        for file in bugs.glob("*.md"):
            file.unlink()
        (bugs / filename).write_text(content)
        rows = by_name(run(w))
        for name in names:
            expected = "fail" if name in failing else "pass"
            assert check_row(rows[name], "bugs")["result"] == expected
    w = world_factory()
    for file in (w["root"] / "docs/bugs").glob("*.md"):
        file.unlink()
    assert check_row(by_name(run(w))["demo"], "bugs")["result"] == "unknown"
    w = world_factory()
    (w["root"] / "docs/bugs/2026-12-18-bad.md").write_bytes(b"\xff")
    assert check_row(by_name(run(w))["demo"], "bugs")["result"] == "unknown"


def test_finished_dispatch_blocks_only_its_repo(world_factory):
    scenarios = [
        ([{"event": "start"}, {"event": "codex_exit"}], "fail", "build exited without landing"),
        ([{"event": "start"}, {"event": "agent_exit"}, {"event": "codex_usage"}], "fail", "build exited without landing"),
        ([{"event": "start"}, {"event": "codex_exit"}, {"event": "resume"}], "pass", "1 task still running"),
        ([{"event": "start", "role": "review"}, {"event": "agent_exit"}], "pass", "no finished build awaiting land"),
        ([{"event": "start"}, {"event": "codex_exit"}, {"event": "close"}], "pass", "no finished build awaiting land"),
    ]
    for events, expected, detail in scenarios:
        w = world_factory(places="demo|hub|hub-ref\n")
        put_refs(w, "demo", (SHA_B, "refs/heads/main"), (SHA_A, "refs/heads/deploy/hub"))
        for event in events:
            event.setdefault("version", "v1"); event.setdefault("slug", "task"); event.setdefault("project", "demo")
        w["ledger"].write_text("\n".join(json.dumps(event) for event in events) + "\n")
        w["runner"].ahead_counts[(SHA_A, SHA_B)] = 1
        row = by_name(run(w))["demo"]
        assert check_row(row, "dispatches")["result"] == expected
        assert check_row(row, "dispatches")["detail"] == detail
    w = world_factory(names=("demo", "other"), places="demo|hub|hub-ref\n")
    put_refs(w, "demo", (SHA_B, "refs/heads/main"), (SHA_A, "refs/heads/deploy/hub"))
    w["ledger"].write_text('{"event":"start","version":"v1","slug":"x","project":"other"}\n'
                           '{"event":"codex_exit","version":"v1","slug":"x"}\n')
    w["runner"].ahead_counts[(SHA_A, SHA_B)] = 1
    assert check_row(by_name(run(w))["demo"], "dispatches")["result"] == "pass"
    for content in (None, "{\n", "null\n"):
        w = world_factory()
        if content is None:
            w["ledger"].unlink()
        else:
            w["ledger"].write_text(content)
        row = by_name(run(w))["demo"]
        assert check_row(row, "dispatches")["result"] == "unknown"


def test_cache_limits_calls(world_factory):
    w = world_factory()
    put_refs(w, "demo", (SHA_A, "refs/heads/main"))
    run(w, 10_000)
    initial = w["runner"].count("git") + w["runner"].count("gh")
    run(w, 10_000)
    run(w, 10_299)
    assert w["runner"].count("git") + w["runner"].count("gh") == initial
    run(w, 10_301)
    assert w["runner"].count("git") + w["runner"].count("gh") > initial

    w = world_factory()
    w["runner"].fail_refs.add(w["clones"]["demo"])
    run(w, 20_000)
    failed_calls = w["runner"].count("git")
    run(w, 20_059)
    assert w["runner"].count("git") == failed_calls
    run(w, 20_061)
    assert w["runner"].count("git") > failed_calls

    for fail in (False, True):
        w = world_factory(places="demo|kgi-vm|demo-host\n")
        w["runner"].place_error = fail
        run(w, 30_000)
        ssh_calls = w["runner"].count("ssh")
        run(w, 30_599)
        assert w["runner"].count("ssh") == ssh_calls == 1
        run(w, 30_601)
        assert w["runner"].count("ssh") == 2
    w = world_factory()
    put_refs(w, "demo", (SHA_A, "refs/heads/main"))
    run(w, 40_000)
    before = w["runner"].count("git")
    run(w, 39_999)
    assert w["runner"].count("git") > before

    w = world_factory(places="demo|kgi-vm|demo-host\n")
    put_refs(w, "demo", (SHA_A, "refs/heads/main"))
    w["runner"].place_value = SHA_A
    w["runner"].objects[w["clones"]["demo"]] = {SHA_A, SHA_B}
    w["runner"].ahead_counts[(SHA_A, SHA_B)] = 1
    first = by_name(run(w, 50_000))["demo"]
    assert first["places"][0]["ahead"] == 0
    put_refs(w, "demo", (SHA_B, "refs/heads/main"))
    w["runner"].ahead_counts[(SHA_A, SHA_B)] = 1
    refreshed = by_name(run(w, 50_301))["demo"]
    assert refreshed["places"][0]["commit"] == SHA_A and refreshed["places"][0]["ahead"] == 1

    w = world_factory(places="demo|hub|hub-ref\n")
    put_refs(w, "demo", (SHA_A, "refs/heads/main"), (SHA_A, "refs/heads/deploy/hub"))
    w["runner"].fail_gh.add(("owner/demo", SHA_A))
    assert by_name(run(w, 60_000))["demo"]["ci"]["state"] == "unknown"
    w["runner"].fail_gh.clear()
    w["runner"].checks[("owner/demo", SHA_A)] = ci_rows({"id": 1, "name": "ci", "status": "completed", "conclusion": "success"})
    assert by_name(run(w, 60_061))["demo"]["ci"]["state"] == "passed"
    put_refs(w, "demo", (SHA_B, "refs/heads/main"), (SHA_A, "refs/heads/deploy/hub"))
    w["runner"].checks[("owner/demo", SHA_B)] = ci_rows({"id": 2, "name": "ci", "status": "completed", "conclusion": "failure"})
    changed = by_name(run(w, 60_301))["demo"]
    assert changed["ci"]["state"] == "failed" and changed["promote"]["state"] == "not_ready"


def test_cache_modes_and_damaged_file(world_factory):
    w = world_factory()
    put_refs(w, "demo", (SHA_A, "refs/heads/main"))
    w["runner"].calls.clear()
    run(w)
    cache, lock = w["cache"], w["cache"].with_name("projects.lock")
    assert cache.stat().st_mode & 0o777 == 0o600
    assert cache.parent.stat().st_mode & 0o777 == 0o700
    assert lock.stat().st_mode & 0o777 == 0o600
    cache.write_text("{")
    w["runner"].calls.clear()
    row = by_name(run(w))["demo"]
    assert row["head"] == SHA_A and w["runner"].count("git") > 0


def test_offline_starts_no_process(world_factory, monkeypatch, tmp_path):
    w = world_factory(places="demo|kgi-vm|demo-host\n")
    row = by_name(run(w))["demo"]
    assert row["head"] == SHA_A and row["ci"]["state"] == "passed"
    class OfflineGuard:
        def __init__(self, runner):
            self.runner = runner
        def __call__(self, *args, **kwargs):
            command = args[0]
            if command and (command[0] in ("gh", "ssh") or "ls-remote" in command or "fetch" in command):
                pytest.fail("offline started a network command")
            return self.runner(*args, **kwargs)
    empty = world_factory()
    empty["select"]()
    unknown = by_name(empty["collect"](runner=OfflineGuard(empty["runner"]), now=100, offline=True))["demo"]
    assert unknown["head"] is None and unknown["ci"]["state"] == "unknown"
    run(w)
    w["select"]()
    filled = by_name(w["collect"](runner=OfflineGuard(w["runner"]), now=10_000, offline=True))["demo"]
    assert filled["head"] == SHA_A and filled["ci"]["state"] == "passed", w["cache"].read_text()
    assert filled["places"][0]["commit"] == SHA_A
    assert filled["places"][0]["checked_ts"] == 10_000

    clone = w["clones"]["demo"]
    cache_data = json.loads(w["cache"].read_text())
    cache_data["demo"]["place"] = {"time": 10_000, "value": SHA_C}
    w["cache"].write_text(json.dumps(cache_data))
    w["runner"].objects[clone] = {SHA_A}
    w["places"].write_text("demo|hub|hub-ref\n")
    cache_data["demo"]["refs"]["value"]["hub"] = SHA_C
    w["cache"].write_text(json.dumps(cache_data))
    missing = by_name(w["collect"](runner=OfflineGuard(w["runner"]), now=10_000, offline=True))["demo"]
    assert missing["places"][0]["ahead"] is None

    root = w["root"]
    relative = root / "relative-clone"
    relative.mkdir()
    w["projects"].write_text("demo|relative-clone|public/demo|tag|main\n")
    cache_data = json.loads(w["cache"].read_text())
    cache_data["demo"]["refs"]["value"].update({"head": SHA_B, "hub": SHA_A})
    cache_data["demo"]["ci"]["value"]["commit"] = SHA_B
    w["cache"].write_text(json.dumps(cache_data))
    w["places"].write_text("demo|hub|hub-ref\n")
    w["runner"].objects[relative] = {SHA_A, SHA_B}
    w["runner"].ahead_counts[(SHA_A, SHA_B)] = 1
    other_cwd = tmp_path / "other-cwd"
    other_cwd.mkdir()
    monkeypatch.chdir(other_cwd)
    w["select"]()
    # Offline from another cwd uses the list's relative path from repo root and starts no child.
    result = w["collect"](runner=OfflineGuard(w["runner"]), now=10_001, offline=True)
    assert len(result) == 1 and result[0]["name"] == "demo" and result[0]["places"][0]["ahead"] == 1


@pytest.mark.external  # Uses isolated scratch git repositories and a local file remote only.
def test_clone_is_not_changed(world_factory, tmp_path):
    w = world_factory(places="demo|hub|hub-ref\n")
    origin = tmp_path / "origin.git"
    writer = tmp_path / "writer"
    local = w["clones"]["demo"]
    linked = tmp_path / "linked"
    subprocess.run(["git", "init", "--bare", "-q", str(origin)], check=True)
    subprocess.run(["git", "-C", str(origin), "config", "uploadpack.allowReachableSHA1InWant", "true"], check=True)
    subprocess.run(["git", "init", "-q", str(writer)], check=True)
    for key, value in (("user.email", "test@example.invalid"), ("user.name", "Test")):
        subprocess.run(["git", "-C", str(writer), "config", key, value], check=True)
    (writer / "f").write_text("one")
    subprocess.run(["git", "-C", str(writer), "add", "f"], check=True)
    subprocess.run(["git", "-C", str(writer), "commit", "-qm", "one"], check=True)
    a = subprocess.check_output(["git", "-C", str(writer), "rev-parse", "HEAD"], text=True).strip()
    subprocess.run(["git", "-C", str(writer), "branch", "-M", "main"], check=True)
    subprocess.run(["git", "-C", str(writer), "remote", "add", "origin", str(origin)], check=True)
    subprocess.run(["git", "-C", str(writer), "push", "-q", "-u", "origin", "main"], check=True)
    subprocess.run(["git", "-C", str(origin), "symbolic-ref", "HEAD", "refs/heads/main"], check=True)
    shutil.rmtree(local)
    subprocess.run(["git", "clone", "-q", str(origin), str(local)], check=True)
    control_local = tmp_path / "control"
    subprocess.run(["git", "clone", "-q", str(origin), str(control_local)], check=True)
    # Make a non-tip hub commit and two later main commits after cloning.
    subprocess.run(["git", "-C", str(writer), "checkout", "-qb", "deploy/hub", a], check=True)
    (writer / "hub").write_text("hub")
    subprocess.run(["git", "-C", str(writer), "add", "hub"], check=True)
    subprocess.run(["git", "-C", str(writer), "commit", "-qm", "hub"], check=True)
    hub = subprocess.check_output(["git", "-C", str(writer), "rev-parse", "HEAD"], text=True).strip()
    subprocess.run(["git", "-C", str(writer), "checkout", "-q", "main"], check=True)
    for content in ("two", "three"):
        (writer / "f").write_text(content)
        subprocess.run(["git", "-C", str(writer), "commit", "-qam", content], check=True)
    head = subprocess.check_output(["git", "-C", str(writer), "rev-parse", "HEAD"], text=True).strip()
    tag = "v0.0.9"
    subprocess.run(["git", "-C", str(writer), "push", "-q", "origin", "main", "deploy/hub"], check=True)
    subprocess.run(["git", "-C", str(writer), "tag", tag, head], check=True)
    subprocess.run(["git", "-C", str(writer), "push", "-q", "origin", tag], check=True)
    subprocess.run(["git", "-C", str(local), "remote", "set-url", "origin", str(origin)], check=True)
    subprocess.run(["git", "-C", str(local), "worktree", "add", "--detach", "-q", str(linked), a], check=True)
    w["projects"].write_text(f"demo|{linked}|public/demo|tag|main\n")
    refs_output = f"{head} refs/heads/main\n{hub} refs/heads/deploy/hub\n{head} refs/tags/{tag}^{{}}\n"
    control_link = tmp_path / "control-linked"

    def run(real_git_fetch=False):
        def runner(args, timeout, **kwargs):
            if args[0] == "gh":
                return w["runner"](args, timeout, **kwargs)
            if args[0] == "git" and "-C" in args:
                repo = Path(args[args.index("-C") + 1])
                rest = args[args.index("-C") + 2:]
                if repo in (linked, control_link) and rest[:3] == ["remote", "get-url", "origin"]:
                    return "https://github.com/owner/demo.git\n"
                if repo in (linked, control_link) and rest[:1] == ["ls-remote"]:
                    return refs_output
                if repo in (linked, control_link) and "fetch" in rest and real_git_fetch:
                    return __import__("trex_projects")._run(["git", "-C", str(repo), "fetch", "origin"], timeout,
                                                            env=kwargs.get("env"))
            return __import__("trex_projects")._run(args, timeout, **kwargs)
        return runner

    def git(*args, env=None):
        return subprocess.check_output(["git", "-C", str(linked), *args], env=env)

    status_env = os.environ.copy()
    status_env["GIT_OPTIONAL_LOCKS"] = "0"
    assert subprocess.run(["git", "-C", str(linked), "cat-file", "-e", hub], capture_output=True).returncode != 0
    assert subprocess.run(["git", "-C", str(linked), "cat-file", "-e", head], capture_output=True).returncode != 0
    before_refs = git("for-each-ref", "--format=%(refname) %(objectname)").decode()
    before_logs = {p.relative_to(Path(git("rev-parse", "--git-path", "logs").decode().strip())): p.read_bytes()
                   for p in Path(git("rev-parse", "--git-path", "logs").decode().strip()).rglob("*") if p.is_file()}
    before_status = subprocess.check_output(["git", "-C", str(linked), "status", "--porcelain"], env=status_env)
    index_path = Path(git("rev-parse", "--git-path", "index").decode().strip())
    index_before = index_path.read_bytes()
    fetch_head = Path(git("rev-parse", "--git-path", "FETCH_HEAD").decode().strip())
    assert not fetch_head.exists()
    row = by_name(w["collect"](runner=run(), now=10_000))["demo"]
    assert subprocess.run(["git", "-C", str(linked), "cat-file", "-e", hub], capture_output=True).returncode == 0
    assert subprocess.run(["git", "-C", str(linked), "cat-file", "-e", head], capture_output=True).returncode == 0
    assert row["places"][0]["ahead"] >= 2
    assert git("for-each-ref", "--format=%(refname) %(objectname)").decode() == before_refs
    assert subprocess.check_output(["git", "-C", str(linked), "status", "--porcelain"], env=status_env) == before_status
    assert index_path.read_bytes() == index_before and not fetch_head.exists()
    logs_path = Path(git("rev-parse", "--git-path", "logs").decode().strip())
    after_logs = {p.relative_to(logs_path): p.read_bytes() for p in logs_path.rglob("*") if p.is_file()}
    assert after_logs == before_logs

    # Control: ordinary fetch updates the clone's refs, proving the snapshots detect changes.
    subprocess.run(["git", "-C", str(control_local), "worktree", "add", "--detach", "-q", str(control_link), a], check=True)
    w["projects"].write_text(f"demo|{control_link}|public/demo|tag|main\n")
    before_control = subprocess.check_output(["git", "-C", str(control_link), "for-each-ref", "--format=%(refname) %(objectname)"], text=True)
    w["cache"].unlink(missing_ok=True)
    w["collect"](runner=run(real_git_fetch=True), now=10_001)
    after_control = subprocess.check_output(["git", "-C", str(control_link), "for-each-ref", "--format=%(refname) %(objectname)"], text=True)
    assert after_control != before_control


def test_slow_repo_does_not_hide_the_others(world_factory, tmp_path):
    w = world_factory(names=("slow", "fast"), places="slow|kgi-vm|demo-host\n")
    put_refs(w, "fast", (SHA_A, "refs/heads/main"))
    pidfile = tmp_path / "child.pid"
    script = tmp_path / "slow.py"
    script.write_text("import os,subprocess,sys,time\np=subprocess.Popen([sys.executable,'-c','import time; time.sleep(20)'])\nopen(sys.argv[1],'w').write(str(os.getpid())+' '+str(p.pid))\ntime.sleep(20)\n")
    class SlowRunner(FakeRunner):
        def __call__(self, args, timeout, **kwargs):
            if args and args[0] == "git" and "-C" in args and Path(args[args.index("-C") + 1]) == w["clones"]["slow"]:
                return __import__("trex_projects")._run([sys.executable, str(script), str(pidfile)], timeout)
            return super().__call__(args, timeout, **kwargs)
    runner = SlowRunner(w)
    runner.refs.update(w["runner"].refs)
    runner.origins.update(w["runner"].origins)
    start = time.monotonic()
    rows = w["collect"](runner=runner, now=10_000, deadline=time.monotonic() + 2)
    elapsed = time.monotonic() - start
    facts = by_name(rows)
    assert elapsed < 4 and facts["slow"]["head"] is None and facts["fast"]["head"] == SHA_A
    assert runner.count("ssh") == 1 and facts["slow"]["places"][0]["commit"] == SHA_A
    parent_pid, child_pid = map(int, pidfile.read_text().split())
    until = time.monotonic() + 5
    while time.monotonic() < until:
        alive = []
        for pid in (parent_pid, child_pid):
            try:
                os.kill(pid, 0)
                alive.append(pid)
            except ProcessLookupError:
                pass
        if not alive:
            break
        time.sleep(0.05)
    assert not alive


def test_place_is_asked_once(world_factory, tmp_path, monkeypatch):
    w = world_factory(places="demo|kgi-vm|demo-host\n")
    # Exercise the real CLI and PATH-resolved SSH stub. The first client is killed after SSH starts.
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    ssh = bin_dir / "ssh"
    count = tmp_path / "ssh-count"
    marker = tmp_path / "ssh-started"
    ssh_pidfile = tmp_path / "ssh.pid"
    ssh.write_text("#!/bin/sh\n" + f"echo call >> {str(count)!r}\n" + f"touch {str(marker)!r}\n" +
                   f"echo $$ > {str(ssh_pidfile)!r}\n" + "exec sleep 20\n")
    ssh.chmod(0o755)
    realpath = str(Path(sys.executable).parent) + os.pathsep + os.environ.get("PATH", "")
    monkeypatch.setenv("PATH", str(bin_dir) + os.pathsep + realpath)
    monkeypatch.setenv("K3DM_PROJECTS_LIST", str(w["projects"]))
    monkeypatch.setenv("K3DM_PROJECT_PLACES_LIST", str(w["places"]))
    monkeypatch.setenv("K3DM_WORKTREE_ROOT", str(w["ledger"].parent))
    cli_root = w["base"] / "cli-root"
    cli_bin = cli_root / "bin"
    library = cli_root / "scripts/lib"
    for directory in (cli_bin, library / "hermes", library / "webhook", cli_root / "docs/bugs"):
        directory.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(ROOT / "bin/k3dm-trex-projects", cli_bin / "k3dm-trex-projects")
    for source, destination in (("scripts/lib/trex_projects.py", library / "trex_projects.py"),
                                ("scripts/lib/trex_steps.py", library / "trex_steps.py"),
                                ("scripts/lib/trex_error_lines.py", library / "trex_error_lines.py"),
                                ("scripts/lib/trex_bugs.py", library / "trex_bugs.py"),
                                ("scripts/lib/urgent_bugs.py", library / "urgent_bugs.py"),
                                ("scripts/lib/chat_questions.py", library / "chat_questions.py"),
                                ("scripts/lib/hermes/pr_checks.py", library / "hermes/pr_checks.py"),
                                ("scripts/lib/hermes/prior_art.py", library / "hermes/prior_art.py"),
                                ("scripts/lib/hermes/embed_usage.py", library / "hermes/embed_usage.py"),
                                ("scripts/lib/hermes/__init__.py", library / "hermes/__init__.py"),
                                ("scripts/lib/webhook/redact.py", library / "webhook/redact.py")):
        shutil.copyfile(ROOT / source, destination)
    (cli_root / "docs/bugs/2026-12-01-baseline.md").write_text("**Status:** CLOSED\n**Priority:** P2\n")
    (cli_bin / "k3dm-trex-projects").chmod(0o755)
    # Stub git and gh by injecting a PATH wrapper ahead of real tools.
    wrappers = {
        "git": "#!/bin/sh\ncase \"$*\" in *'config --get core.sshCommand'*) exit 1;; *'remote get-url origin'*) echo https://github.com/owner/demo.git;; *'ls-remote --heads --tags origin'*) printf '" + SHA_A + " refs/heads/main\\n';; *) exec " + str(__import__("shutil").which("git")) + " \"$@\";; esac\n",
        "gh": "#!/bin/sh\nprintf '[{\"check_runs\":[{\"id\":1,\"name\":\"ci\",\"status\":\"completed\",\"conclusion\":\"success\"}]}]'\n",
    }
    for name, content in wrappers.items():
        path = bin_dir / name
        path.write_text(content)
        path.chmod(0o755)
    cli = cli_bin / "k3dm-trex-projects"
    env = os.environ.copy()
    process = subprocess.Popen([str(cli)], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                               start_new_session=True)
    try:
        until = time.monotonic() + 15
        while not marker.exists() and time.monotonic() < until:
            time.sleep(0.02)
        assert marker.exists()
    finally:
        if process.poll() is None:
            os.killpg(process.pid, signal.SIGKILL)
        process.wait(timeout=2)
        if ssh_pidfile.exists():
            try:
                os.kill(int(ssh_pidfile.read_text()), signal.SIGKILL)
            except ProcessLookupError:
                pass
    second = subprocess.run([str(cli)], env=env, capture_output=True, text=True, timeout=20)
    assert second.returncode == 0 and count.read_text().splitlines() == ["call"]

    # Two simultaneous real CLI invocations contend on the same lock and start one SSH call.
    w["cache"].unlink(missing_ok=True)
    w["cache"].with_name("projects.lock").unlink(missing_ok=True)
    count.unlink(missing_ok=True); marker.unlink(missing_ok=True)
    first = subprocess.Popen([str(cli)], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             start_new_session=True)
    try:
        until = time.monotonic() + 15
        while not marker.exists() and time.monotonic() < until:
            time.sleep(0.02)
        assert marker.exists()
        second = subprocess.run([str(cli)], env=env, capture_output=True, text=True, timeout=20)
        assert second.returncode == 0
    finally:
        if first.poll() is None:
            os.killpg(first.pid, signal.SIGKILL)
        first.wait(timeout=2)
        if ssh_pidfile.exists():
            try:
                os.kill(int(ssh_pidfile.read_text()), signal.SIGKILL)
            except ProcessLookupError:
                pass
    assert count.read_text().splitlines() == ["call"]


@pytest.mark.parametrize("ledger_case", ["missing", "damaged line", "null object"],
                         ids=["ledger-missing", "ledger-damaged", "ledger-null"])
def test_unreadable_ledger_marks_task_unknown(world_factory, ledger_case):
    w = world_factory()
    if ledger_case == "missing":
        w["ledger"].unlink()
    elif ledger_case == "damaged line":
        w["ledger"].write_text("not json\n", encoding="utf-8")
    else:
        w["ledger"].write_text("null\n", encoding="utf-8")
    row = by_name(run(w, offline=True))["demo"]
    assert row["task"] is None
    assert row["task_read"] == "unknown"
