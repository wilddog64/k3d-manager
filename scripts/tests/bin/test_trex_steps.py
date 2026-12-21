"""Offline contract checks for the eight per-repository task steps."""
import json
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts/lib"))
sys.path.insert(0, str(ROOT / "scripts/tests/bin"))

import trex_steps

SHA = "a" * 40


def make_plan(tmp_path, content="**Status:** READY\n**Intent approved:** operator, 2026-12-19\n"):
    path = tmp_path / "docs/plans/task.md"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("# Example task\n" + content, encoding="utf-8")
    return path


def event(name, ts, **kw):
    return {"event": name, "ts": ts, "version": "v1", "slug": "task-luna",
            "project": "demo", **kw}


def collect(events, root, **kw):
    options = {"project": "demo", "head": SHA, "ci": {"state": "passed"}, "place": None,
               "places_ok": True, "promote": {"state": "ready", "checks": []},
               "contains": lambda a, b: "yes", "now": 100, **kw}
    return trex_steps.collect(events, options["project"], root, options["head"], options["ci"],
                              options["place"], options["places_ok"], options["promote"],
                              options["contains"], options["now"])


def states(task):
    return [row["state"] for row in task["steps"]]


@pytest.mark.parametrize("stage,expected,current", [
    ("review started", ["done", "running", "pending", "pending", "pending", "pending", "pending", "pending"], "review"),
    ("review finished", ["done", "done", "pending", "pending", "pending", "pending", "pending", "pending"], "approve"),
    ("plan approved", ["done", "done", "done", "pending", "pending", "pending", "pending", "pending"], "code"),
    ("build started", ["done", "done", "done", "running", "pending", "pending", "pending", "pending"], "code"),
    ("worker exited zero", ["done", "done", "done", "running", "pending", "pending", "pending", "pending"], "code"),
    ("landed with CI running", ["done", "done", "done", "done", "running", "waiting", "pending", "pending"], "build"),
    ("CI green", ["done", "done", "done", "done", "done", "waiting", "pending", "pending"], "promote"),
    ("promoted on demo host", ["done", "done", "done", "done", "done", "done", "done", "unknown"], None),
    ("live mark", ["done", "done", "done", "done", "done", "done", "done", "done"], None),
], ids=["review-start", "review-finished", "approved", "build-start", "exit-zero", "land-ci-running", "ci-green", "promoted", "live"])
def test_full_path_of_one_task(tmp_path, stage, expected, current):
    spec = "docs/plans/task.md"
    make_plan(tmp_path, "**Status:** READY\n" +
              ("**Intent approved:** operator, 2026-12-19\n" if stage in ("plan approved", "build started", "worker exited zero", "landed with CI running", "CI green", "promoted on demo host", "live mark") else ""))
    brief = tmp_path / "docs/reviews/brief.md"
    brief.parent.mkdir(parents=True, exist_ok=True)
    brief.write_text(spec, encoding="utf-8")
    rows = [event("start", 1, slug="review-luna", role="review", spec="docs/reviews/brief.md"),
            event("agent_exit", 2, slug="review-luna", role="review", exit=0),
            event("start", 3, spec=spec), event("codex_exit", 4, exit=0), event("land", 5, commit=SHA),
            event("state_mark", 6, state="deployed", sha=SHA), event("state_mark", 7, state="live_verified", sha=SHA)]
    end = {"review started": 1, "review finished": 2, "plan approved": 2, "build started": 3,
           "worker exited zero": 4, "landed with CI running": 5, "CI green": 5,
           "promoted on demo host": 6, "live mark": 7}[stage]
    active = rows[:end]
    if stage in ("landed with CI running", "CI green", "promoted on demo host", "live mark"):
        place_commit = SHA if stage in ("promoted on demo host", "live mark") else "b" * 40
        ci_state = "running" if stage == "landed with CI running" else "passed"
        result = collect(active, tmp_path, place={"kind": "demo-host", "commit": place_commit},
                         ci={"state": ci_state}, promote={"state": "ready", "checks": []},
                         contains=lambda base, candidate: "no" if base == "b" * 40 else "yes")
    else:
        result = collect(active, tmp_path, place={"kind": "demo-host", "commit": "b" * 40})
    assert states(result) == expected
    assert result["current"] == current
    assert result["steps"][0]["detail"] == "spec found"
    if stage == "review started":
        assert result["steps"][1]["detail"] == "review running"
        assert result["steps"][1]["since_ts"] == 1
    if stage in ("review finished", "plan approved", "build started", "worker exited zero", "landed with CI running", "CI green", "promoted on demo host", "live mark"):
        assert result["steps"][1]["detail"] == "1 reviews finished"
        assert result["steps"][1]["since_ts"] == 2
    if stage == "worker exited zero":
        assert result["steps"][3]["detail"] == "finished, being checked"
        assert result["steps"][3]["since_ts"] == 4
    if stage == "landed with CI running":
        assert result["steps"][5]["since_ts"] == 5
    if stage == "promoted on demo host":
        assert result["steps"][6]["since_ts"] == 6
        assert result["steps"][7]["detail"] == "not recorded"
    if stage == "live mark":
        assert result["steps"][7]["since_ts"] == 7


