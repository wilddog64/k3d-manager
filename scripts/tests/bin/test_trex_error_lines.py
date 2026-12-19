import json
import os
import threading
import time
from pathlib import Path

import test_trex_projects as projects
import test_trex_steps as step_tests
from trex_error_lines import clean_log, pick


def test_real_logs_give_the_failure():
    directory = Path(__file__).resolve().parents[3] / "docs/captures/2026-12-19-ci-failure-logs"
    cases = (
        ("bats-151392808530.log", "not ok 64", True),
        ("pytest-153968681028.log", "test_project_legacy_open_history", True),
        ("setup-153552897049.log", "E: Failed to fetch", False),
    )
    for filename, expected, recognised in cases:
        text = "\ufeff" + (directory / filename).read_text(encoding="utf-8")
        result = pick(clean_log(text))
        assert any(expected in line for line in result["lines"])
        assert result["recognised"] is recognised
        assert all("2026-12-" not in line for line in result["lines"])
        assert not (len(result["lines"]) == 1 and "Process completed with exit code" in result["lines"][0])
        if filename.startswith("bats-"):
            assert any(line.startswith("# ") and "failed" in line for line in result["lines"])
    setup = pick(clean_log("\ufeff" + (directory / cases[2][0]).read_text(encoding="utf-8")))
    assert any("E: Failed to fetch" in line for line in setup["lines"])
    assert pick(clean_log("before\nProcess completed with exit code 1\n##[error]failed"))["lines"] == ["before", "Process completed with exit code 1"]


def _secret_windows_found(value, text):
    return any(value[index:index + 7] in text for index in range(max(0, len(value) - 6)))


def _secret_value(value):
    value = value.split("Z ", 1)[1] if value.startswith("2026-12-") else value
    if len(value) > 100 and "AKIA" in value:
        value = value[value.index("AKIA"):]
    return value.split("=", 1)[1] if "=" in value else value


def _factory(tmp_path, monkeypatch):
    state = tmp_path / "state"
    home = tmp_path / "home"
    worktrees = tmp_path / "worktrees"
    for path in (state, home, worktrees):
        path.mkdir()
    monkeypatch.setenv("XDG_STATE_HOME", str(state))
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setenv("K3DM_WORKTREE_ROOT", str(worktrees))
    return projects.world_factory.__wrapped__(tmp_path, monkeypatch)


def test_secret_never_leaves_the_log(tmp_path, monkeypatch):
    values = [
        "ghp_" + "abcdefuvwxyzABCDEF" * 2,
        "hvs." + "vaultvalueabcdefghijkl",
        "xoxb-" + "abcdefghij-klmnopqrstuv",
        "AKIA" + "ABCDEFGHIJKLMNOP",
        "password=" + "valueabcdefghijklmnop",
        "-----BEGIN PRIVATE KEY-----\n" + "private-material-abcdefghijkl" + "\n-----END PRIVATE KEY-----",
        "x" * 143 + " AKIA" + "ZYXWVUTSRQPONMLK",
    ]
    forms = []
    for value in values:
        forms.extend((value, value[:7] + "\x1b[31m" + value[7:], "2026-12-17T01:43:10.1234567Z " + value))
    forms.extend(("gh\x01p_abcdefuvwxyzabcdef", "gh\u200bp_abcdefuvwxyzabcdef",
                  "gh\x9b31mp_abcdefuvwxyzabcdef",
                  "gh\x1b(Bp_abcdefuvwxyzabcdef",
                  "-----BEGIN PRI\x1b[31mVATE KEY-----\nprivate-material-abcdefghijkl"))
    for value in forms:
        text = value if value.startswith("2026-12-") else "not ok 1 " + value
        cleaned = clean_log(text)
        token = _secret_value(value)
        assert not _secret_windows_found(token, cleaned)
        result = pick(cleaned)
        encoded = json.dumps(result)
        assert not _secret_windows_found(token, encoded)
    assert pick(clean_log("not ok 1 harmless marker"))["lines"] == ["not ok 1 harmless marker"]
    assert clean_log("-----BEGIN PRIVATE KEY-----\nsecret" ).endswith("***REDACTED***")

    factory = _factory(tmp_path, monkeypatch)
    w = factory()
    projects.put_refs(w, "demo", (projects.SHA_A, "refs/heads/main"))
    w["runner"].checks[("owner/demo", projects.SHA_A)] = [{"id": 71, "name": "job-" + values[0], "status": "completed",
        "conclusion": "failure", "completed_at": "2026-12-17T01:43:10Z",
        "app": {"slug": "github-actions"}}]
    w["runner"].logs["71"] = "harmless marker\n" + "\n".join("not ok 1 " + value for value in forms)
    result = projects.run(w)
    cache_text = w["cache"].read_text()
    output_text = json.dumps(result)
    for value in forms:
        token = _secret_value(value)
        leak = next((token[index:index + 7] for index in range(max(0, len(token) - 6))
                     if token[index:index + 7] in cache_text), None)
        assert leak is None, (leak, cache_text)
        assert not _secret_windows_found(token, output_text)
    assert "harmless marker" not in cache_text


