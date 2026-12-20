import json
import os
import shutil
import subprocess
import sys
import threading
import time
from datetime import datetime
from pathlib import Path


ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
import trex_usage


def zone(monkeypatch, request, value="America/Los_Angeles"):
    old = os.environ.get("TZ")
    monkeypatch.setenv("TZ", value)
    time.tzset()
    def restore():
        if old is None:
            os.environ.pop("TZ", None)
        else:
            os.environ["TZ"] = old
        time.tzset()
    request.addfinalizer(restore)


def ts(value):
    return int(datetime.fromisoformat(value).timestamp())


def answer(mid, model="m", inp=4, out=2, cache=3, when="2026-12-19T10:00:00-08:00", **extra):
    usage = {"input_tokens": inp, "output_tokens": out, "cache_creation_input_tokens": cache,
             "cache_read_input_tokens": 77}
    usage.update(extra)
    return {"type": "assistant", "timestamp": when,
            "message": {"id": mid, "model": model, "usage": usage, "content": [{"text": "conversation canary"}],
                        "cwd": "cwd-canary", "sessionId": "session-canary", "gitBranch": "branch-canary"}}


def put(path, rows):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("wb") as stream:
        for row in rows:
            stream.write(row if isinstance(row, bytes) else json.dumps(row).encode() + b"\n")
    assert path.is_file()
    os.utime(path, (1893456000, 1893456000))
    return path


def coord(root, at="2026-12-19T12:00:00-08:00", **kwargs):
    return trex_usage.collect_coordinator(root, ts(at), **kwargs)


def test_an_answer_counts_once(tmp_path, monkeypatch, request):
    zone(monkeypatch, request)
    root = tmp_path / "sessions"
    put(root / "p1" / "a.jsonl", [answer("same", inp=1, cache=0), answer("same", inp=1, cache=0),
                                  answer("other", model="n", inp=1, cache=0),
                                  answer("split", model="first", inp=10, cache=0),
                                  answer("split", model="first", inp=0, cache=10),
                                  answer("cross", model="cross-first", inp=30, cache=1)])
    put(root / "p2" / "b.jsonl", [answer("same", model="later", inp=1, cache=0),
                                  answer("cross", model="cross-later", inp=30, cache=1),
                                  answer("equal-a", model="eq-a", inp=6, cache=0),
                                  answer("equal-b", model="eq-b", inp=6, cache=0),
                                  answer("uncached", model="zero", inp=0, cache=0)])
    zero = root / "p2" / "b.jsonl"
    rows_in_file = [json.loads(line) for line in zero.read_text().splitlines()]
    rows_in_file[-1]["message"]["usage"].pop("cache_creation_input_tokens")
    put(zero, rows_in_file)
    rows = coord(root)
    by_model = {row["model"]: row for row in rows}
    assert by_model["first"]["new_input"] == 20
    assert by_model["cross-first"]["new_input"] == 31
    assert "cross-later" not in by_model
    assert by_model["first"]["output"] == 2
    assert by_model["m"]["new_input"] == 1
    assert len(rows) == 5
    assert [row["model"] for row in rows] == ["cross-first", "first", "eq-a", "eq-b", "m"]
    assert by_model["first"]["since_ts"] == 1797667200


def test_only_today_and_only_main_sessions(tmp_path, monkeypatch, request):
    zone(monkeypatch, request)
    root = tmp_path / "sessions"
    put(root / "project" / "main.jsonl", [answer("yesterday", when="2026-12-18T23:59:59-08:00"),
                                            answer("today", when="2026-12-19T00:00:00-08:00")])
    put(root / "project" / "subagents" / "x.jsonl", [answer("sub")])
    linked = put(root / "outside.jsonl", [answer("linked-file")])
    (root / "project" / "linked.jsonl").symlink_to(linked)
    linked_dir = tmp_path / "linked-project"
    put(linked_dir / "x.jsonl", [answer("linked-dir")])
    (root / "linked-project").symlink_to(linked_dir, target_is_directory=True)
    user = answer("user")
    user["type"] = "user"
    put(root / "project" / "user.jsonl", [user])
    for file in root.rglob("*.jsonl"):
        if not file.is_symlink():
            os.utime(file, (ts("2026-12-19T10:00:00-08:00"),) * 2)
    rows = coord(root)
    assert rows[0]["new_input"] == 7
    for day, prior, old_offset, today_offset, date, expected in (
            ("2026-03-08", "2026-03-07", "-08:00", "-08:00", "2026-03-08T12:00:00-07:00", 1772956800),
            ("2026-11-01", "2026-10-31", "-07:00", "-07:00", "2026-11-01T12:00:00-08:00", 1793516400)):
        seasonal = tmp_path / day
        put(seasonal / "project" / "main.jsonl", [answer("yesterday", when=f"{prior}T23:59:59{old_offset}"),
                                                    answer("today", when=f"{day}T00:00:00{today_offset}")])
        rows = coord(seasonal, at=date)
        assert rows[0]["since_ts"] == expected
        assert rows[0]["new_input"] == 7