@pytest.mark.parametrize("case,text,expected", [
    ("first plan wins", "docs/plans/task.md docs/plans/other.md", "Example task"),
    ("review filename skipped", "docs/plans/review-first.md docs/plans/task.md", "Example task"),
    ("missing path skipped", "docs/plans/missing.md docs/plans/task.md", "Example task"),
    ("brief beats parent", "docs/plans/task.md", "Example task"),
    ("missing brief parent", "no plan", "Example task"),
    ("parent build later", "no plan", "Example task"),
    ("parent picks newest moved build", "no plan", "Newer plan"),
    ("review older than 30 days", "docs/plans/task.md", None),
    ("period after plan", "docs/plans/task.md. next", "Example task"),
    ("nested path rejected", "other/docs/plans/x.md", None),
    ("backup path rejected", "docs/plans/x.md.bak", None),
    ("both builds and review lack plan", "no plan", "build"),
    ("older running newer done", "docs/plans/task.md", "running"),
    ("failed then good", "docs/plans/task.md", "done"),
    ("good then failed", "docs/plans/task.md", "failed"),
    ("exit then resumed", "docs/plans/task.md", "running"),
    ("exit missing", "docs/plans/task.md", "failed"),
    ("timestamp text", "docs/plans/task.md", "Example task"),
    ("timestamp bool", "docs/plans/task.md", "Example task"),
    ("timestamp null", "docs/plans/task.md", "Example task"),
    ("timestamp missing", "docs/plans/task.md", "Example task"),
], ids=["first-match", "skip-review-file", "skip-missing", "brief-parent", "missing-brief-parent",
        "parent-later-build", "newest-parent-build", "older-than-30d", "period", "nested-prefix", "backup-suffix", "no-plan", "running-over-done",
        "failed-good", "good-failed", "resume", "missing-exit", "ts-text", "ts-true", "ts-null", "ts-missing"])
