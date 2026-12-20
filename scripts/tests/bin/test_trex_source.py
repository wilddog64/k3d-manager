import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]


def harness(tmp_path, dispatch_rows=None, waiting_rows=None, dispatch_script=None, waiting_script=None, copy_pr_checks=False):
    repo = tmp_path / "repo"
    (repo / "bin").mkdir(parents=True)
    (repo / "scripts/lib/hermes").mkdir(parents=True)
    if copy_pr_checks:
        shutil.copyfile(ROOT / "scripts/lib/hermes/pr_checks.py", repo / "scripts/lib/hermes/pr_checks.py")
        init = ROOT / "scripts/lib/hermes/__init__.py"
        if init.exists():
            shutil.copyfile(init, repo / "scripts/lib/hermes/__init__.py")
    shutil.copyfile(ROOT / "bin/k3dm-trex-source", repo / "bin/k3dm-trex-source")
    assert (repo / "bin/k3dm-trex-source").is_file()
    (repo / "bin/k3dm-codex-dispatch").write_text(dispatch_script or "#!/usr/bin/env python3\nimport json\nprint(json.dumps(" + repr(dispatch_rows or []) + "))\n")
    (repo / "bin/k3dm-waiting").write_text(waiting_script or "#!/usr/bin/env python3\nimport json\nprint(json.dumps(" + repr(waiting_rows or []) + "))\n")
    for path in (repo / "bin/k3dm-codex-dispatch", repo / "bin/k3dm-waiting", repo / "bin/k3dm-trex-source"):
        path.chmod(0o755)
    return repo


def add_papercut_library(repo):
    library = repo / "scripts" / "lib"
    library.mkdir(parents=True, exist_ok=True)
    for name in ("papercut.py", "papercut_group.py", "papercut_display.py"):
        shutil.copyfile(ROOT / "scripts" / "lib" / name, library / name)


def invoke(repo, *args, env=None):
    return subprocess.run([str(repo / "bin/k3dm-trex-source"), *args], text=True, capture_output=True,
                          env={**os.environ, **(env or {})}, timeout=8, check=False)


def test_document_shape(tmp_path):
    open_row = {"version": "v1.2.3", "slug": "build", "project": "k3d-manager", "role": "", "agent": "codex",
                "age_days": 1, "last_event": "start", "started_ts": 1700000000, "exited": False, "exit_rc": None}
    waiting = [{"source": "ci", "status": "waiting", "branch": "k3d-manager-v1.50.0", "sha": "230af94328ec6d4d4540fe1cf8b4792cf059627b",
                "checks": ["test (4)", "test-python"], "url": "https://github.com/wilddog64/k3d-manager/actions/runs/48584818647/job/149288223107",
                "action": "fix red CI on k3d-manager-v1.50.0 @230af943: test (4), test-python"}]
    repo = harness(tmp_path, [open_row], waiting)
    result = invoke(repo)
    doc = json.loads(result.stdout)
    assert result.returncode == 0 and doc["schema"] == "t-rex/v1" and type(doc["generated_ts"]) is int
    keys = {"id", "parent", "kind", "state", "blocked_kind", "title", "project", "agent", "detail", "since_ts", "progress"}
    # agent-audit: allow assert-removed both key checks stay exact; dispatch rows now also carry tokens (child B3) and exchange (child B3b)
    assert all(set(row) == keys | ({"tokens", "exchange"} if row["id"].startswith("dispatch/") else set()) for row in doc["items"])
    assert len({row["id"] for row in doc["items"]}) == len(doc["items"])
    assert all(0 < len(row["id"]) <= 200 for row in doc["items"])
    assert doc["items"][0]["state"] == "working" and doc["items"][0]["blocked_kind"] is None


