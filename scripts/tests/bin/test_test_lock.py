import fcntl
import json
import os
import signal
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
LOCK = ROOT / "bin/k3dm-test-lock"

def setup_env(tmp_path, **extra):
    home = tmp_path / "home"
    folder = tmp_path / "lock"
    home.mkdir(exist_ok=True)
    folder.mkdir(exist_ok=True)
    assert home.is_relative_to(tmp_path) and folder.is_relative_to(tmp_path)
    env = {k: v for k, v in os.environ.items() if not k.startswith("K3DM_TEST_LOCK") and k != "K3DM_FAST_GATE_LOCKED"}
    env.update(HOME=str(home), K3DM_TEST_LOCK_DIR=str(folder), **extra)
    return env, folder

def invoke(tmp_path, *args, **extra):
    env, folder = setup_env(tmp_path, **extra)
    return subprocess.run([sys.executable, str(LOCK), "--", *map(str, args)], env=env, capture_output=True, text=True), folder

def py(code):
    return [sys.executable, "-c", code]

def wait_for(path, timeout=2):
    until = time.monotonic() + timeout
    while time.monotonic() < until:
        if path.exists():
            return
        time.sleep(.01)
    assert path.exists()

def lines(folder):
    return [json.loads(line) for line in (folder / "test-lock.jsonl").read_text().splitlines()]

def test_free_lock_runs_and_returns_the_exit_code(tmp_path):
    marker = tmp_path / "marker"
    for code in (0, 7):
        result, folder = invoke(tmp_path, *py(f"open({str(marker)!r},'w').write('ran');raise SystemExit({code})"))
        assert result.returncode == code and marker.read_text() == "ran"
        assert not (folder / "test-lock.holder").exists()
        assert lines(folder)[-1]["outcome"] == "free"
        marker.unlink()

def test_second_run_waits_for_the_first(tmp_path):
    env, folder = setup_env(tmp_path, K3DM_TEST_LOCK_WAIT="10")
    first_start, first_end, second_start, second_end = [tmp_path / x for x in ("a.start", "a.end", "b.start", "b.end")]
    first = subprocess.Popen([sys.executable, str(LOCK), "--", *py(f"import time;open({str(first_start)!r},'w').write(str(time.time()));time.sleep(1.2);open({str(first_end)!r},'w').write(str(time.time()))")], env=env, stderr=subprocess.PIPE, text=True)
    wait_for(folder / "test-lock.holder")
    holder = json.loads((folder / "test-lock.holder").read_text())
    second = subprocess.run([sys.executable, str(LOCK), "--", *py(f"import time;open({str(second_start)!r},'w').write(str(time.time()));time.sleep(.05);open({str(second_end)!r},'w').write(str(time.time()))")], env=env, capture_output=True, text=True, timeout=4)
    assert first.wait(timeout=3) == 0
    stderr = first.stderr.read() if first.stderr else ""
    assert second.returncode == 0 and first_start.exists() and first_end.exists() and second_start.exists() and second_end.exists()
    assert float(first_end.read_text()) <= float(second_start.read_text())
    assert second.stderr.count(f"PID {holder['pid']}") == 1
    waited = [row for row in lines(folder) if row["outcome"] == "waited"]
    assert len(waited) == 1 and waited[0]["wait_seconds"] >= 1
    assert stderr == ""

def test_time_over_does_not_start_the_command(tmp_path):
    env, folder = setup_env(tmp_path, K3DM_TEST_LOCK_WAIT="2")
    handle = (folder / "test-lock").open("a+"); fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
    (folder / "test-lock.holder").write_text(json.dumps({"pid": os.getpid(), "cmd": "holder", "start": time.time()}))
    marker = tmp_path / "ran"; start = time.monotonic()
    p = subprocess.run([sys.executable, str(LOCK), "--", *py(f"open({str(marker)!r},'w').close()")], env=dict(env, K3DM_TEST_LOCK_WAIT="2"), capture_output=True, text=True, timeout=3.8)
    assert p.returncode == 75 and time.monotonic() - start < 4 and not marker.exists()
    assert f"PID {os.getpid()} since " in p.stderr and len([x for x in lines(folder) if x["outcome"] == "timeout"]) == 1
    handle.close()

def test_nested_call_does_not_wait_for_its_parent(tmp_path):
    marker = tmp_path / "nested"
    command = py(f"import subprocess,os; subprocess.check_call([str({str(LOCK)!r}),'--',sys.executable,'-c',\"open({str(marker)!r},'w').close()\"],env=dict(os.environ,K3DM_TEST_LOCK_WAIT='2'))")
    result, folder = invoke(tmp_path, *py("import sys;" + command[2]))
    assert result.returncode == 0 and marker.exists() and len(lines(folder)) == 1