def test_review_finds_its_plan(tmp_path, case, text, expected):
    make_plan(tmp_path)
    (tmp_path / "docs/plans/review-first.md").write_text("# Review", encoding="utf-8")
    brief_name = "docs/reviews/missing.md" if case == "missing brief parent" else "docs/reviews/brief.md"
    brief = tmp_path / brief_name
    brief.parent.mkdir(parents=True, exist_ok=True)
    if case != "missing brief parent":
        brief.write_text(text, encoding="utf-8")
    rows = [event("start", 1, slug="review-1", role="review", spec=brief_name, parent="build")]
    if case == "missing brief parent":
        rows.insert(0, event("start", 0, slug="build", spec="docs/plans/task.md"))
    if case == "parent build later":
        rows.append(event("start", 2, slug="build", spec="docs/plans/task.md"))
    elif case == "brief beats parent":
        parent = tmp_path / "docs/plans/parent.md"
        parent.write_text("# Parent plan\n**Status:** READY", encoding="utf-8")
        rows.insert(0, event("start", 0, slug="build", spec="docs/plans/parent.md"))
    elif case == "parent picks newest moved build":
        newer = tmp_path / "docs/plans/newer.md"
        newer.write_text("# Newer plan\n**Status:** READY", encoding="utf-8")
        rows.extend([event("start", 20, slug="build", version="v2", spec="docs/plans/newer.md"),
                     event("start", 10, slug="build", version="v1", spec="docs/plans/task.md")])
    elif case == "both builds and review lack plan":
        rows.append(event("start", 2, slug="build", role="build"))
    elif case == "review older than 30 days":
        rows[0]["ts"] = 100 - 30 * 86400 - 1
    elif case == "older running newer done":
        rows.extend([event("start", 2, slug="review-2", role="review", spec="docs/reviews/brief.md"),
                     event("agent_exit", 3, slug="review-2", role="review", exit=0)])
    elif case == "failed then good":
        rows.extend([event("agent_exit", 2, slug="review-1", role="review", exit=1),
                     event("start", 3, slug="review-2", role="review", spec="docs/reviews/brief.md"),
                     event("agent_exit", 4, slug="review-2", role="review", exit=0)])
    elif case == "good then failed":
        rows.extend([event("agent_exit", 2, slug="review-1", role="review", exit=0),
                     event("start", 3, slug="review-2", role="review", spec="docs/reviews/brief.md"),
                     event("agent_exit", 4, slug="review-2", role="review", exit=1)])
    elif case == "exit then resumed":
        rows.extend([event("agent_exit", 2, slug="review-1", role="review", exit=0),
                     event("resume", 3, slug="review-1", role="review")])
    elif case == "exit missing":
        rows.append(event("agent_exit", 2, slug="review-1", role="review"))
    elif case.startswith("timestamp"):
        if case == "timestamp text":
            rows[0]["ts"] = "1"
        elif case == "timestamp bool":
            rows[0]["ts"] = True
        elif case == "timestamp null":
            rows[0]["ts"] = None
        else:
            rows[0].pop("ts")
    result = collect(rows, tmp_path, now=100)
    if expected is None:
        assert result is None
    elif expected in ("running", "done", "failed"):
        assert result["steps"][1]["state"] == expected
        if expected == "failed" and case == "exit missing":
            assert result["steps"][1]["detail"] == "review stopped, code ?"
    elif expected == "build":
        assert result["slug"] == "build" and result["steps"][1]["state"] == "unknown"
    else:
        assert result["title"] == expected


@pytest.mark.parametrize("case,body,started,review,expected,needs_operator", [
    ("approved", "**Intent approved:** operator, 2026-12-19\n", False, False, "done", False),
    ("pending", "**Intent approved:** pending\n", False, False, "pending", False),
    ("no", "**Intent approved:** no\n", False, False, "pending", False),
    ("approved without date", "**Intent approved:** operator\n", False, False, "pending", False),
    ("Approval ignored", "**Approval:** operator, 2026-12-19\n", False, False, "pending", False),
    ("started without line", "", True, False, "unknown", False),
    ("started operator decision", "**Waiting on:** operator decision\n", True, False, "unknown", False),
    ("finished review", "", False, True, "pending", False),
    ("operator decision without build", "**Waiting on:** operator decision\n", False, False, "waiting", True),
    ("dispatch", "**Waiting on:** dispatch\n", False, False, "pending", False),
    ("table phrase only", "## Notes\n| **Waiting on:** operator decision |\n", False, False, "pending", False),
    ("approval after section", "## Details\n**Status:** READY\n**Intent approved:** operator, 2026-12-19\n", False, False, "pending", False),
    ("status after section", "## Details\n**Status:** READY\n", False, False, "pending", False),
], ids=["approved", "pending", "no", "no-date", "approval-header", "started-no-line",
        "started-waiting-line", "finished-review", "operator-waiting", "dispatch", "table-phrase", "approval-after-section", "status-after-section"])
