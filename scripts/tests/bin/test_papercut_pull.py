import base64
import datetime
import json
import os
import stat
import subprocess
import sys
import threading
import time
from types import SimpleNamespace
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
sys.path.insert(0, str(ROOT / "bin"))
import importlib.util
from importlib.machinery import SourceFileLoader
spec = importlib.util.spec_from_file_location("papercut_pull", ROOT / "bin" / "k3dm-papercut-pull", loader=SourceFileLoader("papercut_pull", str(ROOT / "bin" / "k3dm-papercut-pull")))
pull = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pull)


def _assert_target(path):
    assert path.exists()
    assert path.is_dir()
    assert path.resolve().is_relative_to(path.parent.resolve())


def _executable(path, source):
    path.write_text(source)
    path.chmod(0o755)
    assert path.is_file()
    assert os.access(path, os.X_OK)
    return path


def _ssh_stub(tmp_path, output=b"", exit_code=0, name="ssh"):
    encoded = base64.b64encode(output).decode("ascii")
    source = (
        "#!" + sys.executable + "\n"
        "import base64, sys\n"
        "sys.stdout.buffer.write(base64.b64decode(" + repr(encoded) + "))\n"
        "sys.stdout.buffer.flush()\n"
        "sys.exit(" + str(int(exit_code)) + ")\n"
    )
    return _executable(tmp_path / name, source)


def _osascript_stub(tmp_path, *, exit_code=0, name="osascript", args_path=None, calls_path=None):
    args_path = args_path or tmp_path / (name + ".args.jsonl")
    calls_path = calls_path or tmp_path / (name + ".calls")
    source = (
        "#!" + sys.executable + "\n"
        "import json, sys\n"
        "open(" + repr(str(calls_path)) + ", 'a', encoding='utf-8').write('called\\n')\n"
        "open(" + repr(str(args_path)) + ", 'a', encoding='utf-8').write(json.dumps(sys.argv[1:]) + '\\n')\n"
        "sys.exit(" + str(int(exit_code)) + ")\n"
    )
    return _executable(tmp_path / name, source), args_path, calls_path


def _env(tmp_path, store, ssh, osa, **extra):
    _assert_target(tmp_path)
    home = tmp_path / "home"
    home.mkdir(exist_ok=True)
    assert home.is_dir()
    env = {
        "HOME": str(home),
        "K3DM_PAPERCUT_DIR": str(store),
        "K3DM_SSH_BIN": str(ssh),
        "K3DM_OSASCRIPT_BIN": str(osa),
    }
    env.update(extra)
    return env