def test_old_nested_mark_does_not_pass_the_lock(tmp_path):
    # A matching mark is rejected while locked if its PID is dead, accepted when free;
    # a stale mark naming a dead holder never bypasses another owner's lock.
    env, folder = setup_env(tmp_path, K3DM_TEST_LOCK_WAIT="1", K3DM_TEST_LOCK_HELD="1")
    owner = (folder / "test-lock").open("a+"); fcntl.flock(owner, fcntl.LOCK_EX | fcntl.LOCK_NB)
    (folder / "test-lock.holder").write_text(json.dumps({"pid": 99999999, "cmd": "dead", "start": time.time()}))
    p = subprocess.run([sys.executable, str(LOCK), "--", *py("pass")], env=env, capture_output=True, timeout=2)
    assert p.returncode == 75
    owner.close()
    p, free_folder = invoke(tmp_path, *py("pass"), K3DM_TEST_LOCK_HELD="1")
    assert p.returncode == 0 and lines(free_folder)[-1]["outcome"] == "free"
    owner = (folder / "test-lock").open("a+"); fcntl.flock(owner, fcntl.LOCK_EX | fcntl.LOCK_NB)
    (folder / "test-lock.holder").write_text(json.dumps({"pid": 99999999, "cmd": "dead", "start": time.time()}))
    p = subprocess.run([sys.executable, str(LOCK), "--", *py("pass")], env=env, capture_output=True, timeout=2)
    assert p.returncode == 75
    owner.close()

def test_old_or_damaged_holder_file(tmp_path):
    env, folder = setup_env(tmp_path)
    for body in (json.dumps({"pid": 99999999, "cmd": "old", "start": time.time()}), "{half json"):
        (folder / "test-lock.holder").write_text(body)
        p = subprocess.run([sys.executable, str(LOCK), "--", *py("pass")], env=env, capture_output=True, text=True)
        assert p.returncode == 0 and "Traceback" not in p.stderr
    for body in ("{half json", json.dumps({"pid": True, "cmd": "bad", "start": time.time()})):
        handle = (folder / "test-lock").open("a+"); fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        (folder / "test-lock.holder").write_text(body)
        p = subprocess.run([sys.executable, str(LOCK), "--", *py("pass")], env=dict(env, K3DM_TEST_LOCK_WAIT="1"), capture_output=True, text=True, timeout=2)
        assert p.returncode == 75 and "test lock held by an unknown process" in p.stderr and "still held after 1 s by an unknown process" in p.stderr and "Traceback" not in p.stderr
        handle.close()

