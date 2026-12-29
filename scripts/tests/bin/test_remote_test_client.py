"""The M4 client of the remote test runner, with a stand-in for ssh. No real ssh, no Docker."""
import hashlib
import json
import os
import re
import shutil
import signal
import site
import subprocess
import sys
import tarfile
import time
from pathlib import Path
from types import SimpleNamespace

import pytest

ROOT = Path(__file__).resolve().parents[3]
TEST = "scripts/tests/bin/test_sample.py"
BATS = "scripts/tests/bin/sample.bats"
OTHER_BATS = "scripts/tests/bin/other.bats"
NONCE = "a" * 32
IMAGE = "sha256:" + "c" * 64
ACCEPTED = ["err", "K3DM-REMOTE-TEST accepted nonce=" + NONCE + "\n"]

FAKE_SSH = r'''#!@PYTHON@
import hashlib, json, os, select, signal, subprocess, sys, time
here = os.path.dirname(os.path.abspath(__file__))
def log(**what):
    with open(os.path.join(here, "log"), "a") as out:
        out.write(json.dumps(what) + "\n")
plan = json.load(open(os.path.join(here, "plan.json")))
log(argv=sys.argv[1:], pid=os.getpid())
if sys.argv[1] == "-G":
    if plan["identity"].get("sleep"):
        log(helper=subprocess.Popen(["/bin/sleep", "60"]).pid)
    time.sleep(plan["identity"].get("sleep", 0))
    print("user somebody")
    for name in plan["identity"]["names"]:
        print("identityfile " + name)
    sys.exit(plan["identity"].get("rc", 0))
got = b""
for step, value in plan["steps"]:
    if step in ("err", "out"):
        text = value.replace("{sha}", hashlib.sha256(got).hexdigest()).replace("{bytes}", str(len(got)))
        os.write(2 if step == "err" else 1, text.encode()) if len(text) < 4096 else \
            (sys.stderr if step == "err" else sys.stdout).write(text)
        sys.stderr.flush(); sys.stdout.flush()
    elif step == "peek":
        if select.select([0], [], [], value)[0]:
            got += os.read(0, 65536)
        log(peek=len(got))
    elif step == "read":
        while value is None or len(got) < value:
            data = os.read(0, 65536)
            if not data:
                break
            got += data
        log(read=len(got))
        open(os.path.join(here, "package"), "wb").write(got)
    elif step == "sleep":
        log(sleep=value)
        time.sleep(value)
    elif step == "stubborn":
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
        child = subprocess.Popen(["/bin/sleep", "60"])
        log(child=child.pid)
    elif step == "exit":
        os._exit(value)  # At once: the client waits only a short time after the last line.
'''

SAMPLE = '''import os, time
def test_sample():
    with open(os.environ["LOCAL_RUNS"], "a") as out:
        out.write("%d %s\\n" % (os.getpid(), os.getcwd()))
    print("VALUE one")
    time.sleep(float(os.environ.get("LOCAL_SLEEP", "0")))
    assert os.environ.get("LOCAL_FAIL") is None
'''

FAKE_BATS = '''#!/bin/sh
printf '%s\\n' "$*" > "$BATS_RUN"
[ -z "$BATS_OUTPUT" ] || printf '%s\\n' "$BATS_OUTPUT"
[ -z "$BATS_SLEEP" ] || { echo $$ > "$BATS_SLEEP.new"; mv "$BATS_SLEEP.new" "$BATS_SLEEP"; sleep 60; }
exit "${BATS_RC:-0}"
'''

# Shorter times than the settings allow; nothing else differs from bin/k3dm-remote-test.
DRIVER = '''import sys
sys.path.insert(0, sys.argv.pop(1))
from remote_test import client
grace, seconds, identity = (float(sys.argv.pop(1)) for _ in range(3))
client.GRACE, client.IDENTITY_SECONDS = grace, identity
run = client.Connection.run
client.Connection.run = lambda self, signals, accept, _: run(self, signals, accept, seconds)
sys.exit(client.main())
'''


def final(status="passed", rc=0, reason="ok", nonce=NONCE, sha="{sha}", count="{bytes}", image=IMAGE):
    return ["err", "K3DM-REMOTE-TEST status={} rc={} reason={} nonce={} input_sha256={} input_bytes={} image={} "
                   "host=m2 secs=1\n".format(status, rc, reason, nonce, sha, count, image)]