def _note(note_id, text, now):
    stamp = datetime.datetime.fromtimestamp(now, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    return {"v": 1, "id": note_id, "ts": stamp, "text": text}


def _tree_snapshot(root):
    """Map every name to mode, mtime and bytes (or symlink target) without following links."""
    assert root.is_dir()
    entries = [root, *sorted(root.rglob("*"), key=lambda path: str(path))]
    snapshot = {}
    for path in entries:
        info = path.lstat()
        if stat.S_ISLNK(info.st_mode):
            content = ("symlink", os.readlink(path))
        elif stat.S_ISREG(info.st_mode):
            content = ("file", path.read_bytes())
        else:
            content = ("other", None)
        name = "." if path == root else str(path.relative_to(root))
        snapshot[name] = (stat.S_IMODE(info.st_mode), info.st_mtime_ns, content)
    return snapshot


def _rows(path):
    return [json.loads(line) for line in path.read_text().splitlines()]


def _seed_store(store, now, note_id="fedcba9876543210"):
    store.mkdir(mode=0o700)
    assert store.is_dir()
    assert pull.papercut_notes.add_note("existing laptop note", store, now)
    assert (store / "notes.jsonl").is_file()
    assert _rows(store / "notes.jsonl")[0]["id"] != note_id


def test_pull_argv_and_host_rules(tmp_path, capsys):
    _assert_target(tmp_path)
    store = tmp_path / "store"
    ran = tmp_path / "ssh-ran"
    argv_path = tmp_path / "ssh-argv.json"
    ssh = _executable(tmp_path / "ssh-check", "#!" + sys.executable + "\nimport json, pathlib, sys\npathlib.Path(" + repr(str(ran)) + ").write_text('called')\npathlib.Path(" + repr(str(argv_path)) + ").write_text(json.dumps(sys.argv[1:]))\n")
    osa, _, _ = _osascript_stub(tmp_path)
    env = _env(tmp_path, store, ssh, osa)

    assert pull.main([], now=1800000000, environ=env) == 0
    assert capsys.readouterr().out.strip() == "no hub host set"
    for bad in ("-oProxyCommand=x", "a b", "h;x", "hub.example\n", "", "x" * 300):
        option = ["--host=" + bad] if bad.startswith("-") else ["--host", bad]
        assert pull.main(option, now=1800000000, environ=env) == 2
    assert not ran.exists()
    assert not argv_path.exists()

    assert pull.main(["--host", "hub.example"], now=1800000000, environ=env) == 0
    assert ran.read_text() == "called"
    assert json.loads(argv_path.read_text()) == [
        "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "-o", "StrictHostKeyChecking=yes",
        "-o", "ForwardAgent=no", "-o", "ClearAllForwardings=yes", "-T", "--", "hub.example", pull.REMOTE,
    ]
    assert not store.exists()


def test_pull_validates_merges_and_bounds(tmp_path, capsys):
    _assert_target(tmp_path)
    now = int(datetime.datetime(2026, 1, 2, 3, 4, 5, tzinfo=datetime.timezone.utc).timestamp())
    store = tmp_path / "store"
    assert not store.exists()
    unstable = 'a' * 285 + ' password="sample"'
    boundary_text = pull.papercut_notes.clean_note(unstable)
    assert boundary_text
    assert pull.papercut_notes.clean_note(boundary_text) == boundary_text
    good_one = _note("0123456789abcdef", boundary_text, now)
    good_two = _note("7123456789abcdef", "second valid note", now)
    token = "gh" + "p_" + "madeupword123456789"
    bad_lines = [
        json.dumps(dict(good_one, id="1123456789abcdef", v=2)),
        json.dumps(dict(good_one, id="2123456789abcde")),
        json.dumps(dict(good_one, id="3123456789abcdef", ts="2026-12-12")),
        json.dumps(dict(good_one, id="4123456789abcdef", extra="no")),
        json.dumps(dict(good_one, id="5123456789abcdef", text="x" * 301)),
        json.dumps(dict(good_one, id="6123456789abcdef", text=token)),
        json.dumps(dict(good_one, id="8123456789abcdef", ts="2026-1-2T3:4:5Z")),
        "not-json",
        json.dumps(["not", "a note"]),
    ]
    payload = "\n".join([json.dumps(good_one), *bad_lines, json.dumps(good_two)]) + "\n"
    ssh = _ssh_stub(tmp_path, payload.encode("utf-8"))
    osa, _, _ = _osascript_stub(tmp_path)
    env = _env(tmp_path, store, ssh, osa)
    assert pull.main(["--host", "hub.example"], now=now, environ=env) == 0
    assert capsys.readouterr().out.strip() == "pulled 11, 2 new"
    actual = _rows(store / "notes.jsonl")
    assert len(actual) == 2
    assert {row["id"] for row in actual} == {good_one["id"], good_two["id"]}
    assert all(set(row) == {"v", "id", "ts", "text"} for row in actual)
    assert token.encode() not in b"".join(path.read_bytes() for path in store.rglob("*") if path.is_file())

    assert pull.main(["--host", "hub.example"], now=now, environ=env) == 0
    assert capsys.readouterr().out.strip() == "pulled 11, 0 new"
    assert len(_rows(store / "notes.jsonl")) == 2

    isolated = tmp_path / "isolated-store"
    assert not isolated.exists()
    unclean = _note("abcdef0123456789", token, now)
    token_ssh = _ssh_stub(tmp_path, (json.dumps(unclean) + "\n").encode())
    token_env = _env(tmp_path, isolated, token_ssh, osa)
    assert pull.main(["--host", "hub.example"], now=now, environ=token_env) == 0
    assert "0 new" in capsys.readouterr().out
    assert not isolated.exists() or not (isolated / "notes.jsonl").exists() or (isolated / "notes.jsonl").read_bytes() == b""
    if isolated.exists():
        assert token.encode() not in b"".join(path.read_bytes() for path in isolated.rglob("*") if path.is_file())

    bounded = tmp_path / "bounded-store"
    many = [_note("{:016x}".format(index + 1), "note {}".format(index), now - (250 - index)) for index in range(250)]
    many_ssh = _ssh_stub(tmp_path, ("\n".join(json.dumps(row) for row in many) + "\n").encode(), name="ssh-250")
    many_env = _env(tmp_path, bounded, many_ssh, osa)
    assert pull.main(["--host", "hub.example"], now=now, environ=many_env) == 0
    assert capsys.readouterr().out.strip() == "pulled 200, 200 new"
    kept = _rows(bounded / "notes.jsonl")
    assert len(kept) == 200
    assert {row["id"] for row in kept} == {row["id"] for row in many[:200]}

    control_store = tmp_path / "control-store"
    control_notes = [_note("{:016x}".format(900 + index), "control {}".format(index), now) for index in range(3)]
    control_ssh = _ssh_stub(tmp_path, ("\n".join(json.dumps(row) for row in control_notes) + "\n").encode(), name="ssh-three")
    control_env = _env(tmp_path, control_store, control_ssh, osa)
    assert pull.main(["--host", "hub.example"], now=now, environ=control_env) == 0
    assert capsys.readouterr().out.strip() == "pulled 3, 3 new"
    assert {row["id"] for row in _rows(control_store / "notes.jsonl")} == {row["id"] for row in control_notes}

    oversized_store = tmp_path / "oversized-store"
    oversized_note = _note("8123012301230123", "good note before filler", now)
    oversized_line = (json.dumps(oversized_note) + "\n").encode()
    oversized_payload = oversized_line
    while len(oversized_payload) <= pull.MAX_PULL_BYTES:
        oversized_payload += b"filler line\n"
    assert len(oversized_payload) > pull.MAX_PULL_BYTES
    huge_ssh = _ssh_stub(tmp_path, oversized_payload, name="ssh-oversized-exits")
    huge_env = _env(tmp_path, oversized_store, huge_ssh, osa, K3DM_PULL_TIMEOUT="30")
    assert pull.main(["--host", "hub.example"], now=now, environ=huge_env) == 0
    assert capsys.readouterr().out.strip() == "hub unreachable"
    assert not oversized_store.exists()

    sleeping_script = (
        "#!" + sys.executable + "\nimport os, sys\n"
        "sys.stdout.buffer.write(" + repr(oversized_payload) + ")\n"
        "sys.stdout.buffer.flush()\nos.execl('/bin/sleep', 'sleep', '30')\n"
    )
    sleeping_ssh = _executable(tmp_path / "ssh-oversized-sleeps", sleeping_script)
    sleeping_store = tmp_path / "oversized-sleep-store"
    sleeping_env = _env(tmp_path, sleeping_store, sleeping_ssh, osa, K3DM_PULL_TIMEOUT="30")
    started = time.monotonic()
    assert pull.main(["--host", "hub.example"], now=now, environ=sleeping_env) == 0
    elapsed = time.monotonic() - started
    assert capsys.readouterr().out.strip() == "hub unreachable"
    assert elapsed < 5
    assert not sleeping_store.exists()


def test_pull_failure_dry_run_and_file_modes(tmp_path, monkeypatch, capsys):
    _assert_target(tmp_path)
    now = 1800000000
    good_note_id = "fedcba9876543210"
    good_line = (json.dumps(_note(good_note_id, "printed before failure", now)) + "\n").encode()
    osa, _, osa_calls = _osascript_stub(tmp_path, name="osascript-unused")

    probe = tmp_path / "snapshot-probe"
    probe.write_text("before")
    first_snapshot = _tree_snapshot(tmp_path)
    probe.write_text("after")
    assert _tree_snapshot(tmp_path) != first_snapshot
    probe.unlink()

    for state in ("absent", "existing"):
        for failure in ("nonzero", "timeout", "spawn"):
            store = tmp_path / (state + "-" + failure + "-store")
            if state == "existing":
                _seed_store(store, now)
            else:
                assert not store.exists()
            if failure == "nonzero":
                ssh = _ssh_stub(tmp_path, good_line, exit_code=255, name="ssh-" + state + "-nonzero")
            elif failure == "timeout":
                ssh = _executable(tmp_path / ("ssh-" + state + "-timeout"), "#!" + sys.executable + "\nimport os\nos.execl('/bin/sleep', 'sleep', '30')\n")
            else:
                ssh = tmp_path / ("missing-ssh-" + state)
                assert not ssh.exists()
            env = _env(tmp_path, store, ssh, osa, K3DM_PULL_TIMEOUT="0.05")
            before = _tree_snapshot(tmp_path)
            started = time.monotonic()
            assert pull.main(["--host", "hub.example"], now=now, environ=env) == 0
            elapsed = time.monotonic() - started
            assert capsys.readouterr().out.strip() == "hub unreachable"
            assert elapsed < 2
            assert _tree_snapshot(tmp_path) == before
            if state == "absent":
                assert not store.exists()
            else:
                assert store.is_dir()
                assert (store / "notes.jsonl").is_file()

    for state in ("absent", "existing"):
        store = tmp_path / ("dry-" + state + "-store")
        if state == "existing":
            store.mkdir(mode=0o700)
            assert store.is_dir()
            already_there = _note(good_note_id, "already on laptop", now)
            assert pull.papercut_notes.store_notes(store, [already_there], now) == 1
        else:
            assert not store.exists()
        dry_notes = [
            _note(good_note_id, "already on laptop", now),
            _note("efedcba987654321", "new from hub", now),
        ]
        dry_payload = ("\n".join(json.dumps(row) for row in dry_notes) + "\n").encode()
        ssh = _ssh_stub(tmp_path, dry_payload, name="ssh-dry-" + state)
        env = _env(tmp_path, store, ssh, osa, K3DM_PULL_TIMEOUT="1")
        before = _tree_snapshot(tmp_path)
        assert pull.main(["--host", "hub.example", "--dry-run"], now=now, environ=env) == 0
        expected = "would store 1" if state == "existing" else "would store 2"
        assert capsys.readouterr().out.strip() == expected
        assert _tree_snapshot(tmp_path) == before
        assert not osa_calls.exists()
        if state == "absent":
            assert not store.exists()
        else:
            assert (store / "notes.jsonl").is_file()

    # The timeout path must reap the process that replaced its stub shell with sleep.
    pid_file = tmp_path.parent / (tmp_path.name + "-child.pid")
    assert pid_file.parent.is_dir()
    sleeper = _executable(
        tmp_path / "ssh-reap",
        "#!" + sys.executable + "\nimport os, sys\n"
        "open(" + repr(str(pid_file)) + ", 'w').write(str(os.getpid()))\n"
        "sys.stdout.buffer.write(" + repr(good_line) + ")\nsys.stdout.buffer.flush()\n"
        "os.execl('/bin/sleep', 'sleep', '30')\n",
    )
    reap_store = tmp_path / "reap-store"
    reap_osa, _, _ = _osascript_stub(tmp_path, name="osascript-reap")
    reap_env = _env(tmp_path, reap_store, sleeper, reap_osa, K3DM_PULL_TIMEOUT="0.05")
    assert pull.main(["--host", "hub.example"], now=now, environ=reap_env) == 0
    assert capsys.readouterr().out.strip() == "hub unreachable"
    pid = int(pid_file.read_text())
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        pass
    else:
        raise AssertionError("timed-out ssh child still exists")
    finally:
        pid_file.unlink(missing_ok=True)

    # The over-limit path returns early after killing the child, so it must reap it there.
    oversized_pid_file = tmp_path.parent / (tmp_path.name + "-oversized-child.pid")
    oversized_script = (
        "#!" + sys.executable + "\nimport os, sys\n"
        "open(" + repr(str(oversized_pid_file)) + ", 'w').write(str(os.getpid()))\n"
        "sys.stdout.buffer.write(b'x' * (" + str(pull.MAX_PULL_BYTES + 1) + "))\n"
        "sys.stdout.buffer.flush()\n"
        "os.execl('/bin/sleep', 'sleep', '30')\n"
    )
    oversized_child = _executable(tmp_path / "ssh-oversized-child", oversized_script)
    oversized_store = tmp_path / "oversized-child-store"
    oversized_osa, _, _ = _osascript_stub(tmp_path, name="osascript-oversized-child")
    oversized_env = _env(tmp_path, oversized_store, oversized_child, oversized_osa, K3DM_PULL_TIMEOUT="2")
    assert pull.main(["--host", "hub.example"], now=now, environ=oversized_env) == 0
    assert capsys.readouterr().out.strip() == "hub unreachable"
    oversized_pid = int(oversized_pid_file.read_text())
    try:
        os.kill(oversized_pid, 0)
    except ProcessLookupError:
        pass
    else:
        raise AssertionError("over-limit ssh child still exists")
    finally:
        oversized_pid_file.unlink(missing_ok=True)

    # The helper process holds pull.lock independently of the pull process.
    lock_store = tmp_path / "locked-store"
    _seed_store(lock_store, now, note_id="0123012301230123")
    lock_path = lock_store / "pull.lock"
    lock_path.touch(exist_ok=True)
    ready = tmp_path / "lock-ready"
    holder_code = (
        "import fcntl, pathlib, sys, time\n"
        "stream = open(sys.argv[1], 'a')\n"
        "fcntl.flock(stream.fileno(), fcntl.LOCK_EX)\n"
        "pathlib.Path(sys.argv[2]).write_text('ready')\n"
        "time.sleep(30)\n"
    )
    holder = subprocess.Popen([sys.executable, "-c", holder_code, str(lock_path), str(ready)])
    try:
        deadline = time.monotonic() + 2
        while not ready.exists() and time.monotonic() < deadline:
            time.sleep(0.01)
        assert ready.read_text() == "ready"
        held_note = _note("0123012301230123", "duplicate from locked pull", now)
        # Use a distinct fresh id so a successful but unlocked pull would change the file.
        held_note["id"] = "1123012301230123"
        held_ssh = _ssh_stub(tmp_path, (json.dumps(held_note) + "\n").encode(), name="ssh-locked")
        held_osa, _, _ = _osascript_stub(tmp_path, name="osascript-locked")
        held_env = _env(tmp_path, lock_store, held_ssh, held_osa)
        old_bytes = (lock_store / "notes.jsonl").read_bytes()
        old_ids = {row["id"] for row in _rows(lock_store / "notes.jsonl")}
        result = []
        errors = []

        def run_held_pull():
            try:
                result.append(pull.main(["--host", "hub.example"], now=now, environ=held_env))
            except BaseException as exc:
                errors.append(exc)

        pull_thread = threading.Thread(target=run_held_pull, daemon=True)
        started = time.monotonic()
        pull_thread.start()
        pull_thread.join(timeout=2)
        elapsed = time.monotonic() - started
        assert not pull_thread.is_alive(), "pull did not answer within 2 seconds while pull.lock was held"
        assert not errors
        assert result == [0]
        assert capsys.readouterr().out.strip() == "pull busy"
        assert elapsed < 2
        assert (lock_store / "notes.jsonl").read_bytes() == old_bytes
        assert {row["id"] for row in _rows(lock_store / "notes.jsonl")} == old_ids
    finally:
        holder.terminate()
        holder.wait(timeout=2)
        if "pull_thread" in locals() and pull_thread.is_alive():
            pull_thread.join(timeout=1)

    # A successful pull creates both files with owner-only modes under umask 0.
    mode_store = tmp_path / "mode-store"
    mode_note = _note("2123012301230123", "mode control", now)
    mode_ssh = _ssh_stub(tmp_path, (json.dumps(mode_note) + "\n").encode(), name="ssh-mode")
    mode_osa, _, mode_calls = _osascript_stub(tmp_path, name="osascript-mode")
    mode_env = _env(tmp_path, mode_store, mode_ssh, mode_osa, K3DM_PAPERCUT_NOTIFY="1")
    old_umask = os.umask(0)
    try:
        assert pull.main(["--host", "hub.example"], now=now, environ=mode_env) == 0
    finally:
        os.umask(old_umask)
    assert capsys.readouterr().out.strip() == "pulled 1, 1 new"
    assert stat.S_IMODE((mode_store / "notes.jsonl").stat().st_mode) == 0o600
    assert stat.S_IMODE((mode_store / "pull-state.json").stat().st_mode) == 0o600
    assert mode_calls.is_file()

    # An unwritable state directory returns False without printing unreachable after pulled.
    state_fail_store = tmp_path / "state-write-failure-store"
    state_fail_note = _note("2223012301230123", "state write failure", now)
    state_fail_ssh = _ssh_stub(tmp_path, (json.dumps(state_fail_note) + "\n").encode(), name="ssh-state-write-failure")
    state_fail_osa, _, state_fail_calls = _osascript_stub(tmp_path, name="osascript-state-write-failure")
    state_fail_env = _env(tmp_path, state_fail_store, state_fail_ssh, state_fail_osa, K3DM_PAPERCUT_NOTIFY="1")

    def fail_state_mkstemp(*, prefix, dir):
        assert prefix == ".pull-state-"
        assert dir == str(state_fail_store)
        raise OSError("state directory refused the temp file")

    monkeypatch.setattr(pull, "tempfile", SimpleNamespace(mkstemp=fail_state_mkstemp))
    assert pull.main(["--host", "hub.example"], now=now, environ=state_fail_env) == 0
    state_fail_output = capsys.readouterr().out.strip()
    assert state_fail_output == "pulled 1, 1 new"
    assert "hub unreachable" not in state_fail_output
    assert (state_fail_store / "notes.jsonl").is_file()
    assert not (state_fail_store / "pull-state.json").exists()
    assert not state_fail_calls.exists()
    monkeypatch.undo()

    # A state symlink is left alone and prevents notification; its target is unchanged.
    link_store = tmp_path / "symlink-store"
    link_store.mkdir(mode=0o700)
    assert link_store.is_dir()
    target = tmp_path / "state-target"
    target.write_bytes(b"target bytes stay the same")
    state_link = link_store / "pull-state.json"
    state_link.symlink_to(target)
    link_note = _note("3123012301230123", "symlink test", now)
    link_ssh = _ssh_stub(tmp_path, (json.dumps(link_note) + "\n").encode(), name="ssh-symlink")
    link_osa, _, link_calls = _osascript_stub(tmp_path, name="osascript-symlink")
    link_env = _env(tmp_path, link_store, link_ssh, link_osa, K3DM_PAPERCUT_NOTIFY="1")
    target_before = target.read_bytes()
    assert pull.main(["--host", "hub.example"], now=now, environ=link_env) == 0
    assert capsys.readouterr().out.strip() == "pulled 1, 1 new"
    assert state_link.is_symlink()
    assert target.read_bytes() == target_before
    assert not link_calls.exists()

    # K3DM_PULL_TIMEOUT is normalized before process creation, including non-finite values.
    valid_timeout_note = _note("4123012301230123", "timer test", now)
    timer_payload = (json.dumps(valid_timeout_note) + "\n").encode()
    timeout_store = tmp_path / "timeout-validation-store"
    timeout_ssh = _ssh_stub(tmp_path, timer_payload, name="ssh-timer-validation")
    timeout_osa, _, _ = _osascript_stub(tmp_path, name="osascript-timer-validation")
    timeout_env = _env(tmp_path, timeout_store, timeout_ssh, timeout_osa)
    original_timeout = pull._pull_timeout
    checked = []
    order = []
    intervals = []

    def tracked_timeout(values):
        order.append("timeout")
        result = original_timeout(values)
        checked.append(result)
        return result

    class FakeTimer:
        def __init__(self, interval, callback):
            intervals.append(interval)
        def start(self):
            pass
        def cancel(self):
            pass

    class FakeProcess:
        def __init__(self, *args, **kwargs):
            order.append("spawn")
            assert order[-2:] == ["timeout", "spawn"]
            self.stdout = __import__("io").BytesIO(timer_payload)
        def wait(self):
            return 0
        def kill(self):
            raise AssertionError("timer should not kill the successful fake process")

    monkeypatch.setattr(pull, "_pull_timeout", tracked_timeout)
    monkeypatch.setattr(pull.threading, "Timer", FakeTimer)
    monkeypatch.setattr(pull.subprocess, "Popen", FakeProcess)
    for index, bad_value in enumerate(("abc", "0", "-1", "nan", "inf")):
        timer_env = dict(timeout_env, K3DM_PULL_TIMEOUT=bad_value, K3DM_PAPERCUT_DIR=str(tmp_path / ("timer-store-" + str(index))))
        assert pull.main(["--host", "hub.example", "--dry-run"], now=now, environ=timer_env) == 0
        assert capsys.readouterr().out.strip() == "would store 1"
        assert intervals[-1] == 30.0
    good_timeout_env = dict(timeout_env, K3DM_PULL_TIMEOUT="0.25", K3DM_PAPERCUT_DIR=str(tmp_path / "timer-store-valid"))
    assert pull.main(["--host", "hub.example", "--dry-run"], now=now, environ=good_timeout_env) == 0
    assert capsys.readouterr().out.strip() == "would store 1"
    assert intervals[-1] == 0.25
    assert len(checked) == 6
    assert all(order[index:index + 2] == ["timeout", "spawn"] for index in range(0, len(order), 2))


def test_popup_rules(tmp_path, monkeypatch, capsys):
    _assert_target(tmp_path)
    assert pull.papercut_display.popup_due(True, 1, 0, 3600)
    assert not pull.papercut_display.popup_due(False, 1, 0, 3600)
    assert not pull.papercut_display.popup_due(True, 0, 0, 3600)
    assert not pull.papercut_display.popup_due(True, 1, 100, 1099)
    assert pull.papercut_display.popup_due(True, 1, 100, 3700)

    start = 1800000000
    shared_calls = tmp_path / "osascript-calls"
    shared_args = tmp_path / "osascript-args.jsonl"
    osa, _, _ = _osascript_stub(tmp_path, args_path=shared_args, calls_path=shared_calls)
    seen_ids = set()

    def pull_one(note_id, text, now, notify_marker="unset", *, store_name=None, ssh_name=None, store_override=None):
        assert note_id not in seen_ids
        seen_ids.add(note_id)
        store = store_override or tmp_path / (store_name or ("store-" + note_id))
        ssh = _ssh_stub(tmp_path, (json.dumps(_note(note_id, text, now)) + "\n").encode(), name=ssh_name or ("ssh-" + note_id))
        extra = {} if notify_marker == "unset" else {"K3DM_PAPERCUT_NOTIFY": notify_marker}
        env = _env(tmp_path, store, ssh, osa, **extra)
        assert pull.main(["--host", "hub.example"], now=now, environ=env) == 0
        output = capsys.readouterr().out.strip()
        assert output == "pulled 1, 1 new"
        return store

    for index, setting in enumerate(("unset", "0", "true")):
        pull_one("510000000000000{}".format(index), "disabled {}".format(index), start + index, setting,
                 store_name="disabled-store-{}".format(index), ssh_name="ssh-disabled-{}".format(index))
        assert not shared_calls.exists()

    # The quote, command syntax and canary are note data only: osascript gets the pinned argv.
    sentinel = tmp_path / "must-not-be-created"
    risky_text = 'a quote "madeup" and $(touch ' + str(sentinel) + ') canary-word'
    active_store = pull_one("5200000000000000", risky_text, start, "1", store_name="active-store", ssh_name="ssh-active")
    assert shared_calls.read_text().splitlines() == ["called"]
    argv_rows = [json.loads(line) for line in shared_args.read_text().splitlines()]
    expected_argv = [
        "-e", "on run argv", "-e", "display notification (item 1 of argv) with title (item 2 of argv)",
        "-e", "end run", pull.MESSAGE, pull.TITLE,
    ]
    assert argv_rows == [expected_argv]
    encoded_args = json.dumps(argv_rows)
    assert "madeup" not in encoded_args and "canary-word" not in encoded_args and str(sentinel) not in encoded_args
    assert not sentinel.exists()
    assert json.loads((active_store / "pull-state.json").read_text()) == {"v": 1, "last_notified_ts": start}

    # Each subsequent pull has a new id: at 30m it stores without notifying, at 3601s it notifies.
    pull_one("5300000000000000", "half hour note", start + 1800, "1", ssh_name="ssh-half-hour", store_override=active_store)
    assert len(shared_calls.read_text().splitlines()) == 1
    pull_one("5400000000000000", "hour note", start + 3601, "1", ssh_name="ssh-hour", store_override=active_store)
    assert len(shared_calls.read_text().splitlines()) == 2

    # A duplicate pull stores nothing new and cannot fire the popup.
    duplicate_store = tmp_path / "duplicate-store"
    duplicate_ssh = _ssh_stub(tmp_path, (json.dumps(_note("5400000000000000", "hour note", start + 3601)) + "\n").encode(), name="ssh-duplicate")
    duplicate_osa, _, duplicate_calls = _osascript_stub(tmp_path, name="osa-duplicate")
    duplicate_env = _env(tmp_path, duplicate_store, duplicate_ssh, duplicate_osa, K3DM_PAPERCUT_NOTIFY="1")
    assert pull.main(["--host", "hub.example"], now=start + 3602, environ=duplicate_env) == 0
    assert capsys.readouterr().out.strip() == "pulled 1, 1 new"
    # The duplicate control must use the same store as its first pull.
    assert pull.main(["--host", "hub.example"], now=start + 3603, environ=duplicate_env) == 0
    assert capsys.readouterr().out.strip() == "pulled 1, 0 new"
    assert len(duplicate_calls.read_text().splitlines()) == 1

    # For each corrupt encoding the state is treated as zero; a new note can notify.
    for index, corrupt in enumerate((b"{not-json", b"\xff")):
        corrupt_store = tmp_path / ("corrupt-store-" + str(index))
        corrupt_store.mkdir(mode=0o700)
        assert corrupt_store.is_dir()
        (corrupt_store / "pull-state.json").write_bytes(corrupt)
        note_id = "550000000000000{}".format(index)
        corrupt_ssh = _ssh_stub(tmp_path, (json.dumps(_note(note_id, "corrupt state {}".format(index), start + 4000)) + "\n").encode(), name="ssh-corrupt-" + str(index))
        corrupt_osa, _, corrupt_calls = _osascript_stub(tmp_path, name="osa-corrupt-" + str(index))
        corrupt_env = _env(tmp_path, corrupt_store, corrupt_ssh, corrupt_osa, K3DM_PAPERCUT_NOTIFY="1")
        assert pull._state(corrupt_store / "pull-state.json") == 0
        assert pull.main(["--host", "hub.example"], now=start + 4000, environ=corrupt_env) == 0
        assert capsys.readouterr().out.strip() == "pulled 1, 1 new"
        assert corrupt_calls.read_text().splitlines() == ["called"]
        assert json.loads((corrupt_store / "pull-state.json").read_text()) == {"v": 1, "last_notified_ts": start + 4000}

    # Failed popup, absent binary, and a popup timeout leave last_notified_ts unchanged and do not fail pull.
    last_sent = start + 3601
    failure_store = tmp_path / "popup-failure-store"
    failure_store.mkdir(mode=0o700)
    assert failure_store.is_dir()
    (failure_store / "pull-state.json").write_text(json.dumps({"v": 1, "last_notified_ts": last_sent}))
    failing_osa, _, failing_calls = _osascript_stub(tmp_path, exit_code=1, name="osa-failing")
    failure_note = _note("5600000000000000", "failed popup note", start + 8000)
    failure_ssh = _ssh_stub(tmp_path, (json.dumps(failure_note) + "\n").encode(), name="ssh-popup-failure")
    failure_env = _env(tmp_path, failure_store, failure_ssh, failing_osa, K3DM_PAPERCUT_NOTIFY="1")
    assert pull.main(["--host", "hub.example"], now=start + 8000, environ=failure_env) == 0
    assert capsys.readouterr().out.strip() == "pulled 1, 1 new"
    assert json.loads((failure_store / "pull-state.json").read_text()) == {"v": 1, "last_notified_ts": last_sent}
    assert failing_calls.read_text().splitlines() == ["called"]

    absent_store = tmp_path / "popup-absent-store"
    absent_store.mkdir(mode=0o700)
    assert absent_store.is_dir()
    (absent_store / "pull-state.json").write_text(json.dumps({"v": 1, "last_notified_ts": last_sent}))
    absent_ssh = _ssh_stub(tmp_path, (json.dumps(_note("5700000000000000", "absent binary note", start + 8001)) + "\n").encode(), name="ssh-popup-absent")
    absent_binary = tmp_path / "osascript-does-not-exist"
    assert not absent_binary.exists()
    absent_env = _env(tmp_path, absent_store, absent_ssh, absent_binary, K3DM_PAPERCUT_NOTIFY="1")
    assert pull.main(["--host", "hub.example"], now=start + 8001, environ=absent_env) == 0
    assert capsys.readouterr().out.strip() == "pulled 1, 1 new"
    assert json.loads((absent_store / "pull-state.json").read_text()) == {"v": 1, "last_notified_ts": last_sent}

    timeout_store = tmp_path / "popup-timeout-store"
    timeout_store.mkdir(mode=0o700)
    assert timeout_store.is_dir()
    (timeout_store / "pull-state.json").write_text(json.dumps({"v": 1, "last_notified_ts": last_sent}))
    timeout_ssh = _ssh_stub(tmp_path, (json.dumps(_note("5800000000000000", "timeout popup note", start + 8002)) + "\n").encode(), name="ssh-popup-timeout")
    timeout_osa, _, timeout_calls = _osascript_stub(tmp_path, name="osascript-timeout")
    timeout_env = _env(tmp_path, timeout_store, timeout_ssh, timeout_osa, K3DM_PAPERCUT_NOTIFY="1")
    real_run = pull.subprocess.run
    run_timeouts = []

    def timeout_run(argv, **kwargs):
        run_timeouts.append(kwargs.get("timeout"))
        raise subprocess.TimeoutExpired(argv, kwargs.get("timeout"))

    monkeypatch.setattr(pull.subprocess, "run", timeout_run)
    assert pull.main(["--host", "hub.example"], now=start + 8002, environ=timeout_env) == 0
    assert capsys.readouterr().out.strip() == "pulled 1, 1 new"
    assert run_timeouts == [10]
    assert not timeout_calls.exists()
    assert json.loads((timeout_store / "pull-state.json").read_text()) == {"v": 1, "last_notified_ts": last_sent}
    monkeypatch.setattr(pull.subprocess, "run", real_run)

    # --dry-run never invokes osascript, even with notifications enabled and a new note available.
    dry_store = tmp_path / "popup-dry-store"
    dry_ssh = _ssh_stub(tmp_path, (json.dumps(_note("5900000000000000", "dry popup note", start + 9000)) + "\n").encode(), name="ssh-popup-dry")
    dry_osa, _, dry_calls = _osascript_stub(tmp_path, name="osascript-dry")
    dry_env = _env(tmp_path, dry_store, dry_ssh, dry_osa, K3DM_PAPERCUT_NOTIFY="1")
    dry_before = _tree_snapshot(tmp_path)
    assert pull.main(["--host", "hub.example", "--dry-run"], now=start + 9000, environ=dry_env) == 0
    assert capsys.readouterr().out.strip() == "would store 1"
    assert _tree_snapshot(tmp_path) == dry_before
    assert not dry_calls.exists()