def test_state_mapping(tmp_path):
    rows = []
    for slug, role, exited, rc, last in [("working", "", False, None, "start"), ("build", "", True, 1, "codex_exit"),
                                         ("review", "review", True, 0, "agent_exit"), ("refused", "", False, None, "land_refused")]:
        rows.append({"version": "v1.2.3", "slug": slug, "project": "k3d-manager", "agent": "codex", "role": role,
                     "exited": exited, "exit_rc": rc, "last_event": last, "started_ts": 1})
    waiting = [{"source": "dispatches", "status": "waiting", "action": "land build"}, {"source": "prs", "status": "unknown", "action": "unknown prs"},
               {"source": "ci", "status": "ok"}, {"source": "ci", "status": "skipped"}]
    doc = json.loads(invoke(harness(tmp_path, rows, waiting)).stdout)
    items = doc["items"]
    assert [x["state"] for x in items] == ["working", "done", "done", "error", "blocked", "error"]
    assert "rc 1, awaiting land" in items[1]["detail"] and "awaiting land" not in items[2]["detail"]
    assert not any(x["kind"] == "run" and x["state"] == "blocked" for x in items)


def test_one_failed_half_still_emits(tmp_path):
    waiting = [{"source": "ci", "status": "waiting", "action": "fix"}]
    repo = harness(tmp_path, waiting_rows=waiting, dispatch_script="#!/bin/sh\nexit 1\n")
    doc = json.loads(invoke(repo).stdout)
    assert any(x["id"] == "waiting/ci" for x in doc["items"])
    assert "exit 1" in next(x["title"] for x in doc["items"] if x["id"] == "source-error/dispatch")
    repo = harness(tmp_path / "timeout", waiting_script="#!/bin/sh\nsleep 5\n",
                   dispatch_script="#!/bin/sh\nsleep 2\nprintf '[]\\n'\n")
    start = time.monotonic()
    result = invoke(repo, env={"K3DM_TREX_WAITING_TIMEOUT": "2"})
    assert time.monotonic() - start < 3.5 and "timeout" in result.stdout
    assert "source-error/dispatch" not in result.stdout
    for output in ("{}", "[1]", "oops"):
        repo = harness(tmp_path / ("bad" + str(len(output))), waiting_script="#!/bin/sh\nprintf '%s\\n' " + repr(output))
        assert "invalid json" in invoke(repo).stdout
    repo = harness(tmp_path / "missing", waiting_rows=[])
    (repo / "bin/k3dm-waiting").unlink()
    assert "spawn failed" in invoke(repo).stdout


def test_offline_flag_passed(tmp_path):
    repo = harness(tmp_path, waiting_script=f"#!/usr/bin/env python3\nimport sys,json\nopen({str(tmp_path / 'argv')!r},'w').write(' '.join(sys.argv[1:]))\nprint('[]')\n")
    invoke(repo, "--offline")
    assert (tmp_path / "argv").read_text() == "--json --offline"
    (tmp_path / "argv").unlink()
    invoke(repo)
    assert (tmp_path / "argv").read_text() == "--json"


def test_no_shell_and_caps(tmp_path):
    source = (ROOT / "bin/k3dm-trex-source").read_text()
    assert "shell=True" not in source and "os.system" not in source
    mutant = tmp_path / "mutant.py"
    mutant.write_text(source + "\nsubprocess.run([], shell=True)\n")
    assert "shell=True" in mutant.read_text()
    common = "x" * 1400
    rows = [{"version": "v1.0.0", "slug": common + suffix, "project": "p", "agent": "a", "role": "", "exited": False,
             "last_event": "start", "started_ts": 1} for suffix in ("a" * 100, "b" * 100)]
    doc = json.loads(invoke(harness(tmp_path / "caps", rows)).stdout)
    assert len(doc["items"]) == 2 and doc["items"][0]["id"] != doc["items"][1]["id"]
    assert all(len(x["id"]) <= 200 and len(x["title"]) == 1000 for x in doc["items"])
    rows = [dict(rows[0], slug=str(i)) for i in range(600)]
    assert len(json.loads(invoke(harness(tmp_path / "many", rows)).stdout)["items"]) == 500