def test_approve_states(tmp_path, case, body, started, review, expected, needs_operator):
    make_plan(tmp_path, body)
    rows = []
    if review:
        brief = tmp_path / "docs/reviews/brief.md"
        brief.parent.mkdir(parents=True, exist_ok=True)
        brief.write_text("docs/plans/task.md", encoding="utf-8")
        rows.extend([event("start", 1, slug="review-1", role="review", spec="docs/reviews/brief.md"),
                     event("agent_exit", 2, slug="review-1", role="review", exit=0)])
    if started:
        rows.append(event("start", 3, spec="docs/plans/task.md"))
    elif not review:
        brief = tmp_path / "docs/reviews/brief.md"
        brief.parent.mkdir(parents=True, exist_ok=True)
        brief.write_text("docs/plans/task.md", encoding="utf-8")
        rows.append(event("start", 3, slug="review-1", role="review", spec="docs/reviews/brief.md"))
    result = collect(rows, tmp_path)
    assert result["steps"][2]["state"] == expected
    if case == "started without line":
        assert result["steps"][2]["detail"] == "no record"
        assert result["steps"][2]["since_ts"] is None
    if case in ("approval after section", "status after section"):
        assert result["steps"][0]["state"] == "unknown"
    assert result["needs_operator"] is needs_operator


@pytest.mark.parametrize("case", ["missing", "no Status", "over 1 MiB", "not UTF-8", "link outside root", "spec with ..", "absolute spec"],
                         ids=["missing", "no-status", "over-1mib", "not-utf8", "outside-link", "dotdot", "absolute"])
def test_unreadable_is_unknown(tmp_path, case):
    path = tmp_path / "docs/plans/task.md"
    path.parent.mkdir(parents=True, exist_ok=True)
    spec = "docs/plans/task.md"
    if case == "no Status":
        path.write_text("# Title only", encoding="utf-8")
    elif case == "over 1 MiB":
        path.write_text("**Status:** READY\n" + "x" * (1024 * 1024), encoding="utf-8")
    elif case == "not UTF-8":
        path.write_bytes(b"\xff")
    elif case == "link outside root":
        outside = tmp_path.parent / "outside-plan.md"
        outside.write_text("**Status:** READY", encoding="utf-8")
        path.symlink_to(outside)
    elif case == "spec with ..":
        spec = "docs/plans/../outside.md"
    elif case == "absolute spec":
        spec = str(path)
    result = collect([event("start", 1, spec=spec)], tmp_path)
    assert result["steps"][0]["state"] == "unknown"


@pytest.mark.parametrize("case,head,landed,head_relation,place_relation,ci_state,promote_state,places_ok,expected_build,expected_promote,detail", [
    ("contains yes", SHA, SHA, "yes", "yes", "passed", "ready", True, "done", "done", None),
    ("contains no", SHA, SHA, "no", "no", "passed", "ready", True, "unknown", "unknown", None),
    ("contains unknown", SHA, SHA, "unknown", "unknown", "passed", "ready", True, "unknown", "unknown", None),
    ("land commit null", SHA, None, "yes", "no", "passed", "ready", True, "unknown", "unknown", None),
    ("head null", None, SHA, "yes", "no", "passed", "ready", True, "unknown", "unknown", None),
    ("CI passed", SHA, SHA, "yes", "yes", "passed", "ready", True, "done", "done", None),
    ("CI running", SHA, SHA, "yes", "yes", "running", "ready", True, "running", "done", None),
    ("CI failed", SHA, SHA, "yes", "yes", "failed", "ready", True, "failed", "done", None),
    ("CI none", SHA, SHA, "yes", "yes", "none", "ready", True, "not_used", "done", None),
    ("CI unknown", SHA, SHA, "yes", "yes", "unknown", "ready", True, "unknown", "done", None),
    ("promote ready", SHA, SHA, "yes", "no", "passed", "ready", True, "done", "waiting", None),
    ("promote not ready", SHA, SHA, "yes", "no", "passed", "not_ready", True, "done", "pending", "first failed check"),
    ("promote unknown", SHA, SHA, "yes", "no", "passed", "unknown", True, "done", "unknown", None),
    ("invalid places", SHA, SHA, "yes", "no", "passed", "ready", False, "done", "unknown", None),
    ("place commit null", SHA, SHA, "yes", "unknown", "passed", "ready", True, "done", "unknown", None),
])
def test_build_and_promote_need_the_commit(tmp_path, case, head, landed, head_relation, place_relation,
                                           ci_state, promote_state, places_ok, expected_build, expected_promote, detail):
    make_plan(tmp_path)
    rows = [event("start", 1, spec="docs/plans/task.md"), event("land", 2, commit=landed)]
    place_commit = None if case == "place commit null" else "b" * 40
    place = {"kind": "hub-ref", "commit": place_commit}
    def contains(base, candidate):
        return place_relation if base == place_commit else head_relation
    result = collect(rows, tmp_path, head=head, ci={"state": ci_state}, place=place, places_ok=places_ok,
                     promote={"state": promote_state, "checks": [{"result": "fail", "detail": detail or "first failed check"}]},
                     contains=contains)
    assert result["steps"][4]["state"] == expected_build
    assert result["steps"][5]["state"] == expected_promote
    if detail:
        assert result["steps"][5]["detail"] == detail


