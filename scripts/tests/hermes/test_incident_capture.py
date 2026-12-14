"""Offline contract tests for the incident evidence capture module."""

import hashlib
import json
import re
import os
import subprocess
import sys
import threading
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib"))
from hermes import incident_capture as ic
from hermes import sensors

T0 = 1797044400.0
ALLOWED = {"a.example.test", "b.example.test"}


def fail_record():
    return [{"status": "healthy", "data": {"verdict": "single-service"}}]


def sources():
    return [("reachability", lambda: {"verdict": "edge-down", "hosts": [{"host": "a.example.test", "healthy": False, "codes": ["503"]}]})]


def test_failure_schema_is_one_shape():
    ran = []
    rows = ic.collect([("tunnel_ready", lambda: {"connector_status": "ready", "ready_payload_status": 200, "ready_connections": 2}),
                       ("tunnel_ready", lambda: None),
                       ("tunnel_ready", lambda: (_ for _ in ()).throw(RuntimeError("password=hunter2 nonsense"))),
                       ("tunnel_ready", lambda: (_ for _ in ()).throw(subprocess.TimeoutExpired(["x"], 1))),
                       ("tunnel_ready", lambda: {"connector_status": "bogus"}),
                       ("reachability", lambda: (ran.append(1) or {"verdict": "ok", "evil": "x"}))], T0, ALLOWED)
    assert [r["collection_result"] for r in rows] == ["ok", "unavailable", "error", "timeout", "error", "ok"]
    assert all(set(r) == {"name", "collection_result", "observed_at", "data", "error_class"} for r in rows)
    assert rows[2]["error_class"] == "RuntimeError" and rows[2]["data"] == {}
    assert rows[4]["error_class"] == "InvalidData" and rows[5]["data"] == {"verdict": "ok"} and ran
    assert "hunter2" not in json.dumps(rows)


