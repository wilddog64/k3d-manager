import json
import os
import shutil
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]


def harness(tmp_path, dispatch_rows=None, waiting_rows=None, dispatch_script=None, waiting_script=None):
    repo = tmp_path / "repo"
    (repo / "bin").mkdir(parents=True)
    shutil.copyfile(ROOT / "bin/k3dm-trex-source", repo / "bin/k3dm-trex-source")
    assert (repo / "bin/k3dm-trex-source").is_file()
    (repo / "bin/k3dm-codex-dispatch").write_text(dispatch_script or "#!/usr/bin/env python3\nimport json\nprint(json.dumps(" + repr(dispatch_rows or []) + "))\n")
    (repo / "bin/k3dm-waiting").write_text(waiting_script or "#!/usr/bin/env python3\nimport json\nprint(json.dumps(" + repr(waiting_rows or []) + "))\n")
    for path in (repo / "bin/k3dm-codex-dispatch", repo / "bin/k3dm-waiting", repo / "bin/k3dm-trex-source"):
        path.chmod(0o755)
    return repo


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
    assert all(set(row) == keys for row in doc["items"])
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
    assert any(x["id"] == "waiting/0" for x in doc["items"])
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