@pytest.mark.parametrize("case,expected_deploy,deploy_detail,deploy_since,expected_live,live_since", [
    ("hub no mark", "unknown", "ArgoCD cannot be read from here", None, "unknown", None),
    ("deployed mark", "done", None, 3, "unknown", None),
    ("live mark", "unknown", "ArgoCD cannot be read from here", None, "done", 3),
    ("demo host", "done", None, None, "unknown", None),
    ("no place", "not_used", None, None, "unknown", None),
    ("other slug mark", "unknown", "ArgoCD cannot be read from here", None, "unknown", None),
    ("other version mark", "unknown", "ArgoCD cannot be read from here", None, "unknown", None),
    ("marks without land", "pending", None, None, "pending", None),
    ("mark before rework land", "pending", None, None, "pending", None),
], ids=["hub-no-mark", "deployed-mark", "live-mark", "demo-host", "no-place", "other-slug",
        "other-version", "no-land", "mark-before-rework"])
def test_deploy_and_live_need_a_record(tmp_path, case, expected_deploy, deploy_detail, deploy_since, expected_live, live_since):
    make_plan(tmp_path)
    kind = "demo-host" if case == "demo host" else "hub-ref"
    place_commit = "b" * 40 if case == "mark before rework land" else SHA
    place = None if case == "no place" else {"kind": kind, "commit": place_commit}
    rows = [event("start", 1, spec="docs/plans/task.md")]
    if case != "marks without land":
        rows.append(event("land", 2, commit=SHA))
    if case in ("deployed mark", "live mark", "other slug mark", "other version mark"):
        state = "deployed" if case == "deployed mark" else "live_verified"
        mark = event("state_mark", 3, state=state, sha=SHA)
        if case == "other slug mark":
            mark["slug"] = "another-task"
        if case == "other version mark":
            mark["version"] = "v2"
        rows.append(mark)
    elif case == "marks without land":
        rows.extend([event("state_mark", 2, state="deployed", sha=SHA),
                     event("state_mark", 3, state="live_verified", sha=SHA)])
    elif case == "mark before rework land":
        rows.extend([event("state_mark", 3, state="deployed", sha=SHA),
                     event("state_mark", 4, state="live_verified", sha=SHA),
                     event("resume", 5), event("land", 6, commit=SHA)])
    result = collect(rows, tmp_path, place=place, promote={"state": "ready", "checks": []},
                     contains=lambda base, candidate: "yes" if base == SHA else "no")
    deploy, live = result["steps"][6], result["steps"][7]
    assert (deploy["state"], deploy["detail"], deploy["since_ts"]) == (expected_deploy, deploy_detail, deploy_since)
    assert (live["state"], live["since_ts"]) == (expected_live, live_since)


def test_tasks_stay_in_their_project(tmp_path):
    make_plan(tmp_path)
    rows = [event("start", 1, project="one", slug="one-task", spec="docs/plans/task.md"),
            event("start", 2, project="two", slug="two-task", spec="docs/plans/task.md")]
    one = trex_steps.collect(rows, "one", tmp_path, SHA, {"state": "passed"}, None, True,
                             {"state": "ready", "checks": []}, lambda a, b: "yes", 100)
    two = trex_steps.collect(rows, "two", tmp_path, SHA, {"state": "passed"}, None, True,
                             {"state": "ready", "checks": []}, lambda a, b: "yes", 100)
    three = trex_steps.collect(rows, "three", tmp_path, SHA, {"state": "passed"}, None, True,
                               {"state": "ready", "checks": []}, lambda a, b: "yes", 100)
    assert one["slug"] == "one-task"
    assert two["slug"] == "two-task"
    assert three is None