def test_trex_source_validates_and_isolates(tmp_path):
    sys_path = str(ROOT / "scripts" / "lib")
    sys.path.insert(0, sys_path)
    import papercut_display

    group = {"id": "papercut/" + "a" * 12, "parent": None, "kind": "attention", "state": "blocked",
             "blocked_kind": "review", "title": "Paper cut repeated: make none no-such-target", "project": None,
             "agent": None, "detail": "count 3, sessions 2, last 2026-12-14", "since_ts": 1797242400, "progress": None}
    weekly = {"id": "papercut/weekly", "parent": None, "kind": "attention", "state": "idle", "blocked_kind": None,
              "title": "Paper cuts this week: 2, phone notes: 1", "project": None, "agent": None, "detail": None,
              "since_ts": None, "progress": None}
    rebuilt = papercut_display.valid_rows([group, weekly])
    assert rebuilt == [group, weekly] and rebuilt[0] is not group and rebuilt[1] is not weekly
    invalid_rows = []
    for key in ("project", "agent", "progress"):
        invalid_rows.append(dict(group, **{key: "canary-" + key}))
    for title in ("Paper cut repeated: arbitrary private words",
                  "Paper cut repeated: make none other-word",
                  "Paper cut repeated: make commit no-such-target",
                  "Paper cut repeated: secretword none no-such-target"):
        invalid_rows.append(dict(group, title=title))
    invalid_rows.extend([
        dict(group, extra="x"),
        dict(group, id="papercut/outside"),
        dict(group, id="papercut/" + "a" * 12 + "-extra"),
        dict(group, kind="run"),
        dict(group, detail="free text"),
        dict(group, since_ts="x"),
        dict(group, since_ts=True),
        dict(group, state="idle"),
        dict(group, detail=None),
        dict(group, parent="x"),
        dict(group, state="blocked", title=weekly["title"]),
        dict(group, blocked_kind="question"),
        dict(group, blocked_kind=None),
    ])
    invalid_weekly = [dict(weekly, detail="fixed extra"), dict(weekly, since_ts=1797242400),
                      dict(weekly, title=weekly["title"] + " private words"),
                      dict(weekly, state="blocked"), dict(weekly, blocked_kind="review")]
    for bad in invalid_rows + invalid_weekly:
        assert papercut_display.valid_rows([bad]) == []
    assert papercut_display.valid_rows([group, dict(group)]) == [group]
    six = [dict(group, id="papercut/{:012x}".format(i)) for i in range(6)]
    assert len(papercut_display.valid_rows(six)) == 5
    assert len(papercut_display.valid_rows(six[:5] + [weekly])) == 6
    assert papercut_display.valid_rows({"rows": [group]}) == []

    valid_json = json.dumps([group], separators=(",", ":"))
    open_dispatch = [{"version": "v1.0.0", "slug": "build", "project": "k3d-manager", "role": "", "agent": "codex",
                      "exited": False, "exit_rc": None, "last_event": "start", "started_ts": 1}]
    scenarios = [
        ("valid", "#!/usr/bin/env python3\nprint(" + repr(valid_json) + ")\n", True),
        ("exit", "#!/bin/sh\nexit 1\n", False),
        ("timeout", "#!/usr/bin/env python3\nimport time\ntime.sleep(7)\nprint(" + repr(valid_json) + ")\n", False),
        ("json", "#!/bin/sh\nprintf 'bad json\\n'\n", False),
        ("utf8", "#!/usr/bin/env python3\nimport sys\nsys.stdout.buffer.write(bytes([255]))\n", False),
    ]
    for name, script, succeeds in scenarios:
        repo = harness(tmp_path / name, dispatch_rows=open_dispatch, waiting_rows=[{"source": "ci", "status": "waiting", "action": "wait"}])
        add_papercut_library(repo)
        (repo / "bin/k3dm-papercut").write_text(script)
        (repo / "bin/k3dm-papercut").chmod(0o755)
        doc = json.loads(invoke(repo).stdout)
        ids = [row["id"] for row in doc["items"]]
        assert "waiting/ci" in ids and "dispatch/v1.0.0/build" in ids
        if succeeds:
            assert group["id"] in ids and "source-error/papercut" not in ids
        else:
            assert "source-error/papercut" in ids
    canary_row = dict(group, title="Paper cut repeated: private-canary make no-such-target")
    valid_and_canary = json.dumps([group, canary_row], separators=(",", ":"))
    repo = harness(tmp_path / "valid-and-canary", dispatch_rows=open_dispatch,
                   waiting_rows=[{"source": "ci", "status": "waiting", "action": "wait"}])
    add_papercut_library(repo)
    (repo / "bin/k3dm-papercut").write_text("#!/usr/bin/env python3\nprint(" + repr(valid_and_canary) + ")\n")
    (repo / "bin/k3dm-papercut").chmod(0o755)
    canary_doc = invoke(repo).stdout
    canary_ids = [row["id"] for row in json.loads(canary_doc)["items"]]
    assert group["id"] in canary_ids and "private-canary" not in canary_doc and "source-error/papercut" not in canary_ids
    repo = harness(tmp_path / "no-command", waiting_rows=[{"source": "ci", "status": "waiting", "action": "wait"}])
    assert "source-error/papercut" not in invoke(repo).stdout
    repo = harness(tmp_path / "missing-library", dispatch_rows=open_dispatch,
                   waiting_rows=[{"source": "ci", "status": "waiting", "action": "wait"}])
    (repo / "bin/k3dm-papercut").write_text("#!/usr/bin/env python3\nprint('[]')\n")
    (repo / "bin/k3dm-papercut").chmod(0o755)
    missing_library = json.loads(invoke(repo).stdout)
    missing_ids = [row["id"] for row in missing_library["items"]]
    assert "source-error/papercut" in missing_ids and "waiting/ci" in missing_ids and "dispatch/v1.0.0/build" in missing_ids
    source = (ROOT / "bin/k3dm-trex-source").read_text()
    assert all(name not in source for name in ("k3dm-papercut-pull", "osascript", "ssh"))