def test_answer_is_kept_and_junk_dropped_in_the_bundle(tmp_path, monkeypatch):
    hosts = [{"host": "a.example.test", "healthy": False, "answer": "redirect-loop", "redirects": 5},
             {"host": "b.example.test", "healthy": True, "answer": "private words", "redirects": 6},
             {"host": "a.example.test", "healthy": True, "answer": "login", "redirects": True}]
    source = [("reachability", lambda: {"verdict": "single-service", "hosts": hosts})]
    capture_id = ic.capture_once(tmp_path / "captures", T0,
                                 {"sensor": "manual", "status": "unknown", "verdict": None},
                                 source, ALLOWED)
    folder = tmp_path / "captures" / capture_id
    bundle = json.loads((folder / "bundle.json").read_text())
    reach = next(row for row in bundle["sources"] if row["name"] == "reachability")
    assert bundle["schema_version"] == 3
    assert reach["data"]["hosts"] == [
        {"host": "a.example.test", "healthy": False, "answer": "redirect-loop", "redirects": 5},
        {"host": "b.example.test", "healthy": True},
        {"host": "a.example.test", "healthy": True, "answer": "login"}]
    report = (folder / "report.md").read_text()
    assert "- a.example.test (redirect loop):" in report

    # A healthy manual capture must carry its public host rows through _capture_sources.
    import importlib.machinery
    import importlib.util
    root = Path(__file__).resolve().parents[3]
    loader = importlib.machinery.SourceFileLoader("k3dm_hermes_capture_test", str(root / "bin" / "k3dm-hermes"))
    spec = importlib.util.spec_from_loader("k3dm_hermes_capture_test", loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    healthy = {"status": "healthy", "sampled_at": "2026-12-14T00:00:00Z",
               "data": {"verdict": "ok", "hosts": [hosts[1]]}}
    assert module._capture_sources(healthy)[0][1]() == {
        "verdict": "ok", "sampled_at": "2026-12-14T00:00:00Z", "hosts": [hosts[1]]}
def test_validators_drop_unlisted_values():
    row = ic.collect([("reachability", lambda: {"verdict": "edge-down\nx", "hosts": [
        {"host": "a.example.test", "healthy": False, "codes": ["200", "20x", "503"]},
        {"host": "https://u:p@evil.example/x?y", "healthy": False}, {"host": "c.example.test", "healthy": True}],
        "failed_hosts": ["a.example.test", "https://u:p@evil.example/x?y"]})], T0, ALLOWED)[0]
    assert "verdict" not in row["data"]
    assert [x["host"] for x in row["data"]["hosts"]] == ["a.example.test", ic.UNLISTED, ic.UNLISTED]
    assert row["data"]["hosts"][0]["codes"] == ["200", "?", "503"]
    assert row["data"]["failed_hosts"] == ["a.example.test", ic.UNLISTED]
    many = ic.collect([("reachability", lambda: {"hosts": [{"host": "a.example.test", "codes": ["200"] * 12} for _ in range(25)]})], T0, ALLOWED)[0]
    assert len(many["data"]["hosts"]) == 20 and len(many["data"]["hosts"][0]["codes"]) == 10
    assert ic.collect([("reachability", lambda: {"verdict": "ok", "sampled_at": "2026-12-12T03:00:00Z"})], T0, ALLOWED)[0]["data"] == {"verdict": "ok", "sampled_at": "2026-12-12T03:00:00Z"}


def test_log_facts_counts_known_phrases_without_text(tmp_path):
    p = tmp_path / "log"
    p.write_text("old timed out line\n" + "x" * 70000 + "\nAuthorization: Bearer abc Connection Refused\nok line\nDial: connection refused\n")
    facts = ic.log_facts(p)
    assert facts["scanned_bytes"] == 65536 and facts["size_bytes"] == p.stat().st_size
    assert facts["matches"]["timed_out"] == 0 and facts["matches"]["connection_refused"] == 2
    result = ic.collect([("tunnel_log", lambda: facts)], T0, ALLOWED)[0]
    assert result["collection_result"] == "ok" and "Bearer" not in json.dumps(result) and "abc" not in json.dumps(result)
    p.write_text("Connection Refused\nCONNECTION REFUSED\nfine\n")
    assert ic.log_facts(p)["matches"]["connection_refused"] == 2 and ic.log_facts(tmp_path / "missing") is None


def test_log_facts_refuses_unsafe_paths(tmp_path, monkeypatch):
    real = tmp_path / "real"; real.write_text("connection refused")
    link = tmp_path / "link"; link.symlink_to(real)
    assert ic.log_facts(link) is None
    fifo = tmp_path / "fifo"; os.mkfifo(fifo)
    assert ic.log_facts(fifo) is None and ic.log_facts(tmp_path) is None
    mode = tmp_path / "mode"; mode.write_text("connection refused"); mode.chmod(0)
    assert ic.log_facts(mode) is None
    monkeypatch.setattr(os, "getuid", lambda: -1)
    assert ic.log_facts(real) is None
    monkeypatch.undo()
    assert ic.log_facts(real)["matches"]["connection_refused"] == 1


def test_store_writes_once_private_and_bounded(tmp_path):
    root = tmp_path / "root"
    maximal_hosts = ["a" + chr(98 + i % 20) + "x" * 245 for i in range(20)]
    assert len(maximal_hosts) == 20 and all(len(host) == 247 for host in maximal_hosts)
    allowed = set(maximal_hosts)
    max_payload = {"hosts": [{"host": host, "healthy": False, "codes": ["503"] * 10}
                              for host in maximal_hosts], "failed_hosts": maximal_hosts}
    max_sources = [("reachability", lambda: max_payload)]
    a = ic.capture_once(root, T0, {}, max_sources, allowed)
    first_path = root / a / "bundle.json"
    first_hash = hashlib.sha256(first_path.read_bytes()).hexdigest()
    first_bytes = first_path.stat().st_size
    b = ic.capture_once(root, T0, {}, max_sources, allowed)
    assert a == "cap-20261212T030000Z" and b == a + "-2"
    assert hashlib.sha256(first_path.read_bytes()).hexdigest() == first_hash
    assert first_bytes > 10000 and first_bytes < ic.MAX_BUNDLE_BYTES
    for capture_id in (a, b):
        folder = root / capture_id
        assert set(os.listdir(folder)) == {"bundle.json", "report.md"}
        assert folder.stat().st_mode & 0o777 == 0o700
        for filename in ("bundle.json", "report.md"):
            assert (folder / filename).stat().st_mode & 0o777 == 0o600
    assert root.stat().st_mode & 0o777 == 0o700
    assert json.loads(first_path.read_text())["capture_id"] == a

    threaded_root = tmp_path / "threaded"
    outcomes = []
    def run(): outcomes.append(ic.capture_once(threaded_root, T0, {}, max_sources, allowed))
    workers = [threading.Thread(target=run) for _ in range(2)]
    [worker.start() for worker in workers]
    [worker.join() for worker in workers]
    assert len(set(outcomes)) == 2
    for capture_id in outcomes:
        folder = threaded_root / capture_id
        assert set(os.listdir(folder)) == {"bundle.json", "report.md"}
        bundle = json.loads((folder / "bundle.json").read_text())
        assert bundle["capture_id"] == capture_id
        assert (folder / "report.md").stat().st_mode & 0o777 == 0o600

    small_root = tmp_path / "small"
    small_id = ic.capture_once(small_root, T0, {}, sources(), ALLOWED)
    assert set(os.listdir(small_root / small_id)) == {"bundle.json", "report.md"}
    assert json.loads((small_root / small_id / "bundle.json").read_text())["capture_id"] == small_id

def test_store_refuses_unsafe_root_every_time(tmp_path):
    good = tmp_path / "good"; good.mkdir(mode=0o700)
    link_target = tmp_path / "link-target"; link_target.mkdir(mode=0o700)
    link = tmp_path / "link"; link.symlink_to(link_target)
    with pytest.raises((OSError, ValueError)): ic.capture_once(link, T0, {}, sources(), ALLOWED)
    with pytest.raises((OSError, ValueError)): ic.prune(link, T0)
    assert list(link_target.iterdir()) == []

    bad = tmp_path / "bad"; bad.mkdir(mode=0o700); bad.chmod(0o770)
    with pytest.raises(ValueError): ic.capture_once(bad, T0, {}, sources(), ALLOWED)
    with pytest.raises(ValueError): ic.prune(bad, T0)
    assert bad.stat().st_mode & 0o777 == 0o770 and list(bad.iterdir()) == []

    first_root = tmp_path / "replace-root"
    first_id = ic.capture_once(first_root, T0, {}, sources(), ALLOWED)
    first_file = first_root / first_id / "bundle.json"
    original = first_file.read_bytes()
    moved_root = tmp_path / "moved-root"
    first_root.rename(moved_root)
    replacement_target = tmp_path / "replacement-target"; replacement_target.mkdir(mode=0o700)
    first_root.symlink_to(replacement_target)
    moved_file = moved_root / first_id / "bundle.json"
    with pytest.raises((OSError, ValueError)):
        ic.capture_once(first_root, T0 + 1, {}, sources(), ALLOWED)
    assert moved_file.read_bytes() == original and list(replacement_target.iterdir()) == []

    crowded = tmp_path / "crowded"; crowded.mkdir(mode=0o700)
    base = "cap-20261212T030000Z"
    for n in range(1, 100):
        name = base if n == 1 else f"{base}-{n}"
        (crowded / name).mkdir()
    with pytest.raises(ValueError): ic.capture_once(crowded, T0, {}, sources(), ALLOWED)
    assert len(os.listdir(crowded)) == 99
    assert all(not list((crowded / name).iterdir()) for name in os.listdir(crowded))

    missing = tmp_path / "missing"
    ic.capture_once(missing, T0, {}, sources(), ALLOWED)
    assert missing.stat().st_mode & 0o777 == 0o700 and ic.prune(tmp_path / "absent", T0) == []

def test_prune_by_parsed_time_count_and_age(tmp_path):
    root = tmp_path / "root"; root.mkdir(mode=0o700)
    for n in range(1, 13): (root / ("cap-20261212T020000Z" if n == 1 else f"cap-20261212T020000Z-{n}")).mkdir()
    removed = ic.prune(root, T0, keep=3)
    assert set(os.listdir(root)) == {"cap-20261212T020000Z-10", "cap-20261212T020000Z-11", "cap-20261212T020000Z-12"}
    assert len(removed) == 9

    second = tmp_path / "second"; second.mkdir(mode=0o700)
    old = second / "cap-20261127T030000Z"; old.mkdir()
    recent = second / "cap-20261129T030000Z"; recent.mkdir()
    notes = second / "notes"; notes.mkdir(); (notes / "keep.txt").write_text("notes")
    bad_name = second / "cap-bad"; bad_name.mkdir(); (bad_name / "keep.txt").write_text("bad")
    plain = second / "cap-20261101T000000Z-77"; plain.write_text("plain")
    symlink_target = second / "symlink-target"; symlink_target.mkdir()
    (symlink_target / "keep.txt").write_text("keep")
    symlink = second / "cap-20261101T000001Z"; symlink.symlink_to(symlink_target, target_is_directory=True)
    clutter = second / "cap-20261101T000002Z"; clutter.mkdir()
    (clutter / "bundle.json").write_text("bundle"); (clutter / "x.txt").write_text("extra")
    removed = ic.prune(second, T0)
    assert removed == [old.name]
    assert not old.exists() and recent.is_dir()
    assert (notes / "keep.txt").read_text() == "notes"
    assert (bad_name / "keep.txt").read_text() == "bad"
    assert plain.read_text() == "plain"
    assert symlink.is_symlink() and (symlink_target / "keep.txt").read_text() == "keep"
    assert (clutter / "bundle.json").read_text() == "bundle" and (clutter / "x.txt").read_text() == "extra"

    control = tmp_path / "control"; control.mkdir(mode=0o700)
    for name in ("cap-20261212T020000Z", "cap-20261212T020000Z-2", "cap-20261212T020000Z-3"):
        (control / name).mkdir()
    assert ic.prune(control, T0) == [] and len(os.listdir(control)) == 3

def test_advisory_prunes_after_capture_and_daily(tmp_path):
    env = {"K3DM_HERMES_INCIDENT_CAPTURE_ENABLED": "1"}
    root = tmp_path / "root"; root.mkdir(mode=0o700)
    existing = [f"cap-20261211T0300{n:02d}Z" for n in range(1, 21)]
    for name in existing: (root / name).mkdir()
    state = {"incident_capture": {"last_prune_at": T0 - 10}}
    assert ic.capture_advisory(fail_record(), state, T0, sources, root, env, ALLOWED) == "captured"
    capture_id = next(name for name in os.listdir(root) if name not in existing)
    assert len(os.listdir(root)) == 20
    assert (root / capture_id).is_dir() and existing[0] not in os.listdir(root)

    daily = tmp_path / "daily"; daily.mkdir(mode=0o700)
    for n in range(1, 26): (daily / f"cap-20261211T0300{n:02d}Z").mkdir()
    state = {"incident_capture": {"last_prune_at": T0 - ic.PRUNE_INTERVAL_SECONDS - 1}}
    assert ic.capture_advisory([{"status": "healthy", "data": {"verdict": "ok"}}], state, T0, sources, daily, env, ALLOWED) == "idle"
    assert len(os.listdir(daily)) == 20 and state["incident_capture"]["last_prune_at"] == T0
    fresh = tmp_path / "fresh"; fresh.mkdir(mode=0o700)
    for n in range(1, 26): (fresh / f"cap-20261211T0300{n:02d}Z").mkdir()
    state = {"incident_capture": {"last_prune_at": T0 - 10}}
    ic.capture_advisory([{"status": "healthy", "data": {"verdict": "ok"}}], state, T0, sources, fresh, env, ALLOWED)
    assert len(os.listdir(fresh)) == 25

def test_advisory_trigger_and_budget(tmp_path):
    env = {"K3DM_HERMES_INCIDENT_CAPTURE_ENABLED": "1"}
    root = tmp_path / "r1"; state = {}; factory_calls = []
    def factory():
        factory_calls.append(1)
        return sources()
    def attempt(offset):
        return ic.capture_advisory(fail_record(), state, T0 + offset, factory, root, env, ALLOWED)
    assert attempt(0) == "captured"
    first_id = state["incident_capture"]["incident_id"]
    assert attempt(60) == "already" and len(factory_calls) == 1
    assert attempt(900) == "captured" and attempt(1800) == "captured" and attempt(2700) == "budget"
    bundles = [json.loads(path.read_text()) for path in sorted(root.glob("cap-*/bundle.json"))]
    assert [bundle["capture_number"] for bundle in bundles] == [1, 2, 3]
    assert all(bundle["incident_id"] == first_id for bundle in bundles)
    assert bundles[0]["capture_id"] == first_id

    ok_record = [{"status": "healthy", "data": {"verdict": "ok"}}]
    assert ic.capture_advisory(ok_record, {}, T0, sources, tmp_path / "r2", env, ALLOWED) == "idle"
    unknown_factory_calls = []
    unknown = [{"status": "unknown", "data": {}}]
    unknown_state = {"incident_capture": {"active": True, "captures": 1, "last_capture_at": T0, "last_prune_at": T0}}
    before = json.dumps(unknown_state, sort_keys=True)
    def forbidden_factory():
        unknown_factory_calls.append(1)
        return sources()
    assert ic.capture_advisory(unknown, unknown_state, T0 + 5, forbidden_factory, tmp_path / "r2-unknown", env, ALLOWED) == "idle"
    assert not unknown_factory_calls and json.dumps(unknown_state, sort_keys=True) == before

    third_root = tmp_path / "r3"; third_state = {}
    assert ic.capture_advisory(fail_record(), third_state, T0, sources, third_root, env, ALLOWED) == "captured"
    incident = third_state["incident_capture"]["incident_id"]
    assert ic.capture_advisory(unknown, third_state, T0 + 100, forbidden_factory, third_root, env, ALLOWED) == "idle"
    assert ic.capture_advisory(fail_record(), third_state, T0 + 7300, sources, third_root, env, ALLOWED) == "captured"
    assert third_state["incident_capture"]["captures"] == 2
    assert third_state["incident_capture"]["incident_id"] == incident
    assert third_state["incident_capture"].get("ok_since") is None

def test_advisory_clear_cooldown_resume(tmp_path):
    state = {}; root = tmp_path / "root"; env = {"K3DM_HERMES_INCIDENT_CAPTURE_ENABLED": "1"}
    def call(record, offset): return ic.capture_advisory(record, state, T0 + offset, sources, root, env, ALLOWED)
    unknown = [{"status": "unknown", "data": {}}]
    ok = [{"status": "healthy", "data": {"verdict": "ok"}}]
    assert call(fail_record(), 0) == "captured"
    first_incident = state["incident_capture"]["incident_id"]
    assert call(ok, 300) == "idle"
    assert call(unknown, 400) == "idle"
    assert call(fail_record(), 500) == "already"
    assert call(fail_record(), 1000) == "captured"
    assert state["incident_capture"]["incident_id"] == first_incident
    assert state["incident_capture"]["captures"] == 2
    assert call(ok, 1100) == "idle" and call(ok, 1400) == "idle"
    copy = {"incident_capture": state["incident_capture"].copy()}
    assert ic.capture_advisory(fail_record(), copy, T0 + 4699, sources, root, env, ALLOWED) == "captured"
    assert copy["incident_capture"]["incident_id"] == first_incident
    assert copy["incident_capture"]["captures"] == 3
    assert call(fail_record(), 4700) == "captured"
    assert state["incident_capture"]["incident_id"] != first_incident
    assert state["incident_capture"]["captures"] == 1


def real_reachability(verdict):
    payload = {"verdict": verdict, "hosts": []}
    code = 0 if verdict == "ok" else 2
    return sensors.reachability(lambda *_args: (code, json.dumps(payload)), {},
                                allowed_hosts=ALLOWED)


def test_separate_outages_each_get_their_own_capture(tmp_path):
    env = {"K3DM_HERMES_INCIDENT_CAPTURE_ENABLED": "1"}
    root = tmp_path / "scratch-captures"
    assert root.parent == tmp_path and not root.exists()
    state = {}
    sensor_state = {}
    incident_ids = []
    for day in range(6):
        start = T0 + day * 86400
        for offset, verdict in ((0, "edge-down"), (300, "ok"), (600, "ok"), (7200, "ok")):
            reading = sensors.reachability(
                lambda *_args, v=verdict: (0 if v == "ok" else 2,
                                            json.dumps({"verdict": v, "hosts": []})),
                sensor_state, allowed_hosts=ALLOWED)
            result = ic.capture_advisory([reading], state, start + offset, sources,
                                         root, env, ALLOWED)
            if offset == 0:
                assert result == "captured"
                incident_ids.append(state["incident_capture"]["incident_id"])
    assert len(set(incident_ids)) == 6
    assert len(list(root.glob("cap-*/bundle.json"))) == 6


def test_healthy_reading_from_the_real_sensor_starts_the_cooldown(tmp_path):
    env = {"K3DM_HERMES_INCIDENT_CAPTURE_ENABLED": "1"}
    root = tmp_path / "scratch-captures"
    assert root.parent == tmp_path and not root.exists()

    def run_boundary(failure_offset):
        state = {}
        assert ic.capture_advisory([real_reachability("edge-down")], state, T0,
                                  sources, root, env, ALLOWED) == "captured"
        first_id = state["incident_capture"]["incident_id"]
        healthy_at = T0 + 300
        healthy = real_reachability("ok")
        assert ic.capture_advisory([healthy], state, healthy_at, sources, root, env,
                                  ALLOWED) == "idle"
        assert state["incident_capture"]["ok_since"] == healthy_at
        result = ic.capture_advisory([real_reachability("edge-down")], state,
                                     T0 + failure_offset, sources, root, env, ALLOWED)
        return result, first_id, state["incident_capture"]["incident_id"]

    result, old_id, same_id = run_boundary(300 + 3599)
    assert result == "captured" and same_id == old_id
    result, old_id, new_id = run_boundary(300 + 3600)
    assert result == "captured" and new_id != old_id

@pytest.mark.parametrize("case", ["factory", "root_file", "capture_list", "captures_string", "nan_time", "records_none", "missing_status", "state_none"])
def test_advisory_never_raises_and_failures_count(tmp_path, case):
    env = {"K3DM_HERMES_INCIDENT_CAPTURE_ENABLED": "1"}
    state = {}; records = fail_record(); factory = sources; root = tmp_path / "root"
    if case == "factory":
        factory = lambda: (_ for _ in ()).throw(RuntimeError("ignored message"))
        expected = "error"
    elif case == "root_file":
        root.write_text("x")
        expected = "error"
    elif case == "capture_list":
        state = {"incident_capture": []}
        expected = "captured"
    elif case == "captures_string":
        state = {"incident_capture": {"active": "yes", "captures": "3"}}
        expected = "captured"
    elif case == "nan_time":
        state = {"incident_capture": {"active": True, "incident_id": "cap-20261212T020000Z", "last_capture_at": float("nan")}}
        expected = "captured"
    elif case == "records_none":
        records = None
        expected = "idle"
    elif case == "missing_status":
        records = [{"data": {"verdict": "single-service"}}]
        expected = "idle"
    else:
        state = None
        expected = "error"
    result = ic.capture_advisory(records, state, T0, factory, root, env, ALLOWED)
    assert result == expected
    if case in ("factory", "root_file"):
        warning = state["incident_capture"].get("warning")
        assert isinstance(warning, str) and re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]{0,63}", warning)
        def retry(offset):
            return ic.capture_advisory(records, state, T0 + offset, factory, root, env, ALLOWED)
        assert retry(60) == "already"
        assert retry(900) == "error" and retry(1800) == "error" and retry(2700) == "budget"