@pytest.mark.parametrize("case,expected_slug", [
    ("newest", "new"),
    ("waiting beats build", "waiting-review"),
    ("ready landed beats running", "landed"),
    ("at place falls back", "newer-running"),
    ("only newest landed tried", "newer-running"),
    ("abandoned with old review", None),
    ("plan only", None),
    ("future timestamp", None),
    ("all timestamps invalid", "task-luna"),
    ("start after land", "task-luna"),
    ("same moved timestamp slug tie", "zeta"),
], ids=["newest", "waiting", "ready-landed", "already-at-place", "one-landed-candidate",
        "abandoned-old-review", "plan-only", "future", "invalid-ts", "rework", "slug-tie"])
def test_which_task_is_shown(tmp_path, case, expected_slug):
    make_plan(tmp_path)
    rows = []
    kwargs = {}
    if case == "newest":
        rows = [event("start", 1, slug="old", spec="docs/plans/task.md"),
                event("start", 2, slug="new", spec="docs/plans/task.md")]
    elif case == "waiting beats build":
        waiting = tmp_path / "docs/plans/waiting.md"
        waiting.write_text("# Waiting\n**Waiting on:** operator decision\n", encoding="utf-8")
        brief = tmp_path / "docs/reviews/brief.md"
        brief.parent.mkdir(parents=True, exist_ok=True)
        brief.write_text("docs/plans/waiting.md", encoding="utf-8")
        rows = [event("start", 1, slug="waiting-review", role="review", spec="docs/reviews/brief.md"),
                event("start", 2, slug="new-build", spec="docs/plans/task.md")]
    elif case in ("ready landed beats running", "at place falls back"):
        rows = [event("start", 1, slug="landed", spec="docs/plans/task.md"),
                event("land", 2, slug="landed", commit=SHA),
                event("start", 3, slug="newer-running", spec="docs/plans/task.md")]
        kwargs = {"head": SHA, "place": {"kind": "hub-ref", "commit": SHA if case == "at place falls back" else "b" * 40},
                  "promote": {"state": "ready", "checks": []},
                  "contains": lambda base, candidate: "yes" if base == SHA else "no"}
    elif case == "only newest landed tried":
        rows = [event("start", 1, slug="old-land", spec="docs/plans/task.md"),
                event("land", 2, slug="old-land", commit=SHA),
                event("start", 10, slug="new-land", version="v2", spec="docs/plans/task.md"),
                event("land", 20, slug="new-land", version="v2", commit="b" * 40),
                event("start", 30, slug="newer-running", version="v3", spec="docs/plans/task.md")]
        kwargs = {"head": SHA, "place": {"kind": "hub-ref", "commit": "b" * 40},
                  "promote": {"state": "ready", "checks": []},
                  "contains": lambda base, candidate: "yes" if base == "b" * 40 else "no"}
    elif case == "abandoned with old review":
        brief = tmp_path / "docs/reviews/brief.md"
        brief.parent.mkdir(parents=True, exist_ok=True)
        brief.write_text("docs/plans/task.md", encoding="utf-8")
        rows = [event("start", 1, slug="old-review", role="review", spec="docs/reviews/brief.md"),
                event("agent_exit", 2, slug="old-review", role="review", exit=0),
                event("start", 3, slug="abandoned-build", spec="docs/plans/task.md"),
                event("abandon", 4, slug="abandoned-build")]
    elif case == "plan only":
        rows = []
    elif case == "future timestamp":
        rows = [event( "start", 101, spec="docs/plans/task.md")]
    elif case == "all timestamps invalid":
        start = event("start", "invalid", spec="docs/plans/task.md")
        rows = [start]
    elif case == "start after land":
        rows = [event("start", 1, spec="docs/plans/task.md"), event("land", 2, commit=SHA),
                event("start", 3, spec="docs/plans/task.md")]
    else:
        rows = [event("start", 5, slug="alpha", spec="docs/plans/task.md"),
                event("start", 5, slug="zeta", spec="docs/plans/task.md")]
    result = collect(rows, tmp_path, **kwargs)
    assert (result["slug"] if result else None) == expected_slug
    if case == "all timestamps invalid":
        assert result["moved_ts"] is None
    if case == "start after land":
        assert result["steps"][3]["state"] == "running"