# agent-audit: allow assert-removed spec item 16 replaces the positional id waiting/0 with waiting/ci; each assertion is kept
BASE_KEYS = {"id", "parent", "kind", "state", "blocked_kind", "title", "project", "agent", "detail", "since_ts", "progress"}


def _run_trex(tmp_path, dispatch=None, waiting=None, dispatch_script=None, copy_pr_checks=False):
    repo = harness(tmp_path, dispatch or [], waiting or [], dispatch_script=dispatch_script,
                   copy_pr_checks=copy_pr_checks)
    result = invoke(repo)
    assert result.returncode == 0, result.stderr
    return json.loads(result.stdout)["items"]


def test_waiting_ids_do_not_move(tmp_path):
    waiting = [
        {"source": "ci", "status": "waiting", "branch": "release", "action": "red CI"},
        {"source": "prs", "status": "waiting", "repo": "owner/project", "number": 4, "action": "merge"},
        {"source": "questions", "status": "waiting", "id": "abcdef123456", "project": "project",
         "action": "choose", "suggest": "A", "why": "because", "since_ts": 1},
    ]
    first = _run_trex(tmp_path / "first", waiting=waiting)
    second = _run_trex(tmp_path / "second", waiting=waiting[1:])
    by_id = lambda rows: {row["id"]: row for row in rows}
    a, b = by_id(first), by_id(second)
    assert a["waiting/pr/owner/project/4"]["id"] == b["waiting/pr/owner/project/4"]["id"]
    assert a["waiting/question/abcdef123456"]["id"] == b["waiting/question/abcdef123456"]["id"]
    assert not any(__import__("re").fullmatch(r"waiting/[0-9]+", row["id"]) for row in first + second)


def test_projects_filled(tmp_path):
    items = _run_trex(tmp_path, waiting=[
        {"source": "ci", "status": "waiting", "branch": "release", "action": "red"},
        {"source": "prs", "status": "waiting", "repo": "owner/project", "number": 1, "action": "merge"},
        {"source": "prs", "status": "unknown", "repo": "owner/name", "action": "unknown"},
        {"source": "prs", "status": "unknown", "action": "unknown"},
        {"source": "dispatches", "status": "ok", "version": "v1.0.0", "slug": "already-done", "action": "skip"},
        {"source": "questions", "status": "waiting", "id": "abcdef123456", "project": "named-project",
         "action": "question", "suggest": None, "why": None, "since_ts": 1},
    ])
    rows = {row["id"]: row for row in items}
    assert rows["waiting/ci/release"]["project"] == "k3d-manager"
    assert rows["waiting/pr/owner/project/1"]["project"] == "project"
    assert rows["waiting/prs-unknown/owner/name"]["project"] == "name"
    assert rows["waiting/question/abcdef123456"]["project"] == "named-project"
    assert rows["waiting/unknown/prs"]["project"] is None
    assert not any(row["detail"] == "dispatches" for row in items)