def test_limits():
    one_line = "\n".join(f"not ok {index} fail" for index in range(30))
    assert pick(one_line)["lines"] == ["not ok 0 fail", "not ok 1 fail", "not ok 2 fail",
                                        "not ok 3 fail", "not ok 4 fail", "and 25 more failures"]
    two_lines = "\n".join(f"not ok {i} fail\n# command\n# detail" for i in range(3))
    assert pick(two_lines)["lines"] == ["not ok 0 fail", "# command", "# detail", "not ok 1 fail",
                                         "# command", "and 1 more failures"]
    assert len(pick("\n".join(f"not ok {i} fail" for i in range(6)))["lines"]) == 6
    assert pick("\n".join(f"not ok {i} fail" for i in range(5)), limit=3)["lines"] == [
        "not ok 0 fail", "not ok 1 fail", "and 3 more failures"]
    assert len(pick("FAILED " + "x" * 5000)["lines"][0]) == 160
    assert pick("prefix not ok 1 fail")["recognised"] is False
    assert "not ok 2 survives" in clean_log("\x1b]open OSC without terminator\nnot ok 2 survives")
    assert pick("E   assertion 0\nE   assertion 1\nE   assertion 2\nE   assertion 3\nE   assertion 4\nE   assertion 5\nE   assertion 6")["lines"][-1] == "and 2 more failures"
    assert pick("not ok 1 fail\n# first\nplain stop\n# not included")["lines"] == ["not ok 1 fail", "# first"]
    assert "\u200f" not in clean_log("not ok\u200f 1")


def _failed_world(factory, ids=(71,)):
    w = factory(names=("demo", "other"))
    for name in w["names"]:
        projects.put_refs(w, name, (projects.SHA_A, "refs/heads/main"))
        owner_repo = f"owner/{name}"
        clone = w["clones"][name]
        w["runner"].origins[clone] = f"https://github.com/{owner_repo}.git"
        w["runner"].checks[(owner_repo, projects.SHA_A)] = [
            {"id": job_id, "name": f"job-{job_id}", "status": "completed", "conclusion": "cancelled",
             "completed_at": "2026-12-17T01:43:10Z", "app": {"slug": "github-actions"}}
            for job_id in ids]
        for job_id in ids:
            w["runner"].logs[str(job_id)] = "FAILED test_failure - assertion\n"
    return w