def test_no_secret_values_are_written(tmp_path):
    env, folder = setup_env(tmp_path, SECRET_X="abc123")
    copy = tmp_path / "holder-copy"
    args = ["TOKEN=def q4r5s6", "--token", "ghi q7r8s9", "--password=jkl q0r1s2", "--username", "mno345", "--junitxml=/x"]
    env["C"] = str(copy)
    env["H"] = str(folder / "test-lock.holder")
    code = "import os,shutil;shutil.copy(os.getenv('H'),os.getenv('C'))"
    p = subprocess.run(["python3", str(LOCK), "--", "python3", "-c", code, *args], env=env, capture_output=True, text=True)
    assert p.returncode == 0
    text = copy.read_text() + (folder / "test-lock.jsonl").read_text()
    assert "TOKEN=***" in text and "--junitxml=/x" in text
    for value in ("abc123", "def", "q4r5s6", "ghi", "q7r8s9", "jkl", "q0r1s2", "mno345"):
        assert value not in text
    # The second command carries the secrets inside a shell text argument, and
    # another waiter checks the holder text that the wrapper publishes.
    (tmp_path / "second").mkdir()
    env, folder = setup_env(tmp_path / "second", SECRET_X="abc123", K3DM_TEST_LOCK_WAIT="2")
    copy2 = tmp_path / "second-holder-copy"
    env["C"] = str(copy2); env["H"] = str(folder / "test-lock.holder")
    copy_code = "import os,shutil,time;shutil.copy(os.getenv('H'),os.getenv('C'));time.sleep(.6)"
    shell_text = "true; TOKEN='pqr q6w7e8' true --token \"stu q9w0e1\""
    owner = subprocess.Popen([sys.executable, str(LOCK), "--", "python3", "-c", copy_code,
                              "bash -c " + shell_text], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    wait_for(folder / "test-lock.holder")
    waiter = subprocess.run([sys.executable, str(LOCK), "--", *py("pass")], env=env,
                            capture_output=True, text=True, timeout=2)
    assert owner.wait(timeout=2) == 0 and waiter.returncode == 0 and copy2.exists()
    message = waiter.stderr
    text = copy2.read_text() + (folder / "test-lock.jsonl").read_text() + message
    assert "TOKEN=***" in text and "--token ***" in text
    for value in ("abc123", "pqr", "q6w7e8", "stu", "q9w0e1"):
        assert value not in text

def _signal_case(tmp_path, sig, child_case):
    tmp_path.mkdir(parents=True, exist_ok=True)
    env, folder = setup_env(tmp_path, K3DM_TEST_LOCK_WAIT="4")
    end = tmp_path / "end"
    if child_case:
        code = f"import subprocess,sys,time;subprocess.Popen([sys.executable,'-c',\"import signal,time;signal.signal(signal.SIGTERM,signal.SIG_IGN);signal.signal(signal.SIGINT,signal.SIG_IGN);time.sleep(.8);open({str(end)!r},'w').write(str(time.time()))\" ]);time.sleep(.25);raise SystemExit(0)"
    else:
        code = f"import signal,time;signal.signal(signal.SIGTERM,signal.SIG_IGN);signal.signal(signal.SIGINT,signal.SIG_IGN);time.sleep(.8);open({str(end)!r},'w').write(str(time.time()))"
    owner = subprocess.Popen([sys.executable, str(LOCK), "--", *py(code)], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    wait_for(folder / "test-lock.holder")
    start2 = tmp_path / "second-start"
    waiter = subprocess.Popen([sys.executable, str(LOCK), "--", *py(f"import time;open({str(start2)!r},'w').write(str(time.time()))")], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    time.sleep(.15)
    owner.send_signal(sig)
    assert owner.wait(timeout=3) == 128 + sig
    assert waiter.wait(timeout=3) == 0 and end.exists() and start2.exists()
    assert float(start2.read_text()) >= float(end.read_text())
    return folder

def test_interrupt_stops_the_command_before_the_lock_is_free(tmp_path):
    for sig in (signal.SIGINT, signal.SIGTERM):
        _signal_case(tmp_path / f"ignore-{sig}", sig, False)
        _signal_case(tmp_path / f"child-{sig}", sig, True)
    (tmp_path / "waiting").mkdir()
    env, folder = setup_env(tmp_path / "waiting", K3DM_TEST_LOCK_WAIT="4")
    handle = (folder / "test-lock").open("a+"); fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
    marker = tmp_path / "waiting" / "must-not-run"
    p = subprocess.Popen([sys.executable, str(LOCK), "--", *py(f"open({str(marker)!r},'w').close()")], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    time.sleep(.1); started = time.monotonic(); p.send_signal(signal.SIGTERM)
    assert p.wait(timeout=.5) == 143 and time.monotonic() - started < .5 and not marker.exists()
    assert not (folder / "test-lock.jsonl").exists()
    handle.close()

def test_lock_folder_cannot_be_written(tmp_path):
    blocker = tmp_path / "ordinary-file"; blocker.write_text("x")
    env = {k: v for k, v in os.environ.items() if not k.startswith("K3DM_TEST_LOCK")}
    env.update(HOME=str(tmp_path / "home"), K3DM_TEST_LOCK_DIR=str(blocker / "lock"))
    p = subprocess.run([sys.executable, str(LOCK), "--", *py("raise SystemExit(7)")], env=env, capture_output=True, text=True)
    assert p.returncode == 7 and "test lock unavailable:" in p.stderr

def test_command_that_leaves_a_child_frees_the_lock(tmp_path):
    env, folder = setup_env(tmp_path, K3DM_TEST_LOCK_WAIT="0")
    done = tmp_path / "child-done"
    cmd = (
        "import os,subprocess,sys\n"
        "fds=[]\n"
        "for fd in range(3,256):\n"
        " try: os.fstat(fd); fds.append(fd); os.set_inheritable(fd,True)\n"
        " except OSError: pass\n"
        "subprocess.Popen([sys.executable,'-c',\"import time;time.sleep(1);open(%r,'w').close()\"],"
        "start_new_session=True,close_fds=False,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)" % str(done)
    )
    p = subprocess.run([sys.executable, str(LOCK), "--", *py(cmd)], env=env, capture_output=True, timeout=2)
    assert p.returncode == 0 and not (folder / "test-lock.holder").exists()
    second, _ = invoke(tmp_path, *py("pass"), K3DM_TEST_LOCK_WAIT="0")
    assert second.returncode == 0
    deadline = time.monotonic() + 2
    while time.monotonic() < deadline and not done.exists():
        time.sleep(.02)
    assert done.exists()

def test_task_state_folder_is_not_used(tmp_path):
    env, folder = setup_env(tmp_path)
    env.pop("K3DM_TEST_LOCK_DIR")
    state1, state2 = tmp_path / "state1", tmp_path / "state2"
    state1.mkdir(); state2.mkdir()
    env1, env2 = dict(env, K3DM_STATE_DIR=str(state1)), dict(env, K3DM_STATE_DIR=str(state2))
    home_lock = Path(env["HOME"]) / ".local/state/k3d-manager"
    first = subprocess.Popen([sys.executable, str(LOCK), "--", *py("import time;time.sleep(.4)")], env=env1, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    wait_for(home_lock / "test-lock.holder")
    p = subprocess.run([sys.executable, str(LOCK), "--", *py("pass")], env=env2, capture_output=True, text=True, timeout=2)
    assert p.returncode == 0 and "test lock held by PID" in p.stderr
    assert (home_lock / "test-lock.jsonl").exists() and list(state1.iterdir()) == [] and list(state2.iterdir()) == []
    assert first.wait(timeout=2) == 0

def test_wrong_use(tmp_path):
    env, folder = setup_env(tmp_path)
    for argv in ([], ["--"], ["cmd"]):
        p = subprocess.run([sys.executable, str(LOCK), *argv], env=env, capture_output=True)
        assert p.returncode == 2
    for value in ("abc", "-1", "+5"):
        p = subprocess.run([sys.executable, str(LOCK), "--", "true"], env=dict(env, K3DM_TEST_LOCK_WAIT=value), capture_output=True)
        assert p.returncode == 2 and not folder.joinpath("test-lock").exists()
    p = subprocess.run([sys.executable, str(LOCK), "--", "not-a-real-command-k3dm"], env=env, capture_output=True)
    assert p.returncode == 127
    q = subprocess.run([sys.executable, str(LOCK), "--", *py("pass")], env=env, capture_output=True)
    assert q.returncode == 0 and lines(folder)[-1]["outcome"] == "free"

def test_second_signal_does_not_free_the_lock_early(tmp_path):
    env, folder = setup_env(tmp_path, K3DM_TEST_LOCK_WAIT="4")
    end = tmp_path / "end-time"
    code = f"import signal,time;signal.signal(signal.SIGTERM,signal.SIG_IGN);time.sleep(1);open({str(end)!r},'w').write(str(time.time()))"
    owner = subprocess.Popen([sys.executable, str(LOCK), "--", *py(code)], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    wait_for(folder / "test-lock.holder")
    second_start = tmp_path / "second-start"
    waiter = subprocess.Popen([sys.executable, str(LOCK), "--", *py(f"import time;open({str(second_start)!r},'w').write(str(time.time()))")], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    time.sleep(.1); owner.send_signal(signal.SIGTERM); time.sleep(.2); owner.send_signal(signal.SIGTERM)
    assert owner.wait(timeout=3) == 143 and waiter.wait(timeout=3) == 0 and end.exists()
    assert float(second_start.read_text()) >= float(end.read_text())

CLEAN = """
import sys; sys.path.insert(0, sys.argv[1])
import test_lock
print(test_lock._clean_args([sys.stdin.read()]))
"""

def clean(text):
    p = subprocess.run([sys.executable, "-B", "-c", CLEAN, str(ROOT / "scripts/lib")], input=text, capture_output=True, text=True, timeout=5)
    assert p.returncode == 0, p.stderr
    return p.stdout

def test_an_open_quote_with_many_backslashes_is_cleaned_quickly():
    for start in ('x --token "', 'x A="', 'x --password="'):
        assert "***" in clean(start + "\\!" * 60)

def test_touching_quoted_parts_are_hidden_as_one_value():
    for value in ('"aa1""bb2"', "'aa1''bb2'", '"aa1"bb2', "aa1'bb2'", "aa1\"bb2 cc3\""):
        for start in ("--password ", "--token ", "--username=", "A="):
            out = clean("x " + start + value + " end")
            assert "***" in out and "end" in out and not any(v in out for v in ("aa1", "bb2", "cc3")), (start, value, out)

def test_quoted_values_with_backslashes_stay_hidden():
    hidden = (
        'x --token "aa1 \\" bb2" end', 'x A="aa1 \\" bb2" end', 'x A="aa1 \\\\" end',
        'x --token "aa1 bb2\\" cc3', 'x A="aa1 bb2\\" cc3', 'x --token "aa1 bb2\\', 'x A="aa1 bb2\\',
        'x --token "aa1 \\\nbb2" end', 'x A="aa1 \\\nbb2" end',
    )
    for text in hidden:
        out = clean(text)
        assert "***" in out and not any(v in out for v in ("aa1", "bb2", "cc3")), (text, out)
        if text.endswith(" end"):
            assert "end" in out, (text, out)