def test_finished_build_shows_once(tmp_path):
    slug = "build-one"
    dispatch = [{"version": "v1.2.3", "slug": slug, "project": "k3d-manager", "role": "", "agent": "codex",
                 "exited": True, "exit_rc": 0, "last_event": "codex_exit", "started_ts": 1}]
    wait = {"source": "dispatches", "status": "waiting", "version": "v1.2.3", "slug": slug, "action": "land or abandon"}
    items = _run_trex(tmp_path / "a", dispatch, [wait])
    matches = [item for item in items if slug in item["id"] or slug in item["title"]]
    assert len(matches) == 1 and matches[0]["state"] == "blocked" and matches[0]["blocked_kind"] == "review"
    assert "awaiting land" in matches[0]["detail"]
    refused = [dict(dispatch[0], last_event="land_refused")]
    refused_items = _run_trex(tmp_path / "b", refused, [wait])
    matches = [item for item in refused_items if slug in item["id"] or slug in item["title"]]
    assert len(matches) == 1 and matches[0]["detail"] == "land refused"
    no_open = _run_trex(tmp_path / "c", waiting=[dict(wait, version="v9.9.9")])
    assert len([row for row in no_open if row["id"].startswith("waiting/dispatch/")]) == 1
    failed_half = _run_trex(tmp_path / "d", waiting=[wait], dispatch_script="#!/bin/sh\nexit 1\n")
    assert any(row["id"].startswith("waiting/dispatch/") for row in failed_half)
    empty_wait = dict(wait, version="")
    empty_run = [dict(dispatch[0], version="")]
    empty_items = _run_trex(tmp_path / "e", empty_run, [empty_wait])
    assert any(row["id"].startswith("dispatch//") and row["state"] == "done" for row in empty_items)
    assert any(row["id"].startswith("waiting/dispatch/") for row in empty_items)


def test_ci_run_states(tmp_path):
    def ci(checks):
        return {"source": "ci", "status": "ok", "branch": "release", "checks": checks}
    items = _run_trex(tmp_path / "working", waiting=[ci([{"state": "in_progress"}, {"state": "success"}])], copy_pr_checks=True)
    row = next(item for item in items if item["id"] == "ci/release")
    assert row["state"] == "working" and row["detail"] == "1 of 2 checks still running"
    items = _run_trex(tmp_path / "done", waiting=[ci([{"state": "success"}, {"state": "success"}])], copy_pr_checks=True)
    row = next(item for item in items if item["id"] == "ci/release")
    assert row["state"] == "done" and row["detail"] == "2 checks passed"
    items = _run_trex(tmp_path / "unclear", waiting=[ci([{"state": "cancelled"}])], copy_pr_checks=True)
    row = next(item for item in items if item["id"] == "ci/release")
    assert row["state"] == "idle" and row["detail"] == "no clear result"
    assert not any(item["id"].startswith("ci/") for item in _run_trex(tmp_path / "none", waiting=[ci([])], copy_pr_checks=True))
    items = _run_trex(tmp_path / "fallback", waiting=[ci([{"state": "in_progress"}, {"state": "success"}])])
    assert next(item for item in items if item["id"] == "ci/release")["state"] == "working"


def test_question_item_shape(tmp_path):
    items = _run_trex(tmp_path, dispatch=[{"version": "v1", "slug": "run", "role": "", "exited": False,
                                           "last_event": "start"}], waiting=[
        {"source": "ci", "status": "ok", "branch": "release", "checks": [{"state": "success"}]},
        {"source": "ci", "status": "waiting", "branch": "red", "action": "fix"},
        {"source": "questions", "status": "waiting", "id": "abcdef123456", "project": "repo",
         "action": "question", "suggest": 3, "why": "reason", "since_ts": 1},
    ])
    question = next(row for row in items if row["id"].startswith("waiting/question/"))
    assert set(question) == BASE_KEYS | {"suggest", "why"}
    assert question["kind"] == "attention" and question["state"] == "blocked"
    assert question["blocked_kind"] == "question" and question["detail"] == "Question from Claude"
    assert question["suggest"] is None
    assert all(set(row) == BASE_KEYS | ({"tokens", "exchange"} if row["id"].startswith("dispatch/") else set()) for row in items if row is not question)