def test_warning_clears_after_success(tmp_path):
    state = {}; env = {"K3DM_HERMES_INCIDENT_CAPTURE_ENABLED": "1"}; root = tmp_path / "root"
    assert ic.capture_advisory(fail_record(), state, T0, lambda: (_ for _ in ()).throw(RuntimeError()), root, env, ALLOWED) == "error"
    assert state["incident_capture"]["warning"] == "RuntimeError"
    assert ic.capture_advisory(fail_record(), state, T0 + 900, sources, root, env, ALLOWED) == "captured"
    assert "warning" not in state["incident_capture"]


def test_disabled_and_no_side_effects(tmp_path, monkeypatch):
    state = {}; root = tmp_path / "root"; calls = []
    def factory():
        calls.append(1)
        return sources()
    before = json.dumps(state, sort_keys=True)
    assert ic.capture_advisory(fail_record(), state, T0, factory, root, {"K3DM_HERMES_INCIDENT_CAPTURE_ENABLED": "0"}, ALLOWED) == "disabled"
    assert not calls and json.dumps(state, sort_keys=True) == before and not root.exists()
    assert ic.capture_advisory(fail_record(), state, T0, factory, root, {"K3DM_HERMES_INCIDENT_CAPTURE_ENABLED": "1"}, ALLOWED) == "captured"
    assert calls
    monkeypatch.setattr(subprocess, "run", lambda *a, **k: (_ for _ in ()).throw(AssertionError()))
    monkeypatch.setattr(subprocess, "Popen", lambda *a, **k: (_ for _ in ()).throw(AssertionError()))
    monkeypatch.setattr(os, "system", lambda *a, **k: (_ for _ in ()).throw(AssertionError()))
    import socket
    monkeypatch.setattr(socket, "socket", lambda *a, **k: (_ for _ in ()).throw(AssertionError()))
    guarded_root = tmp_path / "guarded"
    capture_id = ic.capture_once(guarded_root, T0, {}, sources(), ALLOWED)
    assert set(os.listdir(guarded_root / capture_id)) == {"bundle.json", "report.md"}
    assert ic.prune(guarded_root, T0) == []
    data = ic.collect([("reachability", lambda: subprocess.run(["not-real"]))], T0, ALLOWED)
    assert data[0]["collection_result"] == "error" and data[0]["error_class"] == "AssertionError"