def test_damaged_session_lines(tmp_path, monkeypatch, request):
    zone(monkeypatch, request)
    good = answer("good")
    invalid = [b'{', json.dumps(answer("no line end")).encode(), b'[1]', json.dumps({"type": "assistant", "message": {"usage": {}}}).encode(),
               json.dumps(dict(good, timestamp="bad-time")).encode()]
    for index, bad in enumerate(invalid):
        path = tmp_path / str(index) / "p" / "x.jsonl"
        path.parent.mkdir(parents=True)
        path.write_bytes(json.dumps(good).encode() + b"\n" + bad)
        assert coord(path.parents[1])[0]["new_input"] == 7
    cases = [dict(good, message=dict(good["message"], id=None)), answer(""), answer("bool", inp=True),
             answer("negative", inp=-1), answer("text", inp="5"), answer("missing", input_tokens_missing=True)]
    cases[-1]["message"]["usage"].pop("input_tokens")
    for index, bad in enumerate(cases):
        root = tmp_path / "invalid-fields" / str(index) / "p"
        put(root / "x.jsonl", [bad, good])
        assert coord(root.parent)[0]["new_input"] == 7
    assert coord(tmp_path / "absent")[0] == {"kind": "coordinator", "state": "no_data", "model": None,
                                               "new_input": None, "output": None, "since_ts": 1797667200}
    fifo_root = tmp_path / "fifo" / "p"
    fifo_root.mkdir(parents=True)
    os.mkfifo(fifo_root / "x.jsonl")
    output = []
    thread = threading.Thread(target=lambda: output.extend(coord(fifo_root.parent)))
    thread.start(); thread.join(1)
    assert not thread.is_alive()
    assert output[0]["new_input"] == 0
    (fifo_root / "x.jsonl").unlink()
    assert coord(root.parent, size_limit=1)[0]["state"] == "no_data"
    assert coord(root.parent, time_limit=-1)[0]["state"] == "no_data"
    for label in ("project-denied", "file-denied"):
        denied = tmp_path / label
        target = denied / "p" / "x.jsonl"
        put(target, [good])
        if os.getuid() == 0:
            continue
        denied_path = denied / "p" if label == "project-denied" else target
        denied_path.chmod(0)
        try:
            assert coord(denied)[0]["state"] == "no_data"
        finally:
            denied_path.chmod(0o700 if label == "project-denied" else 0o600)
    empty = tmp_path / "empty" / "p"
    put(empty / "x.jsonl", [answer("yesterday", when="2026-12-18T23:00:00-08:00")])
    assert coord(empty.parent)[0]["state"] == "ok"
    assert coord(empty.parent)[0]["model"] is None
    assert coord(empty.parent)[0]["new_input"] == 0


def test_nothing_but_numbers_leaves_a_session(tmp_path, monkeypatch, request):
    zone(monkeypatch, request)
    home = tmp_path / "home"
    sessions = home / ".claude" / "projects" / "project-canary"
    today = datetime.now().astimezone().isoformat()
    put(sessions / "file-canary.jsonl", [answer("id-canary", model="mark-" + chr(0x202e), when=today),
                                           answer("long", model="x" * 5000, when=today),
                                           answer("space", model="canary model", when=today)])
    worktrees = tmp_path / "worktrees"
    worktrees.mkdir()
    limits_dir = tmp_path / "cache"
    limits_dir.mkdir()
    env = {**os.environ, "HOME": str(home), "K3DM_WORKTREE_ROOT": str(worktrees),
           "STATUSLINE_CACHE_DIR": str(limits_dir), "TZ": "America/Los_Angeles"}
    result = subprocess.run([str(ROOT / "bin/k3dm-trex-usage")], env=env, text=True, capture_output=True, timeout=5)
    assert result.returncode == 0
    assert result.stderr == ""
    assert all(word not in result.stdout for word in ("project-canary", "file-canary", "conversation canary", "cwd-canary",
                                                       "session-canary", "branch-canary", "id-canary", "canary"))
    rows = [row for row in json.loads(result.stdout) if row["kind"] == "coordinator"]
    assert [(row["state"], row["model"], row["output"]) for row in rows] == [("ok", "other", 6)]  # agent-audit: allow assert-removed replaced by a stricter one
    for name in ("ledger.jsonl", "sessions", "statusline-usage-cache.json"):
        path = worktrees / name if name == "ledger.jsonl" else home / ".claude" / "projects" if name == "sessions" else limits_dir / name
        if path.is_dir():
            shutil.rmtree(path)
        else:
            path.unlink(missing_ok=True)
        path.write_text("broken")
    result = subprocess.run([str(ROOT / "bin/k3dm-trex-usage")], env=env, text=True, capture_output=True, timeout=5)
    assert result.returncode == 0 and isinstance(json.loads(result.stdout), list)
    assert result.stderr == ""