def _project_world(tmp_path, monkeypatch, names=("demo",), places=""):
    sys.path.insert(0, str(ROOT / "scripts/tests/bin"))
    import test_trex_projects as project_tests
    home, state = tmp_path / "home", tmp_path / "state"
    home.mkdir(exist_ok=True)
    state.mkdir(exist_ok=True)
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setenv("XDG_STATE_HOME", str(state))
    maker = project_tests.world_factory.__wrapped__(tmp_path, monkeypatch)
    return maker(names=names, places=places)


def _b1_projection(row):
    value = {key: item for key, item in row.items() if key not in ("task", "task_read")}
    value["promote"] = dict(value["promote"])
    value["promote"]["checks"] = [item for item in value["promote"]["checks"] if item["name"] != "dispatches"]
    return value


@pytest.mark.parametrize("case", ["ledger comparison", "offline", "missing clone commit", "50 landed tasks"],
                         ids=["b1-unchanged-no-new-network", "offline-has-steps", "missing-commit-unknown", "rev-list-bounded"])
def test_other_facts_unchanged_and_no_network(tmp_path, monkeypatch, case):
    import test_trex_projects as project_tests
    from test_trex_projects import SHA_A, SHA_B, SHA_C

    world = _project_world(tmp_path, monkeypatch, places="demo|hub|hub-ref\n" if case == "50 landed tasks" else "")
    root = world["root"]
    plan_dir = root / "docs/plans"
    plan_dir.mkdir(parents=True, exist_ok=True)
    (plan_dir / "task.md").write_text("# Task\n**Status:** READY\n", encoding="utf-8")
    world["runner"].refs[world["clones"]["demo"]] = f"{SHA_A} refs/heads/main\n{SHA_B} refs/heads/deploy/hub\n"
    world["runner"].ahead_counts[(SHA_B, SHA_A)] = 1

    def clear_cache():
        world["cache"].unlink(missing_ok=True)
        world["cache"].with_name("projects.lock").unlink(missing_ok=True)

    if case == "ledger comparison":
        clear_cache()
        empty = project_tests.by_name(project_tests.run(world, now=10000))["demo"]
        empty_calls = list(world["runner"].calls)
        landed = SHA_C
        world["runner"].ahead_counts[(SHA_A, landed)] = 0
        world["runner"].fetchable.add(landed)
        world["ledger"].write_text(json.dumps(event("start", 1, spec="docs/plans/task.md")) + "\n" +
                                     json.dumps(event("land", 2, commit=landed)) + "\n", encoding="utf-8")
        clear_cache()
        filled = project_tests.by_name(project_tests.run(world, now=10000))["demo"]
        filled_calls = world["runner"].calls[len(empty_calls):]
        assert _b1_projection(empty) == _b1_projection(filled)
        assert empty["task"] is None and filled["task"] is not None and filled["task_read"] == "ok"
        for executable in ("ssh", "gh"):
            assert sum(args[0] == executable for args, _ in empty_calls) == sum(args[0] == executable for args, _ in filled_calls)
        assert not any("fetch" in args for args, _ in filled_calls)
        assert sum("ls-remote" in args for args, _ in empty_calls) == sum("ls-remote" in args for args, _ in filled_calls)
        assert any(args[0] == "git" and args[-2:] == ["--count", f"{SHA_A}..{landed}"]
                   and "rev-list" in args for args, _ in filled_calls)
    elif case == "offline":
        world["ledger"].write_text(json.dumps(event("start", 1, spec="docs/plans/task.md")) + "\n", encoding="utf-8")
        clear_cache()
        project_tests.run(world, now=10000)
        prior = list(world["runner"].calls)
        row = project_tests.by_name(project_tests.run(world, now=10000, offline=True))["demo"]
        assert row["task"] is not None and row["task_read"] == "ok"
        assert world["runner"].calls == prior
    elif case == "missing clone commit":
        missing = "d" * 40
        world["ledger"].write_text(json.dumps(event("start", 1, spec="docs/plans/task.md")) + "\n" +
                                   json.dumps(event("land", 2, commit=missing)) + "\n", encoding="utf-8")
        clear_cache()
        world["runner"].ahead_counts[(SHA_A, missing)] = RuntimeError("missing object")
        row = project_tests.by_name(project_tests.run(world, now=10000))["demo"]
        assert row["task"]["steps"][4]["state"] == "unknown"
    else:
        rows = []
        for index in range(50):
            spec = f"docs/plans/task-{index}.md"
            (plan_dir / f"task-{index}.md").write_text("# Task\n**Status:** READY\n", encoding="utf-8")
            commit = f"{index + 1:040x}"
            rows.extend([event("start", index + 1, slug=f"task-{index}", spec=spec),
                         event("land", index + 2, slug=f"task-{index}", commit=commit)])
            world["runner"].ahead_counts[(SHA_A, commit)] = 0
        world["ledger"].write_text("".join(json.dumps(row) + "\n" for row in rows), encoding="utf-8")
        clear_cache()
        project_tests.run(world, now=10000)
        rev_calls = [args for args, _ in world["runner"].calls
                     if args[0] == "git" and "rev-list" in args]
        step_calls = [args for args in rev_calls if args[-1] != f"{SHA_B}..{SHA_A}"]
        assert len(step_calls) <= 4