def test_duplicate_ids_and_cap(tmp_path):
    duplicates = [{"source": "ci", "status": "waiting", "branch": "red", "action": "fix"}] * 2
    assert len(_run_trex(tmp_path / "dupes", waiting=duplicates)) == 1
    dispatch = [{"version": "v1", "slug": str(index), "role": "", "exited": False,
                 "last_event": "start"} for index in range(600)]
    waiting = [{"source": "questions", "status": "waiting", "id": "abcdef123456", "project": "repo",
                "action": "keep me", "suggest": None, "why": None, "since_ts": 1}]
    items = _run_trex(tmp_path / "cap", dispatch, waiting)
    assert len(items) == 500 and len({row["id"] for row in items}) == 500
    assert any(row["id"] == "waiting/question/abcdef123456" for row in items)
    assert items[-1]["id"] == "waiting/question/abcdef123456"


def test_source_document_keeps_items(tmp_path):
    repo = harness(tmp_path, waiting_rows=[{"source": "ci", "status": "waiting", "action": "fix"}])
    without = json.loads(invoke(repo).stdout)
    helper = repo / "bin/k3dm-trex-projects"
    helper.write_text("#!/usr/bin/env python3\nimport json,sys\nopen(" + repr(str(tmp_path / "project-args")) + ", 'w').write(' '.join(sys.argv[1:]))\nprint(json.dumps([{'name':'demo'}]))\n")
    helper.chmod(0o755)
    with_facts = json.loads(invoke(repo).stdout)
    assert with_facts["items"] == without["items"]
    assert with_facts["projects"] == [{"name": "demo"}]
    assert (tmp_path / "project-args").read_text() == ""
    (tmp_path / "project-args").unlink()
    offline = json.loads(invoke(repo, "--offline").stdout)
    assert offline["items"] == without["items"]
    assert (tmp_path / "project-args").read_text() == "--offline"
    helper.write_text("#!/bin/sh\nexit 1\n")
    helper.chmod(0o755)
    failed = json.loads(invoke(repo).stdout)
    assert failed["projects"] == [] and failed["items"][:len(without["items"])] == without["items"]
    assert len([row for row in failed["items"] if row["id"] == "source-error/projects"]) == 1

    helper.write_text("#!/bin/sh\nexit 1\n")
    helper.chmod(0o755)
    actual = ROOT / "bin/k3dm-trex-projects"
    shutil.copyfile(actual, helper)
    library = repo / "scripts/lib"
    (library / "webhook").mkdir(parents=True)
    (library / "hermes").mkdir(parents=True, exist_ok=True)
    shutil.copyfile(ROOT / "scripts/lib/trex_projects.py", library / "trex_projects.py")
    shutil.copyfile(ROOT / "scripts/lib/trex_steps.py", library / "trex_steps.py")
    shutil.copyfile(ROOT / "scripts/lib/trex_error_lines.py", library / "trex_error_lines.py")
    shutil.copyfile(ROOT / "scripts/lib/trex_bugs.py", library / "trex_bugs.py")
    shutil.copyfile(ROOT / "scripts/lib/urgent_bugs.py", library / "urgent_bugs.py")
    shutil.copyfile(ROOT / "scripts/lib/chat_questions.py", library / "chat_questions.py")
    shutil.copyfile(ROOT / "scripts/lib/webhook/redact.py", library / "webhook/redact.py")
    shutil.copyfile(ROOT / "scripts/lib/hermes/pr_checks.py", library / "hermes/pr_checks.py")
    shutil.copyfile(ROOT / "scripts/lib/hermes/prior_art.py", library / "hermes/prior_art.py")
    shutil.copyfile(ROOT / "scripts/lib/hermes/__init__.py", library / "hermes/__init__.py")
    helper.chmod(0o755)
    missing_list = tmp_path / "missing-projects.list"
    result = invoke(repo, env={"K3DM_PROJECTS_LIST": str(missing_list)})
    document = json.loads(result.stdout)
    assert result.returncode == 0 and document["projects"] == []
    assert len([row for row in document["items"] if row["id"] == "source-error/projects"]) == 1
    direct = subprocess.run([str(helper)], env={**os.environ, "K3DM_PROJECTS_LIST": str(missing_list)},
                            capture_output=True, text=True, timeout=5)
    assert direct.returncode == 1 and direct.stdout == ""
    assert direct.stderr == "k3dm-trex-projects: unable to read project facts\n"