def test_limits_states(tmp_path):
    path = tmp_path / "limits.json"
    now = 10000
    future = "1970-01-01T04:00:00+00:00"
    def write(age=0, five=None, seven=None, uid=None):
        data = {"five_hour": five if five is not None else {"utilization": 12.6, "resets_at": future},
                "seven_day": seven if seven is not None else {"utilization": 3, "resets_at": future}, "private-canary": "secret"}
        path.write_text(json.dumps(data))
        os.utime(path, (now - age, now - age))
        if uid is not None:
            os.chown(path, uid, -1)
        return trex_usage.read_limits(path, now)
    assert write()["five_hour"]["state"] == "ok"
    assert write(age=600)["five_hour"]["state"] == "ok"
    assert write(age=601)["five_hour"]["state"] == "old"
    reset = {"utilization": 80, "resets_at": "1970-01-01T02:46:40+00:00"}
    assert write(five=reset)["five_hour"] == {"state": "reset", "used": None, "resets_ts": now}
    assert write(age=601, five=reset)["five_hour"]["state"] == "reset"
    assert write(five=reset)["seven_day"]["state"] == "ok"
    for bad in (True, float("nan"), -1, 1001, "5"):
        assert write(five={"utilization": bad, "resets_at": future})["five_hour"] == {
            "state": "no_data", "used": None, "resets_ts": None}
    assert write(five={"utilization": 5, "resets_at": "1970-01-01T04:00:00"})["five_hour"]["state"] == "no_data"
    assert write(five={"utilization": 5, "resets_at": future}, seven={})["seven_day"]["resets_ts"] is None
    assert set(write()) == {"kind", "read_ts", "five_hour", "seven_day"}
    assert "private-canary" not in json.dumps(write())
    bad_paths = [tmp_path / "folder", tmp_path / "large", tmp_path / "link"]
    bad_paths[0].mkdir(exist_ok=True)
    bad_paths[1].write_bytes(b" " * (256 * 1024 + 1))
    bad_paths[2].symlink_to(path)
    fifo = tmp_path / "fifo"
    os.mkfifo(fifo)
    for bad_path in bad_paths + [fifo]:
        row = trex_usage.read_limits(bad_path, now)
        assert row["read_ts"] is None and row["five_hour"]["state"] == "no_data"
    os.utime(path, (now + 61, now + 61))
    row = trex_usage.read_limits(path, now)
    assert row["read_ts"] is None and row["seven_day"]["resets_ts"] is None
    os.utime(path, (now, now))
    assert trex_usage.read_limits(path, now)["read_ts"] == now
    assert trex_usage.read_limits(path, now, uid=os.getuid() + 1)["read_ts"] is None