def test_one_bad_repo_is_isolated(tmp_path, monkeypatch):
    import test_trex_projects as project_tests
    world = _project_world(tmp_path, monkeypatch, names=("good", "bad"))
    plan_dir = world["root"] / "docs/plans"
    plan_dir.mkdir(parents=True, exist_ok=True)
    (plan_dir / "task.md").write_text("# Task\n**Status:** READY\n", encoding="utf-8")
    rows = [event("start", 1, project="good", slug="good-task", spec="docs/plans/task.md"),
            event("start", 2, project="bad", slug="bad-task", spec="docs/plans/task.md")]
    world["ledger"].write_text("".join(json.dumps(row) + "\n" for row in rows), encoding="utf-8")
    baseline = project_tests.by_name(project_tests.run(world, now=10000, offline=True))
    base_bad = _b1_projection(baseline["bad"])
    original = world["module"].trex_steps.collect

    def fail_one(events, project, *args, **kwargs):
        if project == "bad":
            raise RuntimeError("injected step failure")
        return original(events, project, *args, **kwargs)

    monkeypatch.setattr(world["module"].trex_steps, "collect", fail_one)
    output = project_tests.by_name(project_tests.run(world, now=10000, offline=True))
    assert output["bad"]["task"] is None and output["bad"]["task_read"] == "unknown"
    assert _b1_projection(output["bad"]) == base_bad
    assert output["good"]["task"] is not None and output["good"]["task_read"] == "ok"


def test_text_is_cleaned(tmp_path):
    token = "ghp_" + "A" * 36
    title = token + "\x01title"
    slug = "task-" + token + "\x02"
    check_detail = token + "\x03" + "x" * 140
    plan = make_plan(tmp_path)
    plan.write_text(f"# {title}\n**Status:** READY\n", encoding="utf-8")
    rows = [event("start", 1, slug=slug, spec="docs/plans/task.md"), event("land", 2, slug=slug, commit=SHA)]
    result = collect(rows, tmp_path, place={"kind": "hub-ref", "commit": "b" * 40},
                     promote={"state": "not_ready", "checks": [{"result": "fail", "detail": check_detail}]},
                     contains=lambda base, candidate: "yes" if base == SHA else "no")
    serialized = json.dumps(result)
    assert token not in serialized
    assert "\\u0001" not in serialized and "\\u0002" not in serialized and "\\u0003" not in serialized
    assert len(result["title"]) <= 160
    assert len(result["slug"]) <= 120
    assert len(result["steps"][5]["detail"]) <= 120


def test_T1_test_lock_timeout_reason_sentence(tmp_path):
    spec = "docs/plans/task.md"
    make_plan(tmp_path, "**Status:** READY\n**Intent approved:** operator, 2026-12-19\n")
    rows = [event("start", 1, spec=spec),
            event("land_refused", 2, reason="test-lock-timeout")]
    result = collect(rows, tmp_path)
    assert result["steps"][3]["state"] == "failed"
    assert result["steps"][3]["why"]["text"] == "Another test run used the computer too long."
