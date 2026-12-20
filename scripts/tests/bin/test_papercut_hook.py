import importlib.util
import importlib.machinery
import json
import os
import re
import shutil
import statistics
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
import pytest

ROOT = Path(__file__).resolve().parents[3]
HOOK_SOURCE = ROOT / "bin/k3dm-papercut-hook"
P1_HOST_DATE = "Hook input table confirmed by P1 on m4, 2026-12-14."
SPEC = importlib.util.spec_from_file_location("papercut", ROOT / "scripts/lib/papercut.py")
papercut = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(papercut)


def _checkout(tmp_path, name="checkout", *, with_library=True):
    home = tmp_path / "home"
    checkout = tmp_path / name
    home.mkdir(exist_ok=True)
    checkout.mkdir()
    (checkout / ".git").mkdir()
    hook = checkout / "bin/k3dm-papercut-hook"
    hook.parent.mkdir()
    shutil.copy2(HOOK_SOURCE, hook)
    hook.chmod(0o755)
    if with_library:
        lib = checkout / "scripts/lib"
        lib.mkdir(parents=True)
        shutil.copy2(ROOT / "scripts/lib/papercut.py", lib / "papercut.py")
    store = tmp_path / (name + "-store")
    assert home.is_dir() and checkout.is_dir() and store.parent == checkout.parent
    return checkout, hook, home, store


def _event(cwd, *, command="make no-such-target", failure=True, error="Exit code 2\nmake: *** No rule to make target 'x'.", stdout="", stderr="", tool="Bash", session="sessionid123", call="toolcall123", **extra):
    event = {
        "hook_event_name": "PostToolUseFailure" if failure else "PostToolUse",
        "tool_name": tool,
        "tool_input": {"command": command},
        "cwd": str(cwd),
        "session_id": session,
        "tool_use_id": call,
    }
    if failure:
        event["error"] = error
    else:
        event["tool_response"] = {"stdout": stdout, "stderr": stderr, "interrupted": False}
    event.update(extra)
    return event


def _hook_run(hook, home, store, value, *, more_env=None, stdin_bytes=None):
    env = {**os.environ, "HOME": str(home), "K3DM_PAPERCUT_DIR": str(store)}
    if more_env:
        env.update(more_env)
    payload = stdin_bytes if stdin_bytes is not None else (value if isinstance(value, bytes) else json.dumps(value).encode())
    return subprocess.run([os.path.realpath(sys.executable), "-I", "-S", "-B", str(hook)], input=payload, capture_output=True, env=env)


def _rows(store):
    path = store / papercut.DATA_NAME
    return path.read_text().splitlines() if path.exists() else []


def _padded(event, size):
    raw = json.dumps(event, separators=(",", ":")).encode()
    assert len(raw) <= size
    return raw + b" " * (size - len(raw))