def test_codex_rounds_are_differences_not_sums(tmp_path):
    ledger = tmp_path / "ledger.jsonl"
    def event(kind, **kwargs): return {"event": kind, "version": "v1", "slug": "s", **kwargs}
    rows = [event("start", ts=9000, model="gpt-start"),
            event("codex_usage", session="a", input=100, cached_input=30, output=20, model="old"),
            event("codex_usage", session="a", input=150, cached_input=50, output=40, model="new"),
            event("codex_usage", session="a", input=150, cached_input=50, output=40, model="new"),
            event("codex_usage", session="b", input=12, cached_input=2, output=4), event("codex_exit", ts=9999)]
    put(ledger, rows)
    worker = trex_usage.collect_workers(ledger, 10000)[0]
    assert worker["new_input"] == 110 and worker["output"] == 44
    put(ledger, [event("start", ts=9000, model="gpt-start"), event("codex_usage", session="a", input=99, cached_input=9, output=9),
                 event("start", ts=9990, model="gpt-new"), event("codex_usage", session="b", input=10, cached_input=2, output=4),
                 event("codex_exit", ts=9999)])
    assert trex_usage.collect_workers(ledger, 10000)[0]["new_input"] == 8
    put(ledger, [event("start", ts=9000, model="gpt-start"), event("resume", ts=9990, worker_identity={"model": "gpt-resume"})])
    assert trex_usage.collect_workers(ledger, 10000)[0]["model"] == "gpt-resume"
    put(ledger, [event("start", ts=9000, model="gpt-start"), event("resume", ts=9990, model="unknown")])
    assert trex_usage.collect_workers(ledger, 10000)[0]["model"] == "gpt-start"
    put(ledger, [event("start", ts=9990), event("codex_usage", session="a", input=1, cached_input=0, output=1, model="older"),
                 event("codex_usage", session="b", input=1, cached_input=0, output=1, model="newer")])
    assert trex_usage.collect_workers(ledger, 10000)[0]["model"] == "newer"
    put(ledger, [event("start", ts=9990), event("codex_usage", session="a", input=2, cached_input=3, output=5), event("codex_exit", ts=9999)])
    assert trex_usage.collect_workers(ledger, 10000)[0]["state"] == "no_data"


def test_agy_rounds_are_added(tmp_path):
    ledger = tmp_path / "ledger.jsonl"
    def event(kind, **kwargs): return {"event": kind, "version": "v1", "slug": "s", **kwargs}
    put(ledger, [event("start", ts=9000, model="agy-model"),
                 event("agent_usage", run=1, usage={"input_tokens": 2, "output_tokens": 5, "thinking_tokens": 40}),
                 event("agent_usage", run=2, usage={"input_tokens": 3, "output_tokens": 6}),
                 event("agent_usage", run=2, usage={"input_tokens": 4, "output_tokens": 7}),
                 event("agent_exit", ts=9999, run=2)])
    worker = trex_usage.collect_workers(ledger, 10000)[0]
    assert worker["new_input"] == 6 and worker["output"] == 12


def test_running_and_missing_usage(tmp_path):
    ledger = tmp_path / "ledger.jsonl"
    base = {"version": "v1", "slug": "s"}
    put(ledger, [{"event": "start", **base, "ts": 9990}])
    assert trex_usage.collect_workers(ledger, 10000)[0]["new_input"] is None
    put(ledger, [{"event": "start", **base, "ts": 9000}, {"event": "codex_usage", **base, "session": "a", "input": 4, "cached_input": 1, "output": 2},
                 {"event": "resume", **base, "ts": 9990}])
    worker = trex_usage.collect_workers(ledger, 10000)[0]
    assert worker["state"] == "running" and worker["new_input"] == 3
    put(ledger, [{"event": "start", **base, "ts": 9990}, {"event": "codex_exit", **base, "ts": 9999}])
    assert trex_usage.collect_workers(ledger, 10000)[0]["new_input"] is None
    put(ledger, [{"event": "start", **base, "ts": 9990, "worker_identity": "x"},
                 {"event": "start", "version": "v2", "slug": "good", "ts": 9990}, b"{", b"[]"])
    workers = trex_usage.collect_workers(ledger, 10000)
    assert next(item for item in workers if item["slug"] == "good")["state"] == "running"
    assert any(item["slug"] == "s" for item in workers)
    assert trex_usage.collect_workers(tmp_path / "none", 10000)[0] == {"kind": "worker", "version": None,
         "slug": None, "state": "no_data", "model": None, "new_input": None, "output": None}
    def one(*events):
        put(ledger, [{**base, **event} for event in events])
        found = trex_usage.collect_workers(ledger, 10000)
        assert len(found) == 1
        return found[0]["state"], found[0]["new_input"], found[0]["output"]
    usage = {"event": "codex_usage", "session": "a", "input": 4, "cached_input": 1, "output": 2}
    first = ({"event": "start", "ts": 9000}, {"event": "codex_exit", "ts": 9100}, usage)
    assert one(*first) == ("ok", 3, 2)
    assert one(*first, {"event": "resume", "ts": 9990}, usage) == ("running", 3, 2)
    assert one(*first, {"event": "resume", "ts": 9990}, {"event": "codex_exit", "ts": 9999}) == ("no_data", None, None)
    agy = {"event": "agent_usage", "run": 1, "usage": {"input_tokens": 5, "output_tokens": 6}}
    assert one({"event": "start", "ts": 9000}, agy, {"event": "agent_exit", "ts": 9100, "run": 1}) == ("ok", 5, 6)
    assert one({"event": "start", "ts": 9000}, agy, {"event": "resume", "ts": 9990},
               {"event": "agent_exit", "ts": 9999, "run": 2}) == ("no_data", None, None)
    late = 10000 + 15 * 86400
    old = [{**base, **event} for event in (*first, {"event": "resume", "ts": late - 10})]
    put(ledger, old)
    assert trex_usage.collect_workers(ledger, late)[0]["new_input"] == 3
    put(ledger, old[:-1])
    assert trex_usage.collect_workers(ledger, late) == []