def test_failed_ci_log_is_fetched_once(tmp_path, monkeypatch):
    factory = _factory(tmp_path, monkeypatch)
    w = _failed_world(factory)
    projects.run(w, 10_000)
    first = sum("/logs" in " ".join(args) for args, _ in w["runner"].calls)
    projects.run(w, 10_001)
    second = sum("/logs" in " ".join(args) for args, _ in w["runner"].calls)
    assert first == 2 and second == first
    projects.run(w, 10_002)
    assert sum("/logs" in " ".join(args) for args, _ in w["runner"].calls) == 2
    assert any("--allow-escape-sequences" in args for args, _ in w["runner"].calls)
    ci_why = json.loads(w["cache"].read_text())
    assert set(ci_why["demo"]["ci_why"]["71"]) == {"time", "read", "one", "two"}
    assert ci_why["demo"]["ci_why"]["71"]["read"] == "ok"
    assert ci_why["demo"]["ci_why"]["71"]["one"]["lines"] == ["FAILED test_failure - assertion"]
    w["runner"].checks[("owner/demo", projects.SHA_A)] = [{"id": 72, "name": "job-72",
        "status": "completed", "conclusion": "timed_out", "completed_at": "2026-12-17T01:43:10Z",
        "app": {"slug": "github-actions"}}]
    w["runner"].logs["72"] = "FAILED test_new_job - timeout\n"
    w["runner"].fail_logs.add("72")
    projects.run(w, 10_301)
    refreshed_cache = json.loads(w["cache"].read_text())
    assert "71" not in refreshed_cache["demo"]["ci_why"]
    assert refreshed_cache["demo"]["ci_why"]["72"]["read"] == "unknown"
    assert sum("/logs" in " ".join(args) for args, _ in w["runner"].calls) == 3
    failed_count = sum("/logs" in " ".join(args) for args, _ in w["runner"].calls)
    cached = json.loads(w["cache"].read_text())
    cached["demo"]["ci"]["time"] = cached["demo"]["refs"]["time"] = 10_301
    w["cache"].write_text(json.dumps(cached))
    projects.run(w, 10_900)
    assert sum("/logs" in " ".join(args) for args, _ in w["runner"].calls) == failed_count
    cached = json.loads(w["cache"].read_text())
    cached["demo"]["ci"]["time"] = cached["demo"]["refs"]["time"] = 10_902
    cached["demo"]["ci_why"]["72"]["time"] = 10_301
    w["cache"].write_text(json.dumps(cached))
    projects.run(w, 10_902)
    after_retry = json.loads(w["cache"].read_text())["demo"]["ci_why"]["72"]
    assert sum("/logs" in " ".join(args) for args, _ in w["runner"].calls) == failed_count + 1, after_retry
    cached = json.loads(w["cache"].read_text())
    cached["demo"]["ci_why"].pop("72", None)
    cached["demo"]["ci"]["time"] = cached["demo"]["refs"]["time"] = 10_903
    w["cache"].write_text(json.dumps(cached))
    before = sum("/logs" in " ".join(args) for args, _ in w["runner"].calls)
    projects.run(w, 10_903)
    assert sum("/logs" in " ".join(args) for args, _ in w["runner"].calls) == before + 1
    before = sum("/logs" in " ".join(args) for args, _ in w["runner"].calls)
    projects.run(w, 10_904, offline=True)
    assert sum("/logs" in " ".join(args) for args, _ in w["runner"].calls) == before