def test_post_write_prune_failure_reaches_state(tmp_path, monkeypatch):
    root = tmp_path / "root"; root.mkdir(mode=0o700); state = {"incident_capture": {"last_prune_at": T0 - 10}}
    for n in range(1, 21): (root / f"cap-20261211T0300{n:02d}Z").mkdir()
    monkeypatch.setattr(ic, "prune", lambda *a, **k: (_ for _ in ()).throw(OSError()))
    assert ic.capture_advisory(fail_record(), state, T0, sources, root, {"K3DM_HERMES_INCIDENT_CAPTURE_ENABLED": "1"}, ALLOWED) == "captured"
    assert state["incident_capture"]["prune_warning"] == "OSError"
    assert len(os.listdir(root)) == 21
    monkeypatch.undo()
    assert ic.capture_advisory(fail_record(), state, T0 + 900, sources, root, {"K3DM_HERMES_INCIDENT_CAPTURE_ENABLED": "1"}, ALLOWED) == "captured"
    assert "prune_warning" not in state["incident_capture"] and len(os.listdir(root)) == 20


def test_bundle_and_report_carry_causes_and_drop_unlisted_values(monkeypatch, tmp_path):
    hosts = [{"host": "listed.example.test", "healthy": False}]
    local_rows = [{"host": "secret.example.test", "code": "200", "exit_status": 0,
                   "transport_result": "answered"},
                  {"host": "listed.example.test", "code": "abcd", "exit_status": 0,
                   "transport_result": "private error", "text": "private error"}]
    local_rows.extend({"host": "listed.example.test", "code": "200", "exit_status": 0,
                       "transport_result": "answered"} for _ in range(23))
    raw_sources = [
        ("reachability", {"verdict": "single-service", "hosts": hosts}),
        ("local_origins", {"hosts": local_rows}),
        ("app_api", {"exit_status": 0, "transport_result": "answered", "stderr": "private"}),
        ("app_workloads", {"exit_status": 0, "transport_result": "answered", "total": 100001,
                            "not_ready": 0, "text": "private"}),
        ("app_workloads", {"exit_status": 0, "transport_result": "answered", "total": True,
                            "not_ready": 0}),
        ("app_workloads", {"exit_status": 0, "transport_result": "answered", "total": 1,
                            "not_ready": -1}),
        ("app_workloads", {"exit_status": 0, "transport_result": "private error", "total": 100000,
                            "not_ready": 0}),
    ]
    bundle = ic.build_bundle("cap-20261214T000000Z", "cap-20261214T000000Z", 1,
                             {"sensor": "manual", "status": "unknown", "verdict": None},
                             ic.collect([(name, lambda data=data: data) for name, data in raw_sources],
                                        1797206400, {"listed.example.test"}), 1797206400)
    assert bundle["schema_version"] == 3 and bundle["scope"] == "some_sites"
    assert len(bundle["findings"]) == 7  # agent-audit: allow assert-removed schema 3 has seven causes
    rows_by_name = {}
    for row in bundle["sources"]:
        rows_by_name.setdefault(row["name"], []).append(row["data"])
    assert rows_by_name["app_api"] == [{"exit_status": 0, "transport_result": "answered"}]
    assert rows_by_name["app_workloads"] == [
        {"exit_status": 0, "transport_result": "answered", "not_ready": 0},
        {"exit_status": 0, "transport_result": "answered", "not_ready": 0},
        {"exit_status": 0, "transport_result": "answered", "total": 1},
        {"exit_status": 0, "total": 100000, "not_ready": 0}]
    local_data = rows_by_name["local_origins"][0]
    assert len(local_data["hosts"]) == 20
    assert local_data["hosts"][0] == {"host": "<unlisted>", "code": "200", "exit_status": 0,
                                      "transport_result": "answered"}
    assert local_data["hosts"][1] == {"host": "listed.example.test", "code": "?", "exit_status": 0}
    assert "secret.example.test" not in str(bundle) and "private error" not in str(bundle)

    report_sources = ic.collect([("reachability", lambda: {"verdict": "single-service",
        "hosts": [{"host": "listed.example.test", "healthy": False}]})], 1797206400,
        {"listed.example.test"})
    report_bundle = ic.build_bundle("cap-20261214T000002Z", "cap-20261214T000002Z", 1,
        {"sensor": "manual", "status": "unknown", "verdict": None}, report_sources, 1797206400)
    report = ic.render_report(report_bundle)
    expected_report_end = ("## Likely causes\nScope: some_sites\n"
        "- check_missing: contradicted\n"
        "- tunnel_or_edge: insufficient_evidence (not checked: local_origins, tunnel_ready)\n"
        "- service_behind: insufficient_evidence (not checked: local_origins)\n"
        "- app_cluster_unreachable: insufficient_evidence (not checked: app_api)\n"
        "- app_not_ready: insufficient_evidence (not checked: app_workloads)\n"
        "- redirect_loop: insufficient_evidence\n"
        "- login_only: insufficient_evidence\n")
    assert report.endswith(expected_report_end)
    assert report.index("- reachability: ok") < report.index("## Likely causes")
    schema_one = dict(report_bundle, schema_version=1)
    schema_one.pop("scope")
    schema_one.pop("findings")
    assert "Scope: unknown" in ic.render_report(schema_one)

    monkeypatch.setattr("hermes.incident_classify.classify", lambda _bundle: (_ for _ in ()).throw(RuntimeError()))
    root = tmp_path / "captures"
    capture_id = ic.capture_once(root, 1797206400,
        {"sensor": "manual", "status": "unknown", "verdict": None},
        [("reachability", lambda: {"verdict": "ok", "hosts": []})],
        {"listed.example.test"})
    capture_dir = root / capture_id
    assert (capture_dir / "bundle.json").is_file() and (capture_dir / "report.md").is_file()
    saved = json.loads((capture_dir / "bundle.json").read_text())
    assert saved["findings"] == [] and saved["scope"] == "unknown"