def test_source_puts_tokens_on_the_right_item(tmp_path):
    repo = tmp_path / "repo"
    (repo / "bin").mkdir(parents=True)
    (repo / "scripts/lib").mkdir(parents=True)
    shutil.copyfile(ROOT / "bin/k3dm-trex-source", repo / "bin/k3dm-trex-source")
    (repo / "bin/k3dm-trex-source").chmod(0o755)
    dispatch = [{"version": "v1", "slug": "same", "agent": "codex", "role": "", "exited": False, "last_event": "start"},
                {"version": "v2", "slug": "same", "agent": "codex", "role": "", "exited": False, "last_event": "start"}]
    waiting = [{"source": "ci", "status": "waiting", "branch": "red", "action": "fix"},
               {"source": "dispatches", "status": "waiting", "version": "v3", "slug": "waiting", "action": "wait"}]
    for command, rows in (("k3dm-codex-dispatch", dispatch), ("k3dm-waiting", waiting)):
        path = repo / "bin" / command
        path.write_text("#!/usr/bin/env python3\nimport json\nprint(" + repr(json.dumps(rows)) + ")\n")
        path.chmod(0o755)
    usage = [{"kind": "limits", "read_ts": 3, "five_hour": {"state": "ok", "used": 2, "resets_ts": 9},
              "seven_day": {"state": "old", "used": 3, "resets_ts": 10}},
             {"kind": "coordinator", "state": "ok", "model": "m", "new_input": 1, "output": 2, "since_ts": 3},
             {"kind": "worker", "version": "v1", "slug": "same", "state": "running", "model": "w", "new_input": None, "output": None},
             {"kind": "worker", "version": None, "slug": "same", "state": "ok"}]
    usage_path = repo / "bin/k3dm-trex-usage"
    usage_path.write_text("#!/usr/bin/env python3\nimport json\nprint(" + repr(json.dumps(usage)) + ")\n")
    usage_path.chmod(0o755)
    def invoke():
        return subprocess.run([str(repo / "bin/k3dm-trex-source")], capture_output=True, text=True, timeout=8)
    before = invoke()
    doc = json.loads(before.stdout)
    by_id = {row["id"]: row for row in doc["items"]}
    assert by_id["dispatch/v1/same"]["tokens"]["new_input"] is None
    assert by_id["dispatch/v2/same"]["tokens"] is None
    assert all("tokens" not in by_id[key] for key in ("waiting/ci/red", "waiting/dispatch/v3/waiting"))
    assert doc["usage"]["limits"]["five_hour"]["used"] == 2
    assert doc["usage"]["coordinator"][0]["model"] == "m"
    assert "kind" not in doc["usage"]["coordinator"][0]
    usage_path.write_text("#!/bin/sh\nexit 1\n")
    failed = json.loads(invoke().stdout)
    assert any(row["id"] == "source-error/usage" for row in failed["items"])
    assert failed["usage"] == {"limits": None, "coordinator": []}
    failed_items = {row["id"]: row for row in failed["items"] if row["id"] != "source-error/usage"}
    for row in by_id.values():
        if row["id"].startswith("dispatch/"):
            row["tokens"] = None
    assert failed_items == by_id
    usage_path.unlink()
    missing = json.loads(invoke().stdout)
    assert not any(row["id"] == "source-error/usage" for row in missing["items"])
    assert missing["usage"] == {"limits": None, "coordinator": []}
    assert all(row.get("tokens") is None for row in missing["items"] if row["id"].startswith("dispatch/"))
    argfile = tmp_path / "usage-args"
    usage_path.write_text("#!/usr/bin/env python3\nimport json,sys\nopen(" + repr(str(argfile)) + ", 'w').write(' '.join(sys.argv[1:]))\nprint('[]')\n")
    usage_path.chmod(0o755)
    subprocess.run([str(repo / "bin/k3dm-trex-source"), "--offline"], capture_output=True, text=True, timeout=8)
    assert argfile.read_text() == ""