def test_other_apps_and_bad_ids_are_not_fetched(tmp_path, monkeypatch):
    factory = _factory(tmp_path, monkeypatch)
    w = factory()
    projects.put_refs(w, "demo", (projects.SHA_A, "refs/heads/main"))
    w["runner"].checks[("owner/demo", projects.SHA_A)] = [
        {"id": 0, "name": "zero", "status": "completed", "conclusion": "failure", "app": {"slug": "github-actions"}},
        {"id": True, "name": "bool", "status": "completed", "conclusion": "failure", "app": {"slug": "github-actions"}},
        {"id": "1/../../x", "name": "unsafe", "status": "completed", "conclusion": "failure", "app": {"slug": "github-actions"}},
        {"id": 2, "name": "other-app", "status": "completed", "conclusion": "failure", "app": {"slug": "third-party"}},
        {"id": 4, "name": "same-name", "status": "completed", "conclusion": "success", "app": {"slug": "github-actions"}},
        {"id": "99", "name": "same-name", "status": "completed", "conclusion": "failure", "app": {"slug": "github-actions"}},
    ]
    w["runner"].ahead_counts[(projects.SHA_A, projects.SHA_A)] = 0
    plan = w["root"] / "docs/plans/demo.md"
    plan.parent.mkdir(parents=True)
    plan.write_text("# Demo\n**Status:** READY\n")
    w["ledger"].write_text("\n".join(json.dumps(row) for row in (
        {"event": "start", "ts": 9000, "version": "v1", "slug": "task", "project": "demo",
         "spec": "docs/plans/demo.md"},
        {"event": "land", "ts": 9001, "version": "v1", "slug": "task", "project": "demo",
         "commit": projects.SHA_A},
    )) + "\n")
    row = projects.by_name(projects.run(w))["demo"]
    assert row["ci"]["state"] == "failed"
    build = next(step for step in row["task"]["steps"] if step["step"] == "build")
    assert build["why"]["read"] == "none"
    assert not any("/logs" in " ".join(args) for args, _ in w["runner"].calls)
    for rows in (
        [{"id": "99", "name": "same", "status": "completed", "conclusion": "failure", "app": {"slug": "github-actions"}},
         {"id": 9, "name": "same", "status": "completed", "conclusion": "success", "app": {"slug": "github-actions"}}],
        [{"id": 9, "name": "same", "status": "completed", "conclusion": "success", "app": {"slug": "github-actions"}},
         {"id": "99", "name": "same", "status": "completed", "conclusion": "failure", "app": {"slug": "github-actions"}}],
    ):
        world = factory()
        projects.put_refs(world, "demo", (projects.SHA_A, "refs/heads/main"))
        world["runner"].checks[("owner/demo", projects.SHA_A)] = rows
        assert projects.by_name(projects.run(world))["demo"]["ci"]["state"] == "passed"


def test_slow_log_does_not_hold_the_others(tmp_path, monkeypatch):
    factory = _factory(tmp_path, monkeypatch)
    w = _failed_world(factory)
    projects.run(w, 10_000)
    cached = json.loads(w["cache"].read_text())
    cached["demo"].pop("ci_why", None)
    w["cache"].write_text(json.dumps(cached))
    gate = threading.Event()
    original = w["runner"].__call__

    waited = []

    def blocked(_runner, args, timeout, **kwargs):
        if "/logs" in " ".join(args):
            waited.append(args[-1])
            gate.wait(5)
            return "FAILED slow\n"
        return original(args, timeout, **kwargs)

    monkeypatch.setattr(type(w["runner"]), "__call__", blocked)
    plan = w["root"] / "docs/plans/demo.md"
    plan.parent.mkdir(parents=True)
    plan.write_text("# Demo\n**Status:** READY\n**Intent approved:** operator, 2026-12-01\n")
    w["ledger"].write_text("\n".join(json.dumps(row) for row in (
        {"event": "start", "ts": 9000, "version": "v1", "slug": "task", "project": "demo",
         "spec": "docs/plans/demo.md"},
        {"event": "land", "ts": 9001, "version": "v1", "slug": "task", "project": "demo",
             "commit": projects.SHA_A},
    )) + "\n")
    w["runner"].ahead_counts[(projects.SHA_A, projects.SHA_A)] = 0
    started = time.monotonic()
    try:
        rows = projects.run(w, 10_000, deadline=time.monotonic() + 1)
    finally:
        gate.set()
    assert time.monotonic() - started < 3
    assert waited
    assert len(rows) == 2
    demo = projects.by_name(rows)["demo"]
    assert projects.by_name(rows)["other"]["head"] == projects.SHA_A
    assert projects.by_name(rows)["other"]["ci"]["state"] == "failed"
    assert demo["head"] == projects.SHA_A and demo["ci"]["state"] == "failed", demo
    build = next(row for row in demo["task"]["steps"] if row["step"] == "build")
    assert build["state"] == "failed" and build["why"]["read"] == "unknown", build


def _step_result(root, rows, worktrees=None, ci=None, head=None):
    return step_tests.trex_steps.collect(rows, "demo", root, head or step_tests.SHA,
        ci or {"state": "passed"}, None, True, {"state": "ready", "checks": []},
        lambda base, candidate: "yes", 100, worktree_root=worktrees)