@pytest.mark.parametrize("initial, offsets, expected", [
    ({"captures": -2}, [0, 900, 1800, 2700], ["captured", "captured", "captured", "budget"]),
    ({"captures": 99}, [0], ["budget"]),
    ({"last_capture_at": -5.0, "captures": 1}, [0, 60], ["captured", "already"]),
    ({"last_capture_at": T0 + 10**9, "captures": 1}, [0, 60], ["captured", "already"]),
    ({"incident_id": "../x"}, [0], ["captured"]),
    ({"ok_since": "never"}, [0], ["captured"]),
])
def test_advisory_repairs_invalid_persisted_counters(tmp_path, monkeypatch, initial, offsets, expected):
    env = {"K3DM_HERMES_INCIDENT_CAPTURE_ENABLED": "1"}
    state = {"incident_capture": {"active": True, "incident_id": "cap-20261212T020000Z", **initial}}
    root = tmp_path / "root"
    original_capture = ic.capture_once
    seen_incidents = []
    def capture_spy(*args, **kwargs):
        seen_incidents.append(args[5])
        return original_capture(*args, **kwargs)
    monkeypatch.setattr(ic, "capture_once", capture_spy)
    actual = [ic.capture_advisory(fail_record(), state, T0 + offset, sources, root, env, ALLOWED) for offset in offsets]
    assert actual == expected
    if "incident_id" in initial:
        expected_id = ic._capture_name(T0)
        assert seen_incidents == [expected_id]
        capture_dir = root / expected_id
        bundle = json.loads((capture_dir / "bundle.json").read_text())
        assert bundle["incident_id"] == capture_dir.name