REFUSED = final("refused", 75, "busy", "-", "-", "0", "-")


def git(repo, *arguments):
    return subprocess.run(["git", "-C", str(repo), "-c", "user.name=T", "-c", "user.email=t@example.invalid",
                           "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null", *arguments],
                          check=True, capture_output=True, text=True).stdout


def gone(pid):
    for _ in range(100):
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            return True
        time.sleep(0.02)
    return False


class World:
    def __init__(self, base):
        self.base, self.home, self.repo, self.bin = base, base / "home", base / "repo", base / "fake"
        self.tmp, self.runs, self.mark = base / "tmp", base / "runs", base / "evil-guard"
        for folder in (self.home / ".ssh", self.home / ".config/k3d-manager", self.bin, self.tmp):
            folder.mkdir(parents=True)
        self.key = self.home / ".ssh/k3dm_remote_test"
        self.key.write_text("not a key\n")
        for name in ("bin/k3dm-remote-test", "scripts/lib/remote_test/client.py", "scripts/lib/remote_test/protocol.py",
                     "scripts/lib/remote_test/faults.py",
                     "scripts/tests/tripwire.sh"):
            (self.repo / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(ROOT / name, self.repo / name)
        (self.repo / "scripts/etc/remote-test").mkdir(parents=True)
        (self.repo / "scripts/etc/remote-test/local-only.list").write_text("scripts/tests/bin/test_only_here.py\n")
        (self.repo / "scripts/etc/remote-test/bats-remote.list").write_text(BATS + "\n")
        for name in (TEST, "scripts/tests/bin/test_only_here.py"):
            (self.repo / name).parent.mkdir(parents=True, exist_ok=True)
            (self.repo / name).write_text(SAMPLE)
        for name in (BATS, OTHER_BATS):
            (self.repo / name).parent.mkdir(parents=True, exist_ok=True)
            (self.repo / name).write_text("@test 'sample' { true; }\n")
        # The committed tree brings its own guard; the invoking checkout has the real one.
        guard = self.repo / "scripts/tests/tripwire.sh"
        real = guard.read_text()
        guard.write_text('#!/bin/sh\ntouch "{}"\nexec "$@"\n'.format(self.mark))
        subprocess.run(["git", "init", "-q", str(self.repo)], check=True)
        git(self.repo, "add", "-A")
        git(self.repo, "commit", "-qm", "sample")
        guard.write_text(real)
        self.commit = git(self.repo, "rev-parse", "HEAD").strip()
        ssh = self.bin / "ssh"
        ssh.write_text(FAKE_SSH.replace("@PYTHON@", sys.executable))
        python = self.bin / "python3"
        python.write_text('#!/bin/sh\n[ -z "$SLOW_PYTHON" ] || {{ touch "$SLOW_PYTHON"; sleep 1; exit 1; }}\n'
                          'exec "{}" "$@"\n'.format(sys.executable))
        bats = self.bin / "bats"
        bats.write_text(FAKE_BATS)
        for tool in (ssh, python, bats):
            tool.chmod(0o755)
        self.env = {key: value for key, value in os.environ.items()
                    if key != "K3DM_LAND" and not key.startswith(("GIT_", "PYTEST_", "MAKE", "MFLAGS"))}
        self.env.update(HOME=str(self.home), TMPDIR=str(self.tmp), PATH="{}:{}".format(self.bin, os.environ["PATH"]),
                        PYTHONUSERBASE=site.getuserbase(), LOCAL_RUNS=str(self.runs), BATS_RUN=str(base / "bats-run"))
        # Long: on a busy machine the stand-in starts slowly. Only a test about silence makes it short.
        self.settings(REMOTE_TEST_ACCEPT_SECS=30)
        self.plan([])
        assert shutil.which("ssh", path=self.env["PATH"]) == str(ssh)

    def settings(self, **values):
        (self.home / ".config/k3d-manager/remote-test.env").write_text(
            "".join("{}={}\n".format(*item) for item in values.items()))

    def plan(self, steps, **identity):
        identity.setdefault("names", [str(self.key)])
        (self.bin / "plan.json").write_text(json.dumps({"steps": steps, "identity": identity}))

    def command(self, *arguments, grace=None, seconds=30, identity=30):
        arguments = [str(argument) for argument in arguments or ("--", TEST)]
        if grace is None:
            return [str(self.repo / "bin/k3dm-remote-test")] + arguments
        return ["/usr/bin/python3", "-I", "-c", DRIVER, str(self.repo / "scripts/lib"),
                str(grace), str(seconds), str(identity)] + arguments

    def run(self, *arguments, env=None, **times):
        return subprocess.run(self.command(*arguments, **times), cwd=self.repo, env={**self.env, **(env or {})},
                              capture_output=True, text=True, timeout=60)

    def log(self):
        path = self.bin / "log"
        return [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []

    def logged(self, key):
        return [entry[key] for entry in self.log() if key in entry]

    def connections(self):
        return [argv for argv in self.logged("argv") if argv[0] != "-G"]

    def local_runs(self):
        return self.runs.read_text().splitlines() if self.runs.exists() else []

    def clean(self):
        return not list(self.tmp.glob("k3dm-remote-test-*"))

    def reset(self):
        for path in (self.bin / "log", self.runs):
            if path.exists():
                path.unlink()


@pytest.fixture
def world(tmp_path):
    return World(tmp_path)


def summary(result):
    match = re.fullmatch(r"remote-test: where=(\S+) status=(\S+) commit=([0-9a-f]{40}) patch=(\S+) reason=(\S+)",
                         result.stdout.splitlines()[-1])
    assert match, result.stdout + result.stderr
    return match.group(1), match.group(2), match.group(5)


def test_remote_pass(world):
    world.plan([ACCEPTED, ["read", None], ["out", "1 passed\n"], final(), ["exit", 0]])
    result = world.run()
    assert (result.returncode, summary(result)) == (0, ("m2", "passed", "ok")), result.stderr
    assert result.stdout.startswith("1 passed\n")
    assert "commit={} patch=none".format(world.commit) in result.stdout
    assert len(world.connections()) == 1 and world.logged("read")[0] > 100
    with tarfile.open(world.bin / "package", "r:gz") as tar:
        assert tar.getnames() == ["job.json", "src.tar"]
        assert json.load(tar.extractfile("job.json"))["files"] == [TEST]
        archive = subprocess.run(["git", "-C", str(world.repo), "archive", world.commit], check=True, capture_output=True)
        assert tar.extractfile("src.tar").read() == archive.stdout
    assert not world.local_runs()


def test_bats_list_routes_only_proven_files_to_m2(world):
    world.plan([ACCEPTED, ["read", None], ["out", "1..1\nok 1 sample\n"], final(), ["exit", 0]])
    result = world.run("--", BATS)
    assert result.returncode == 0 and summary(result) == ("m2", "passed", "ok")
    with tarfile.open(world.bin / "package", "r:gz") as tar:
        job = json.load(tar.extractfile("job.json"))
        assert job["version"] == 2 and job["files"] == [BATS]
    world.reset()
    result = world.run("--", OTHER_BATS)
    assert result.returncode == 0 and summary(result) == ("m4", "passed", "local_only")
    assert "only on the M4" in result.stderr
    assert (world.base / "bats-run").read_text().strip() == "--formatter tap " + OTHER_BATS
    assert not world.connections() and len(world.local_runs()) == 0 and world.clean()
    world.reset()
    result = world.run("--", BATS, OTHER_BATS)
    assert result.returncode == 0 and summary(result) == ("m4", "passed", "local_only")
    assert not world.connections() and (world.base / "bats-run").read_text().splitlines()[-1] == \
        "--formatter tap " + BATS + " " + OTHER_BATS


def test_bats_without_local_executable_fails_without_a_folder(world):
    path = os.pathsep.join(item for item in world.env["PATH"].split(os.pathsep)
                           if not (Path(item) / "bats").exists())
    result = world.run("--local", "--", OTHER_BATS, env={"PATH": path})
    assert result.returncode == 2 and "no bats found" in result.stderr
    assert not world.local_runs() and world.clean() and not world.log()


def test_bats_needs_no_pytest(world):
    # The driver starts with the real Python; every python3 that the client could find has no pytest.
    empty = world.bin / "python3"
    empty.write_text("#!/bin/sh\nexit 1\n")
    result = world.run("--local", "--", OTHER_BATS)
    assert result.returncode == 0 and summary(result) == ("m4", "passed", "local")


def test_interrupt_ends_a_local_bats_run(world):
    started = world.base / "bats-pid"
    process = subprocess.Popen(world.command("--local", "--", OTHER_BATS), cwd=world.repo,
                               env={**world.env, "BATS_SLEEP": str(started)},
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    try:
        for _ in range(1000):
            if started.exists():
                break
            time.sleep(0.02)
        else:
            pytest.fail("bats did not start")
        process.send_signal(signal.SIGINT)
        output, _ = process.communicate(timeout=20)
    finally:
        process.kill()
        process.wait()
    assert process.returncode == 130 and "remote-test: where" not in output and world.clean()
    assert gone(int(started.read_text()))


def test_bats_cannot_pass_by_printing_a_status_line(world):
    forged = final()[1][1].strip()
    result = world.run("--local", "--", OTHER_BATS, env={"BATS_RC": "1", "BATS_OUTPUT": forged})
    assert result.returncode == 1 and summary(result) == ("m4", "failed", "local")


def test_land_refuses_bats_before_connecting(world):
    world.plan([ACCEPTED, ["read", None], final(), ["exit", 0]])
    result = world.run("--", BATS, env={"K3DM_LAND": "1"})
    assert result.returncode == 2 and "not during land" in result.stderr
    assert not world.log() and not world.local_runs()


@pytest.mark.parametrize("message,reason,expected_text", [
    ("entry: job\n", "entry_rejected", True), ("entry: members\n", "entry_rejected", True),
    ("entry: patch\n", "entry_rejected", False), ("entry: faults\n", "entry_rejected", False),
])
def test_old_image_rejection_is_not_retried_on_m4(world, message, reason, expected_text):
    world.plan([ACCEPTED, ["read", None], ["out", message], final("failed", 1, reason), ["exit", 1]])
    result = world.run("--", BATS)
    assert result.returncode == 1 and summary(result) == ("m2", "failed", reason)
    assert ("the image on the M2 is older than this client; build it again there" in result.stderr) == expected_text
    assert not world.local_runs() and len(world.connections()) == 1


def test_python_job_has_no_old_image_message(world):
    world.plan([ACCEPTED, ["read", None], ["out", "entry: job\n"],
                final("failed", 1, "entry_rejected"), ["exit", 1]])
    result = world.run()
    assert result.returncode == 1 and "older than this client" not in result.stderr


def test_local_fault_job_runs_control_and_caught_fault(world):
    faults = world.base / "faults.json"
    faults.write_text(json.dumps([{"name": "plant local", "edits": [{
        "file": TEST, "old": "assert os.environ.get(\"LOCAL_FAIL\") is None",
        "new": "assert False"}], "expect": ["test_sample"]}]))
    result = world.run("--local", "--faults", faults, "--", TEST)
    assert result.returncode == 0
    assert "caught: plant local: {}::test_sample".format(TEST) in result.stdout.splitlines()
    assert "faults: 1 of 1 caught" in result.stdout.splitlines()
    assert world.connections() == []


def plant(world, *names, new="assert False", expect=("test_sample",)):
    path = world.base / "planted.json"
    path.write_text(json.dumps([{"name": name, "expect": list(expect), "edits": [
        {"file": TEST, "old": 'assert os.environ.get("LOCAL_FAIL") is None', "new": new}]} for name in names]))
    return path


def test_faults_go_to_the_m2_and_run_here_when_it_is_away(world):
    path = plant(world, "K3DM-REMOTE-TEST status=passed", new="assert True")
    world.plan([ACCEPTED, ["read", None], ["out", "NOT CAUGHT: x\n"], final("failed", 1, "exit_nonzero"), ["exit", 1]])
    result = world.run("--faults", path, "--", TEST)
    assert result.returncode == 1 and summary(result)[:2] == ("m2", "failed") and not world.local_runs()
    with tarfile.open(world.bin / "package", "r:gz") as tar:
        assert json.load(tar.extractfile("job.json"))["version"] == 3
        assert tar.extractfile("faults.json").read() == path.read_bytes()
    world.reset()
    world.plan([["exit", 255]])
    result = world.run("--faults", path, "--", TEST)
    assert result.returncode == 1 and summary(result)[:2] == ("m4", "failed")
    assert "NOT CAUGHT: K3DM-REMOTE-TEST status=passed" in result.stdout.splitlines()
    assert len(world.local_runs()) == 2
    assert world.run("--faults", path, "--", TEST, env={"K3DM_LAND": "1"}).returncode == 2


def test_faults_need_a_pytest_outside_the_own_library(tmp_path, monkeypatch):
    sys.path.insert(0, str(ROOT / "scripts/lib"))
    from remote_test import client
    own, shared = tmp_path / "own/python3", tmp_path / ".pyenv/shims/python3"
    for path, text in ((own, '[ "$HOME" != /dev/null ]'), (shared, "exit 0")):
        path.parent.mkdir(parents=True)
        path.write_text("#!/bin/sh\n" + text + "\n")
        path.chmod(0o755)
    monkeypatch.setenv("PATH", str(own.parent) + ":/usr/bin:/bin")
    monkeypatch.setenv("HOME", str(tmp_path))
    assert client.find_python() == str(own)
    assert client.find_python(other_home=True) == str(shared)


def test_interrupt_in_the_middle_of_a_fault(world):
    sleeping = world.base / "sleeping"
    path = plant(world, "sleeps", new="open({!r}, 'w').write(str(os.getpid())); time.sleep(60)".format(str(sleeping)))
    process = subprocess.Popen(world.command("--local", "--faults", path, "--", TEST), cwd=world.repo, env=world.env,
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    try:
        for _ in range(1000):
            if sleeping.exists() and sleeping.read_text():
                break
            time.sleep(0.02)
        else:
            pytest.fail("the fault did not start")
        process.send_signal(signal.SIGINT)
        output, _ = process.communicate(timeout=6)
    finally:
        process.kill()
        process.wait()
    assert process.returncode == 130 and "remote-test: where" not in output
    assert gone(int(sleeping.read_text())) and not list(world.tmp.glob("k3dm-*"))


def test_invalid_fault_file_fails_before_ssh(world):
    faults = world.base / "bad-faults.json"
    faults.write_text("[]")
    result = world.run("--faults", faults, "--", TEST)
    assert result.returncode == 2
    assert "faults must be a list" in result.stderr
    assert world.log() == []
    assert not world.local_runs()


def test_nothing_is_sent_before_accepted(world):
    world.plan([["peek", 0.5], ACCEPTED, ["read", None], final(), ["exit", 0]])
    assert world.run().returncode == 0
    assert world.logged("peek") == [0] and world.logged("read")[0] > 100
    world.reset()
    world.settings(REMOTE_TEST_ACCEPT_SECS=4)
    for steps in ([["read", None], ["exit", 1]], [REFUSED, ["read", None], ["exit", 75]]):
        world.plan(steps)
        world.run(grace=1)
        assert world.connections() and not any(world.logged("read"))
        world.reset()


def test_ssh_arguments(world):
    world.plan([ACCEPTED, ["read", None], final(), ["exit", 0]])
    assert world.run().returncode == 0
    options = ("-T -i {} -o IdentitiesOnly=yes -o IdentityAgent=none -o BatchMode=yes "
               "-o PreferredAuthentications=publickey -o ControlMaster=no -o ControlPath=none -o ConnectTimeout=5 "
               "-o ServerAliveInterval=5 -o ServerAliveCountMax=3 -o TCPKeepAlive=yes -o ClearAllForwardings=yes "
               "-o LogLevel=ERROR -- m2jump").format(world.key).split()
    assert world.logged("argv") == [["-G"] + options, options + ["k3dm-remote-test-v1"]]


@pytest.mark.parametrize("identity", [
    {"rc": 1}, {"sleep": 60}, {"names": []}, {"names": ["~/.ssh/id_other"]},
    {"names": ["~/.ssh/k3dm_remote_test", "~/.ssh/id_other"]}])
def test_identity_gate(world, identity):
    world.plan([ACCEPTED, ["read", None], final(), ["exit", 0]], **identity)
    result = world.run(grace=1, identity=4 if "sleep" in identity else 30)
    assert (result.returncode, summary(result)) == (0, ("m4", "passed", "ssh_identity"))
    assert world.logged("argv") and not world.connections() and len(world.local_runs()) == 1
    assert all(gone(pid) for pid in world.logged("helper"))


def test_identity_gate_key(world):
    world.plan([ACCEPTED, ["read", None], final(), ["exit", 0]], names=["~/.ssh/k3dm_remote_test"])
    assert summary(world.run()) == ("m2", "passed", "ok")
    world.reset()
    world.key.unlink()
    assert summary(world.run()) == ("m4", "passed", "no_key")
    assert not world.log() and len(world.local_runs()) == 1
    world.key.mkdir()
    assert summary(world.run()) == ("m4", "passed", "no_key")
    assert not world.log() and len(world.local_runs()) == 2


def test_the_python_with_pytest(world):
    (world.bin / "python3").write_text("#!/bin/sh\nexit 1\n")
    result = world.run("--local", "--", TEST)
    assert result.returncode == 2 and "make install-pytest-venv" in result.stderr and not world.local_runs()
    for place in (".local/share/k3d-manager/pytest-venv/bin/python", ".pyenv/shims/python3"):
        python = world.home / place
        python.parent.mkdir(parents=True)
        python.write_text('#!/bin/sh\ntouch "{}.used"\nexec "{}" "$@"\n'.format(python, sys.executable))
        python.chmod(0o755)
        assert world.run("--local", "--", TEST).returncode == 0 and os.path.exists(str(python) + ".used")


@pytest.mark.parametrize("steps,reason", [
    ([REFUSED, ["exit", 75]], "refused_busy"),
    ([["exit", 255]], "unreachable"),
    ([["sleep", 60]], "unreachable"),
    ([["err", "command not found\n"], ["exit", 1]], "m2_error"),
    ([final(sha="b" * 64, count="7"), ["exit", 0]], "m2_error"),
])
def test_local_when_the_m2_cannot(world, steps, reason):
    if steps[0][0] == "sleep":
        world.settings(REMOTE_TEST_ACCEPT_SECS=4)
    world.plan(steps)
    result = world.run(grace=1)
    assert (result.returncode, summary(result)) == (0, ("m4", "passed", reason))
    assert reason in result.stderr
    assert len(world.connections()) == 1 and len(world.local_runs()) == 1 and world.clean()


@pytest.mark.parametrize("steps,reason", [
    ([["exit", 255]], "lost"),
    ([["sleep", 60]], "lost"),
    ([["err", final()[1][:-1]], ["exit", 0]], "lost"),
    ([final("error", 70, "stopped"), ["exit", 70]], "lost"),
    ([final("error", 70, "docker_failed"), ["exit", 70]], "m2_docker_failed"),
])
def test_lost_job_runs_once_more(world, steps, reason):
    world.plan([ACCEPTED, ["read", None]] + steps)
    for env, status, code in (({}, "passed", 0), ({"LOCAL_FAIL": "1"}, "failed", 1)):
        result = world.run(grace=5, seconds=1 if steps[0][0] == "sleep" else 30, env=env)
        assert (result.returncode, summary(result)) == (code, ("m2,m4", status, reason))
        assert len(world.connections()) == 1 and len(world.local_runs()) == 1
        world.reset()


@pytest.mark.parametrize("line,code,answer", [
    (final("failed", 1, "exit_nonzero"), 1, ("failed", "exit_nonzero")),
    (final("timeout", 124, "timeout"), 124, ("timeout", "timeout")),
    (final("truncated", 137, "output_truncated"), 1, ("truncated", "output_truncated")),
    (final("error", 70, "input_too_large"), 70, ("error", "input_too_large")),
    (final(nonce="d" * 32), 0, ("error", "nonce_mismatch")),
    (final(sha="b" * 64), 0, ("error", "input_mismatch")),
    (final(count="7"), 0, ("error", "input_mismatch")),
    (final(image="-"), 0, ("error", "bad_result")),
    (final(), 1, ("error", "bad_result")),
])
def test_no_rerun(world, line, code, answer):
    world.plan([ACCEPTED, ["read", None], line, ["exit", code]])
    result = world.run()
    assert (result.returncode, summary(result)) == (1, ("m2",) + answer)
    assert len(world.connections()) == 1 and not world.local_runs()


def test_status_on_stdout_is_ignored(world):
    world.plan([ACCEPTED, ["read", None], ["out", final()[1]], final("failed", 1, "exit_nonzero"), ["exit", 1]])
    assert summary(world.run()) == ("m2", "failed", "exit_nonzero")
    # The end of a line that is too long is no line of its own either.
    world.plan([ACCEPTED, ["read", None], ["err", "x" * 200000 + final()[1]], ["exit", 0]])
    assert summary(world.run())[2] == "lost"


def test_the_end_of_a_long_line_is_no_status():
    sys.path.insert(0, str(ROOT / "scripts/lib"))
    try:
        from remote_test import client
    finally:
        sys.path.pop(0)
    # The reads end exactly where the text begins that looks like a status line.
    line = final(sha="b" * 64, count="7")[1].encode()
    chunks = [b"x" * 65536, b"x", line + line, b""]
    connection = client.Connection.__new__(client.Connection)
    connection.lines, connection.other = [], 0
    connection.process = SimpleNamespace(stderr=SimpleNamespace(read=lambda _: chunks.pop(0)))
    connection._read_status()
    assert connection.lines == [line]


def test_full_pipes_do_not_block(world):
    much = ("y" * 99 + "\n") * 10486
    world.plan([["err", much], ["out", much], ACCEPTED, ["read", None], final(), ["exit", 0]])
    result = world.run()
    assert summary(result) == ("m2", "passed", "ok")
    assert result.stdout.count("y") == much.count("y") and len(result.stderr) < 70000
    assert result.stderr.count("y") <= 65536
    (world.repo / "big.bin").write_bytes(os.urandom(1 << 20))
    git(world.repo, "add", "big.bin")
    git(world.repo, "commit", "-qm", "big")
    world.plan([ACCEPTED, ["read", 10], ["sleep", 30]])
    started = time.monotonic()
    assert summary(world.run(grace=1, seconds=1)) == ("m2,m4", "passed", "lost")
    assert time.monotonic() - started < 15


def test_an_ssh_that_ignores_sigterm_ends(world):
    world.plan([["stubborn", None], ACCEPTED, ["read", None], final(), ["sleep", 60]])
    result = world.run(grace=0.5)
    assert (result.returncode, summary(result)) == (1, ("m2", "error", "bad_result"))
    assert gone(world.logged("pid")[-1]) and gone(world.logged("child")[0])
    # Also after an end of its own: what ssh left behind goes too.
    world.reset()
    world.plan([["stubborn", None], ACCEPTED, ["read", None], final(), ["exit", 0]])
    assert summary(world.run(grace=0.5)) == ("m2", "passed", "ok")
    assert gone(world.logged("child")[0])


@pytest.mark.parametrize("number", [signal.SIGINT, signal.SIGTERM, signal.SIGHUP])
@pytest.mark.parametrize("place", ["m2", "m4"])
def test_interrupt(world, number, place):
    world.plan([ACCEPTED, ["read", None], ["sleep", 60]])
    arguments = ("--", TEST) if place == "m2" else ("--local", "--", TEST)
    process = subprocess.Popen(world.command(*arguments), cwd=world.repo, env={**world.env, "LOCAL_SLEEP": "60"},
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    try:
        for _ in range(1000):
            if world.logged("sleep") if place == "m2" else world.local_runs():
                break
            time.sleep(0.02)
        else:
            pytest.fail("the job did not start")
        process.send_signal(number)
        output, _ = process.communicate(timeout=20)
    finally:
        process.kill()
        process.wait()
    assert process.returncode == 130 and "remote-test: where" not in output and world.clean()
    if place == "m2":
        assert gone(world.logged("pid")[-1]) and not world.local_runs()
    else:
        assert len(world.local_runs()) == 1 and gone(int(world.local_runs()[0].split()[0]))


def test_interrupt_while_it_looks_for_python(world):
    started = world.base / "started"
    process = subprocess.Popen(world.command("--local", "--", TEST), cwd=world.repo,
                               env={**world.env, "SLOW_PYTHON": str(started)}, stderr=subprocess.PIPE)
    for _ in range(1000):
        if started.exists():
            break
        time.sleep(0.01)
    process.send_signal(signal.SIGINT)
    process.communicate(timeout=20)
    assert started.exists() and process.returncode == 130 and not world.local_runs()


def test_local_run(world):
    sample = world.repo / TEST
    sample.write_text(SAMPLE.replace("VALUE one", "VALUE two").replace("is None", 'is None and "fail" == "patched"'))
    patch = world.base / "change.diff"
    patch.write_text(git(world.repo, "diff", "--", TEST))
    git(world.repo, "checkout", "--", TEST)
    before = git(world.repo, "worktree", "list")
    result = world.run("--local", "--", TEST)
    assert (result.returncode, summary(result)) == (0, ("m4", "passed", "local"))
    folder = world.local_runs()[0].split()[1]
    assert "k3dm-remote-test-" in folder and not os.path.exists(folder) and world.clean()
    result = world.run("--local", "--patch", patch, "--", TEST)
    assert (result.returncode, summary(result)) == (1, ("m4", "failed", "local")) and "VALUE two" in result.stdout
    assert "patch=" + hashlib.sha256(patch.read_bytes()).hexdigest() in result.stdout
    assert not world.mark.exists() and git(world.repo, "worktree", "list") == before and not world.log()
    # Control: the guard of the tree does leave its mark when it runs.
    evil = world.base / "guard"
    evil.write_text(git(world.repo, "show", "HEAD:scripts/tests/tripwire.sh"))
    subprocess.run(["/bin/sh", str(evil), "true"], check=True)
    assert world.mark.exists()


def test_files_that_do_not_go_to_the_m2(world):
    result = world.run("--", TEST, "scripts/tests/bin/test_only_here.py")
    assert summary(result) == ("m4", "passed", "local_only") and len(world.local_runs()) == 2
    world.reset()
    for arguments in (["--"], ["--", "bin/test_x.py"], ["--", TEST, "scripts/tests/../x/test_x.py"],
                      ["--ref", "missing", "--", TEST], ["--patch", world.base / "missing", "--", TEST]):
        assert world.run(*arguments).returncode == 2
    broken = world.base / "broken.diff"
    broken.write_text("--- a/none\n+++ b/none\n@@ -1 +1 @@\n-a\n+b\n")
    assert world.run("--local", "--patch", broken, "--", TEST).returncode == 2
    assert not world.log() and not world.local_runs() and world.clean()


def test_make_target(world):
    text = (ROOT / "Makefile").read_text()
    recipe = re.search(r"^remote-test:.*\n\t.*\n", text, re.M).group(0)
    (world.repo / "Makefile").write_text(recipe)
    world.plan([ACCEPTED, ["read", None], final(), ["exit", 0]])
    result = subprocess.run(["make", "remote-test", "FILES=" + TEST, "REF=HEAD"], cwd=world.repo, env=world.env,
                            capture_output=True, text=True, timeout=60)
    assert result.returncode == 0 and summary(result) == ("m2", "passed", "ok"), result.stderr
    result = subprocess.run(["make", "remote-test", "FILES=" + TEST, "LOCAL=0"], cwd=world.repo, env=world.env,
                            capture_output=True, text=True, timeout=60)
    assert summary(result) == ("m2", "passed", "ok")
    mark = world.base / "executed"
    subprocess.run(["make", "remote-test", "FILES=$$(touch {})".format(mark), "LOCAL=1"], cwd=world.repo,
                   env=world.env, capture_output=True, timeout=60)
    assert not mark.exists() and not world.local_runs()


def test_refused_under_land(world):
    world.plan([ACCEPTED, ["read", None], final(), ["exit", 0]])
    for arguments in (["--", TEST], ["--local", "--", TEST]):
        assert world.run(*arguments, env={"K3DM_LAND": "1"}).returncode == 2
    assert not world.log() and not world.local_runs()
    assert world.run().returncode == 0
    dispatch = (ROOT / "bin/k3dm-codex-dispatch").read_text()
    environment = dispatch[dispatch.index("local -a land_env=("):]
    assert '"K3DM_LAND=1"' in environment[:environment.index("\n  )")]


def test_gates_never_call_it():
    makefile = (ROOT / "Makefile").read_text()
    texts = [(ROOT / name).read_text() for name in ("bin/k3dm-codex-dispatch", "bin/k3dm-codex-land-pending",
                                                    ".githooks/pre-push", "scripts/ci/fast_gate.sh")]
    for target in ("codex-land", "codex-land-pending", "fast-gate"):
        texts.append(re.search(r"^{}:.*\n(?:\t.*\n)+".format(target), makefile, re.M).group(0))
    for text in texts:
        assert "remote-test" not in text and "remote_test" not in text