def _landing_world(tmp_path, reason="tests", validation=None):
    root = tmp_path / "repo"
    step_tests.make_plan(root)
    worktrees = tmp_path / "worktrees"
    run = worktrees / "v1" / "task-luna.run"
    run.mkdir(parents=True)
    validation = validation if validation is not None else str(run / "validation.log")
    rows = [step_tests.event("start", 1, spec="docs/plans/task.md"),
            step_tests.event("land_refused", 2, reason=reason, validation=validation)]
    return root, worktrees, run, rows


def _why(task, step):
    return next(row["why"] for row in task["steps"] if row["step"] == step)


def test_refused_landing_reads_only_its_own_run_folder(tmp_path):
    root, worktrees, run, rows = _landing_world(tmp_path)
    (run / "validation.log").write_text("not ok 1 local failure\n# failed command\n", encoding="utf-8")
    result = _step_result(root, rows, worktrees)
    assert _why(result, "code")["read"] == "ok"
    assert any("not ok 1 local failure" in line for line in _why(result, "code")["lines"])

    canary = "not ok 9 CANARY"
    outside = tmp_path / "outside.log"
    outside.write_text(canary, encoding="utf-8")
    for name in ("outside", "dotdot", "subfolder"):
        case_root, case_worktrees, case_run, case_rows = _landing_world(tmp_path / name)
        target = {"outside": outside, "dotdot": case_run.parent / "outside.log",
                  "subfolder": case_run / "sub" / "validation.log"}[name]
        target.parent.mkdir(exist_ok=True)
        target.write_text(canary, encoding="utf-8")
        case_rows[-1]["validation"] = {"outside": str(outside), "dotdot": f"{case_run}/../outside.log",
                                       "subfolder": f"{case_run}/sub/validation.log"}[name]
        value = _step_result(case_root, case_rows, case_worktrees)
        assert Path(case_rows[-1]["validation"]).read_text(encoding="utf-8") == canary
        assert canary not in json.dumps(value)
        assert _why(value, "code")["read"] == "unknown"

    outside_dir = tmp_path / "outside-dir"
    outside_dir.mkdir()
    (outside_dir / "validation.log").write_text(canary, encoding="utf-8")
    for label, setup in (
        ("file-link", lambda folder: (folder / "validation.log").symlink_to(outside)),
        ("run-link", lambda folder: None),
        ("version-link", lambda folder: None),
        ("folder", lambda folder: (folder / "validation.log").mkdir()),
    ):
        base = tmp_path / label
        root2, worktrees2, run2, rows2 = _landing_world(base)
        if label == "run-link":
            run2.rmdir()
            run2.symlink_to(outside_dir, target_is_directory=True)
        elif label == "version-link":
            run2.rmdir(); run2.parent.rmdir()
            (base / "outside-version").mkdir(parents=True)
            (base / "outside-version" / "task-luna.run").mkdir()
            ((base / "outside-version" / "task-luna.run" / "validation.log")).write_text(canary)
            run2.parent.symlink_to(base / "outside-version", target_is_directory=True)
        else:
            setup(run2)
        value = _step_result(root2, rows2, worktrees2)
        assert canary not in json.dumps(value)
        assert _why(value, "code")["read"] == "unknown"

    fifo_root, fifo_worktrees, fifo_run, fifo_rows = _landing_world(tmp_path / "fifo")
    os.mkfifo(fifo_run / "validation.log")
    outcome = []
    thread = threading.Thread(target=lambda: outcome.append(_step_result(fifo_root, fifo_rows, fifo_worktrees)), daemon=True)
    thread.start(); thread.join(2)
    assert not thread.is_alive()
    assert _why(outcome[0], "code")["read"] == "unknown"

    large_root, large_worktrees, large_run, large_rows = _landing_world(tmp_path / "large")
    with (large_run / "validation.log").open("wb") as stream:
        stream.truncate(5 * 1024 * 1024 + 1)
    large_result = _step_result(large_root, large_rows, large_worktrees)
    assert _why(large_result, "code")["read"] == "unknown"

    for field, value in (("version", "../escape"), ("version", "v/1"), ("slug", ".."), ("slug", "a/b")):
        base = tmp_path / (field + value.replace("/", "_").replace(".", "dot"))
        root3, worktrees3, _, rows3 = _landing_world(base)
        for row in rows3:
            row[field] = value
        folder3 = os.path.join(worktrees3, rows3[0]["version"], rows3[0]["slug"] + ".run")
        os.makedirs(folder3, exist_ok=True)
        rows3[-1]["validation"] = folder3 + "/validation.log"
        Path(rows3[-1]["validation"]).write_text(canary, encoding="utf-8")
        result3 = _step_result(root3, rows3, worktrees3)
        assert canary not in json.dumps(result3)
        assert _why(result3, "code")["read"] == "unknown"

    fixed = {
        "scope": "It changed files that are not in its plan.",
        "rebase": "It no longer fits on the branch.",
        "target_diverged": "The branch changed meanwhile.",
        "target_rewritten": "The branch changed meanwhile.",
        "target_moved_during_land": "The branch changed meanwhile.",
        "hidden_text": "It holds hidden characters.",
    }
    for reason, sentence in fixed.items():
        base = tmp_path / ("fixed-" + reason)
        root4, worktrees4, _, rows4 = _landing_world(base, reason)
        value = _step_result(root4, rows4, worktrees4)
        why = _why(value, "code")
        assert why["text"] == sentence and why["read"] == "none"
    for reason in (None, 12, "surprise"):
        base = tmp_path / ("unknown-" + str(reason))
        root5, worktrees5, _, rows5 = _landing_world(base, reason)
        value = _step_result(root5, rows5, worktrees5)
        assert _why(value, "code")["text"] == "No details recorded."

    token = "ghp_" + "secretvalueabcdefghijkl"
    (run / "validation.log").write_text("not ok 1 " + token + "\n", encoding="utf-8")
    serialized = json.dumps(_step_result(root, rows, worktrees))
    assert token not in serialized

    worker = _step_result(root, [step_tests.event("start", 1, spec="docs/plans/task.md"),
                                 step_tests.event("agent_exit", 2, exit=4)])
    assert _why(worker, "code")["text"] == "The worker stopped with code 4."
    none_case = _step_result(root, [step_tests.event("start", 1, spec="docs/plans/task.md"),
                                    step_tests.event("land_refused", 2, reason="other")])
    assert _why(none_case, "code")["read"] == "none"

    brief = root / "docs/reviews/brief.md"
    brief.parent.mkdir(parents=True, exist_ok=True)
    brief.write_text("docs/plans/task.md", encoding="utf-8")
    review = _step_result(root, [step_tests.event("start", 1, slug="review-x", role="review", spec="docs/reviews/brief.md"),
                                 step_tests.event("agent_exit", 2, slug="review-x", role="review", exit=4)])
    assert _why(review, "review")["text"] == "The review stopped with code 4."