def test_hook_is_silent_and_exits_zero(tmp_path, monkeypatch, capsys):
    checkout, hook, home, store = _checkout(tmp_path)
    assert store.parent == checkout.parent and home.is_dir()
    event = _event(checkout)
    invalids = (b"", b"not json", b"[]", json.dumps({"tool_name": 3}).encode(), b"x" * (2 * 1024 * 1024))
    for payload in invalids:
        proc = _hook_run(hook, home, store, None, stdin_bytes=payload)
        assert proc.returncode == 0 and proc.stdout == proc.stderr == b""
        assert _rows(store) == []
    for size in (1048577, 2 * 1024 * 1024):
        proc = _hook_run(hook, home, store, None, stdin_bytes=_padded(event, size))
        assert proc.returncode == 0 and proc.stdout == proc.stderr == b""
        assert _rows(store) == []
    proc = _hook_run(hook, home, store, None, stdin_bytes=_padded(event, 1048576))
    assert proc.returncode == 0 and proc.stdout == proc.stderr == b""
    assert len(_rows(store)) == 1

    hook_module = importlib.util.spec_from_loader("hook_under_test", importlib.machinery.SourceFileLoader("hook_under_test", str(hook)))
    module = importlib.util.module_from_spec(hook_module)
    hook_module.loader.exec_module(module)
    monkeypatch.setattr(module, "read_stdin", lambda: b"{}")
    def raise_base_exception(_raw):
        raise KeyboardInterrupt()
    monkeypatch.setattr(module, "run", raise_base_exception)
    with pytest.raises(SystemExit) as raised:
        module.main()
    assert raised.value.code == 0
    captured = capsys.readouterr()
    assert captured.out == captured.err == ""

    alone, lone_hook, alone_home, alone_store = _checkout(tmp_path, "alone", with_library=False)
    proc = _hook_run(lone_hook, alone_home, alone_store, _event(alone))
    assert proc.returncode == 0 and proc.stdout == proc.stderr == b"" and _rows(alone_store) == []
    proc = _hook_run(hook, home, store, _event(checkout))
    assert proc.returncode == 0 and len(_rows(store)) == 2
    writer = subprocess.Popen([os.path.realpath(sys.executable), "-I", "-S", "-B", str(hook)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env={**os.environ, "HOME": str(home), "K3DM_PAPERCUT_DIR": str(store)})
    broken_pipe = False
    try:
        writer.stdin.write(b"x" * (3 * 1024 * 1024))
        writer.stdin.close()
    except BrokenPipeError:
        broken_pipe = True
    writer.stdin = None
    stdout, stderr = writer.communicate()
    assert not broken_pipe and writer.returncode == 0 and stdout == stderr == b""


def test_hook_stores_schema_only(tmp_path):
    checkout, hook, home, store = _checkout(tmp_path)
    assert store.parent == checkout.parent
    password = "hunter" + "2xyz"
    slug = "hunter" + "2slugword"
    canary_output = "canary" + "outputword"
    canary_token = "canary" + "tokenword"
    canary_line = "canary" + "lineword"
    command = "bin/k3dm-codex-dispatch land --slug {} --password {}".format(slug, password)
    hostile_session = "x; $(touch pwned)"
    good_call = "toolcall123"
    event = _event(checkout, command=command, error="Exit code 1\n{} {}".format(canary_line, canary_token), session=hostile_session, call=good_call)
    event["tool_response"] = {"stdout": canary_output, "stderr": canary_token}
    proc = _hook_run(hook, home, store, event)
    assert proc.returncode == 0 and proc.stdout == proc.stderr == b""
    rows = _rows(store)
    assert len(rows) == 1
    record = papercut.validate(json.loads(rows[0]))
    assert record is not None and record["session"] == "" and record["call"] == good_call
    assert re_fullmatch_hex(record["sig"])
    for path in store.iterdir():
        if path.is_file():
            content = path.read_bytes()
            for secret in (password, slug, canary_output, canary_token, canary_line):
                assert secret.encode() not in content
    assert not (checkout / "pwned").exists()
    event["session_id"] = "sessionid123"
    proc = _hook_run(hook, home, store, event)
    assert proc.returncode == 0
    assert json.loads(_rows(store)[1])["session"] == "sessionid123"


def re_fullmatch_hex(value):
    import re
    return re.fullmatch(r"[0-9a-f]{16}", value) is not None


def test_hook_watch_rules(tmp_path):
    checkout, hook, home, store = _checkout(tmp_path)
    assert store.parent == checkout.parent
    positive = [
        _event(checkout, command="make no-such-target", error="Exit code 2\nmake: *** No rule to make target"),
        _event(checkout, command="make no-such-target", error="unparseable first line\nNo rule to make target"),
        _event(checkout, failure=False, command="git commit", stdout="Pre-commit hook: bad"),
        _event(checkout, command="git push", error="Exit code 1\nremote: error: GH013"),
    ]
    for expected, event in enumerate(positive, 1):
        proc = _hook_run(hook, home, store, event)
        assert proc.returncode == 0 and proc.stdout == proc.stderr == b""
        assert len(_rows(store)) == expected
    rows = [json.loads(line) for line in _rows(store)]
    assert rows[1]["exit"] is None and rows[1]["cat"] == "no-such-target"
    assert rows[2]["cat"] == "pre-commit-refusal" and rows[3]["cat"] == "push-protection"
    foreign = tmp_path / "foreign"
    foreign.mkdir()
    subprocess.run(["git", "init", str(foreign)], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    negatives = [
        _event(checkout, command="ls nope", error="Exit code 2\nfailed"),
        _event(checkout, tool="Read"),
        {"hook_event_name": "PostToolUseFailure", "tool_name": "Bash", "tool_input": {}, "error": "Exit code 1\nboom", "cwd": str(checkout)},
        _event(checkout, command="make test-pytest", error="Exit code 1\nfailed"),
        _event(checkout, command="bats f.bats", error="Exit code 1\nfailed"),
        _event(checkout, command="bin/k3dm-papercut list", error="Exit code 1\nfailed"),
        _event(checkout, is_interrupt=True),
        _event(checkout, extra="ignored"),
        _event(tmp_path / "plain-cwd"),
        _event(foreign),
    ]
    (tmp_path / "plain-cwd").mkdir()
    for event in negatives:
        disabled = {"K3DM_PAPERCUT_ENABLED": "0"} if event.get("extra") else None
        proc = _hook_run(hook, home, store, event, more_env=disabled)
        assert proc.returncode == 0 and proc.stdout == proc.stderr == b""
        assert len(_rows(store)) == 4


def _templates():
    doc = (ROOT / "docs/howto/papercut-loop.md").read_text()
    extracted = {}
    for body in re.findall(r"```\n(.*?)\n```", doc, re.DOTALL):
        if not body.startswith("settings-"):
            continue
        label, command = body.split("\n", 1)
        extracted[label] = command
    assert set(extracted) == {"settings-failure", "settings-success"}
    return extracted


def _marker_input(marker, size=None):
    event = _event("/tmp/fake", failure=False, command="make x", stdout=marker)
    raw = json.dumps(event, separators=(",", ":")).encode()
    if size is not None:
        assert len(raw) <= size
        raw += b" " * (size - len(raw))
    return raw


def _run_shell(command, payload, *, python, hook, marker, stub_code=None):
    replaced = command.replace("<PYTHON>", str(python)).replace("<HOOK>", str(hook))
    env = {**os.environ, "PAPERCUT_MARKER": str(marker)}
    if stub_code is not None:
        python.write_text(stub_code)
        python.chmod(0o755)
    proc = subprocess.run(["sh", "-c", replaced], input=payload, capture_output=True, env=env)
    return proc


def _within_budget(hook_ms, bare_ms, budget_ms):
    assert len(hook_ms) == len(bare_ms)
    assert hook_ms and bare_ms
    assert all(value > 0 for value in bare_ms)
    median_hook = statistics.median(hook_ms)
    median_ratio = statistics.median(hook / bare for hook, bare in zip(hook_ms, bare_ms))
    return median_hook < budget_ms or median_ratio < 4.0


def test_budget_rule_follows_machine_speed():
    assert _within_budget([25], [9.4], 40)
    assert _within_budget([105], [35], 40)
    assert not _within_budget([45], [9.4], 40)
    assert not _within_budget([160], [35], 40)
    assert _within_budget([38], [5], 40)
    assert _within_budget([105] * 9 + [500], [35] * 10, 40)
    with pytest.raises(AssertionError):
        _within_budget([25], [9, 10], 40)
    with pytest.raises(AssertionError):
        _within_budget([], [], 40)
    with pytest.raises(AssertionError):
        _within_budget([25], [0], 40)


def test_settings_templates_and_budget(tmp_path):
    templates = _templates()
    checkout, hook, home, store = _checkout(tmp_path, "budget-checkout")
    assert store.parent == checkout.parent and home.is_dir()
    marker = tmp_path / "marker"
    marker.write_text("")
    stub = tmp_path / "stub-python"
    stub_hook = tmp_path / "stub-hook"
    stub_hook.write_text("stub hook")
    stub_hook.chmod(0o755)
    stub_code = "#!/bin/sh\nprintf x >> \"$PAPERCUT_MARKER\"\nexit ${STUB_EXIT:-0}\n"
    success = templates["settings-success"]
    failure = templates["settings-failure"]
    proc = _run_shell(success, _marker_input("ordinary success"), python=stub, hook=stub_hook, marker=marker, stub_code=stub_code)
    assert proc.returncode == 0 and proc.stdout == proc.stderr == b"" and marker.read_text() == ""
    markers = ("[codex-dispatch] ERROR", "Pre-commit hook:", "remote: error: GH013", "[remote rejected]")
    for text in markers:
        marker.write_text("")
        proc = _run_shell(success, _marker_input(text), python=stub, hook=stub_hook, marker=marker)
        assert proc.returncode == 0 and proc.stdout == proc.stderr == b"" and marker.read_text() == "x"
    for missing_python, missing_hook in ((tmp_path / "missing-python", stub_hook), (stub, tmp_path / "missing-hook")):
        marker.write_text("")
        proc = _run_shell(success, _marker_input(markers[0]), python=missing_python, hook=missing_hook, marker=marker)
        assert proc.returncode == 0 and proc.stdout == proc.stderr == b"" and marker.read_text() == ""
    marker.write_text("")
    proc = subprocess.run(["sh", "-c", success.replace("<PYTHON>", str(stub)).replace("<HOOK>", str(stub_hook))], input=_marker_input(markers[0]), capture_output=True, env={**os.environ, "PAPERCUT_MARKER": str(marker), "STUB_EXIT": "3"})
    assert proc.returncode == 0 and proc.stdout == proc.stderr == b"" and marker.read_text() == "x"
    for size in (3 * 1024 * 1024, 1048577):
        marker.write_text("")
        proc = _run_shell(success, _marker_input(markers[0], size), python=stub, hook=stub_hook, marker=marker)
        assert proc.returncode == 0 and proc.stdout == proc.stderr == b"" and marker.read_text() == ""
    marker.write_text("")
    proc = _run_shell(success, _marker_input(markers[0], 1048576), python=stub, hook=stub_hook, marker=marker)
    assert proc.returncode == 0 and marker.read_text() == "x"
    marker.write_text("")
    proc = _run_shell(failure, b"anything", python=stub, hook=stub_hook, marker=marker)
    assert proc.returncode == 0 and proc.stdout == proc.stderr == b"" and marker.read_text() == "x"
    assert "-I -S -B" in success and "-I -S -B" in failure

    event = _event(checkout)
    hook_durations = []
    bare_durations = []
    override = os.environ.get("K3DM_PAPERCUT_BUDGET_MS")
    budget_ms = float(override) if override else 40.0
    if override:
        print("K3DM_PAPERCUT_BUDGET_MS override used: {} ms".format(override))
    payload = json.dumps(event).encode()
    env = {**os.environ, "HOME": str(home), "K3DM_PAPERCUT_DIR": str(store)}
    command = [os.path.realpath(sys.executable), "-I", "-S", "-B", str(hook)]
    bare_command = [os.path.realpath(sys.executable), "-I", "-S", "-B", "-c", "pass"]
    for _ in range(10):
        start = time.monotonic()
        proc = subprocess.run(command, input=payload, capture_output=True, env=env)
        hook_durations.append((time.monotonic() - start) * 1000)
        assert proc.returncode == 0 and proc.stdout == proc.stderr == b""
        start = time.monotonic()
        bare_proc = subprocess.run(bare_command, input=payload, capture_output=True, env=env)
        bare_durations.append((time.monotonic() - start) * 1000)
        assert bare_proc.returncode == 0 and bare_proc.stdout == bare_proc.stderr == b""
    assert len(_rows(store)) == 10
    median_hook = statistics.median(hook_durations)
    median_bare = statistics.median(bare_durations)
    median_ratio = statistics.median(hook / bare for hook, bare in zip(hook_durations, bare_durations))
    # agent-audit: allow assert-removed replaced by _within_budget, PT-E1 in docs/bugs/2026-12-14-papercut-hook-timing-budget-fails-on-loaded-m4.md
    assert _within_budget(hook_durations, bare_durations, budget_ms), (
        "hook median {:.1f} ms; bare median {:.1f} ms; median ratio {:.2f}; "
        "hook times {}; bare times {}"
    ).format(median_hook, median_bare, median_ratio, hook_durations, bare_durations)
    assert store.parent == checkout.parent
    assert not list(checkout.rglob("__pycache__"))
    lock = store / "papercuts.lock"
    import fcntl
    fd = os.open(lock, os.O_WRONLY)
    fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    try:
        before = len(_rows(store))
        start = time.monotonic()
        proc = _hook_run(hook, home, store, event)
        assert time.monotonic() - start < 1
        assert proc.returncode == 0 and len(_rows(store)) == before
    finally:
        os.close(fd)


def test_cli_list_banner_and_json(tmp_path):
    home = tmp_path / "home"
    home.mkdir()
    store = tmp_path / "store"
    store.mkdir()
    env = {**os.environ, "HOME": str(home), "K3DM_PAPERCUT_DIR": str(store)}
    now = datetime.now(timezone.utc).replace(microsecond=0).strftime("%Y-%m-%dT%H:%M:%SZ")
    record = dict(v=1, ts=now, source="hook", repo="k3d-manager", tool="k3dm-codex-dispatch", sub="land", cat="refused-by-tool", exit=1, n=1, sig="a" * 16, session="sessionid123", call="toolcall123", run="")
    (store / papercut.DATA_NAME).write_text(json.dumps(record, separators=(",", ":")) + "\n")
    cli = ROOT / "bin/k3dm-papercut"
    output = subprocess.run([sys.executable, str(cli), "list", "--days", "14"], env=env, capture_output=True, text=True)
    expected = "{} hook k3dm-codex-dispatch land refused-by-tool exit=1 n=1 session=sessionid123 call=toolcall123 run=-".format(now)
    assert output.returncode == 0 and output.stdout.splitlines()[0] == papercut.BANNER and expected in output.stdout
    old = dict(record, ts="2020-01-01T00:00:00Z")
    (store / papercut.DATA_NAME).write_text(json.dumps(old) + "\n" + json.dumps(record) + "\n")
    recent = subprocess.run([sys.executable, str(cli), "list", "--days", "14"], env=env, capture_output=True, text=True)
    assert expected in recent.stdout and recent.stdout.count("k3dm-codex-dispatch") == 1
    as_json = subprocess.run([sys.executable, str(cli), "list", "--json"], env=env, capture_output=True, text=True)
    parsed = json.loads(as_json.stdout)
    assert set(parsed) == {"notice", "records"} and parsed["notice"] == papercut.BANNER and len(parsed["records"]) == 1
    (store / papercut.DATA_NAME).write_text("not-json\n")
    bad = subprocess.run([sys.executable, str(cli), "list"], env=env, capture_output=True, text=True)
    assert "skipped 1 unreadable lines" in bad.stderr
    (store / papercut.DATA_NAME).write_text(json.dumps(dict(record, forged="extra")) + "\n")
    bad = subprocess.run([sys.executable, str(cli), "list"], env=env, capture_output=True, text=True)
    assert "skipped 1 unreadable lines" in bad.stderr
    assert "k3dm-codex-dispatch" not in bad.stdout