def test_only_failed_steps_have_why(tmp_path):
    root = tmp_path / "repo"
    step_tests.make_plan(root, "**Status:** READY\n**Intent approved:** operator, 2026-12-19\n")
    base = [step_tests.event("start", 1, spec="docs/plans/task.md")]
    nonfailed = [
        _step_result(root, [step_tests.event("start", 1, slug="task-luna", spec="docs/plans/task.md")]),
        _step_result(root, base),
        _step_result(root, [*base, step_tests.event("codex_exit", 2, exit=0)]),
        _step_result(root, [*base, step_tests.event("land", 2, commit=step_tests.SHA)], ci={"state": "running"}),
        _step_result(root, [*base, step_tests.event("land", 2, commit=step_tests.SHA)], head="bad"),
    ]
    for task in nonfailed:
        assert all(("why" in row) == (row["state"] == "failed") for row in task["steps"])
    failed = _step_result(root, [*base, step_tests.event("codex_exit", 2, exit=4)])
    code = next(row for row in failed["steps"] if row["step"] == "code")
    assert code == {"state": "failed", "detail": "worker stopped, code 4", "since_ts": 2,
                    "step": "code", "why": code["why"]}
    without_why = dict(code)
    without_why.pop("why")
    assert without_why == {"state": "failed", "detail": "worker stopped, code 4", "since_ts": 2, "step": "code"}
