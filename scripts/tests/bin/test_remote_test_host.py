"""The M2 job server (`remote_test.serve`) as a real child process, with a stand-in for docker."""
import ast
import fcntl
import hashlib
import json
import os
import re
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

import pytest

ROOT = Path(os.environ.get("REMOTE_TEST_ROOT") or Path(__file__).resolve().parents[3])
LIB = ROOT / "scripts/lib"
sys.path.insert(0, str(LIB))
from remote_test import host as remote_host  # noqa: E402
from remote_test import serve as remote_serve  # noqa: E402
IMAGE = "sha256:" + "a" * 64
LABEL = "k3dm.remote-test=1"
# Shapes of the real tools, m2-air, capture C5, 2026-12-24.
AC = "Now drawing from 'AC Power'\n -InternalBattery-0 (id=1)\t100%; charged; 0:00 remaining present: true\n"
BATTERY = AC.replace("AC Power", "Battery Power")
MEMORY = "The system has 17179869184 (1048576 pages with a page size of 16384).\n\nSystem-wide memory free percentage: {}%\n"

FAKE_DOCKER = r'''
import json, os, signal, sys, time
from pathlib import Path
home = Path(__file__).resolve().parent
plan = json.loads((home / "plan.json").read_text())
box = home / "containers"
args = sys.argv[1:]
def log(what):
    with open(home / "log", "a") as f:
        f.write(json.dumps([what, args, time.time()]) + "\n")
log("start")
(home / "environment").write_text(json.dumps([sorted(os.environ), os.environ.get("HOME")]))
if args[0] == "version":
    time.sleep(plan.get("version_sleep", 0))
    sys.exit(plan.get("version", 0))
if args[0] == "image":
    print(plan.get("id", "sha256:" + "a" * 64))
    sys.exit(0)
if args[:2] == ["container", "inspect"]:
    with open(home / "log") as f:
        count = sum(1 for line in f if json.loads(line)[1][:2] == ["container", "inspect"])
    delays = plan.get("inspect_delays", [])
    delay = delays[min(count - 1, len(delays) - 1)] if delays else plan.get("inspect_sleep", 0)
    time.sleep(delay)
    log("inspect ends")
    sys.exit(plan.get("inspect_rc", 0))
if args[0] == "ps":
    if plan.get("sleep_until") and not Path(plan["sleep_until"]).exists() and "ps" in plan.get("sleep_ops", []):
        sys.exit(1)
    time.sleep(plan.get("ps_sleep", 0))
    log("ps ends")
    os.write(1, bytes(plan.get("ps_bytes", [])))
    print("\n".join(p.name for p in box.iterdir()))
    sys.exit(plan.get("ps", 0))
if args[0] == "rm":
    if plan.get("sleep_until") and not Path(plan["sleep_until"]).exists() and "rm" in plan.get("sleep_ops", []):
        sys.exit(1)
    if plan.get("rm"):
        sys.exit(plan["rm"])
    missing = 0
    for name in args[2:]:
        try:
            (box / name).unlink()
        except FileNotFoundError:
            missing = 1
    log("removed")
    sys.exit(missing)
name = args[args.index("--name") + 1]
mine = box / name
time.sleep(plan.get("late", 0))
mine.write_text(str(os.getpid()))
if plan.get("late"):
    time.sleep(60)
def gone():
    return not mine.exists()
def answers_missing():
    with open(home / "log") as f:
        return sum(1 for line in f if json.loads(line)[0] == "inspect ends") < plan.get("until_answers", 0)
def leave(code):
    if mine.exists():
        mine.unlink()
    os._exit(code)
if plan.get("read", True):
    while os.read(0, 65536):
        pass
elif plan.get("close_stdin"):
    os.close(0)
for piece in plan.get("print", []):
    os.write(1, piece.encode())
if plan.get("print_stderr"):
    os.write(2, plan["print_stderr"].encode())
end = time.time() + plan.get("sleep", 0)
flood = plan.get("flood")
if flood:
    os.set_blocking(1, False)
limit = time.time() + 30
while time.time() < end or (answers_missing() and time.time() < limit):
    if gone():
        os._exit(plan.get("exit_when_removed", 0))
    if flood:
        try:
            os.write(1, b"x" * 4096)
        except BlockingIOError:
            pass
        except OSError:
            pass
    time.sleep(0.01)
if plan.get("hold_output"):
    if os.fork() == 0:
        os.setsid()
        time.sleep(9)
        os._exit(0)
if plan.get("kill_client"):
    os.kill(os.getpid(), signal.SIGKILL)
leave(plan.get("exit", 0))
'''

STARTER = r'''
import json, os, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from remote_test.serve import Config, serve
values = json.loads(sys.argv[2])
values["home"] = Path(values["home"])
code = 70
try:
    code = serve(Config(**values))
finally:
    os._exit(code)
'''


class Host:
    """A home folder with stand-ins, and `serve` processes in it."""

    def __init__(self, home):
        self.home = home
        self.tools = home / "tools"
        (self.tools / "containers").mkdir(parents=True)
        self.state = home / ".k3dm/remote-test"
        self.state.mkdir(parents=True)
        self.settings = home / ".config/k3d-manager/remote-test.env"
        self.settings.parent.mkdir(parents=True)
        self.settings.write_text("REMOTE_TEST_IMAGE=" + IMAGE + "\n")
        self.settings.chmod(0o600)
        self.script("docker", FAKE_DOCKER)
        self.says("pmset", AC)
        self.says("memory_pressure", MEMORY.format(60))
        self.plan()
        self.started = []

    def script(self, name, body):
        path = self.tools / name
        path.write_text("#!" + sys.executable + " -I\n" + body)
        path.chmod(0o755)

    def says(self, name, text):
        self.script(name, "import sys\nsys.stdout.write(" + repr(text) + ")\n")

    def plan(self, **values):
        (self.tools / "plan.json").write_text(json.dumps(values))

    def start(self, stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=None, start_new_session=False, **limits):
        assert str(self.home) != os.environ["HOME"]
        values = {"home": str(self.home), "docker": str(self.tools / "docker"),
                  "pmset": str(self.tools / "pmset"), "memory_pressure": str(self.tools / "memory_pressure")}
        process = subprocess.Popen(
            [sys.executable, "-I", "-c", STARTER, str(LIB), json.dumps({**values, **limits})],
            stdin=stdin, stdout=stdout, stderr=subprocess.PIPE, env={**os.environ, **(env or {})}, start_new_session=start_new_session)
        self.started.append(process)
        return process

    def run(self, data=b"job", **options):
        process = self.start(**options)
        out, err = process.communicate(data, timeout=30)
        return Result(process.returncode, out, err)

    def calls(self, first=None, what="start"):
        log = self.tools / "log"
        rows = [json.loads(line) for line in log.read_text().splitlines()] if log.exists() else []
        return [args for kind, args, _ in rows if kind == what and first in (None, args[0])]

    def containers(self):
        return sorted(p.name for p in (self.tools / "containers").iterdir())

    def wait_for(self, check, seconds=10):
        end = time.monotonic() + seconds
        while not check():
            assert time.monotonic() < end, "waited too long"
            time.sleep(0.01)

    def running(self):
        """Wait until the stand-in container of the last job runs."""
        self.wait_for(self.containers)

    def job_name(self):
        args = self.calls("run")[-1]
        return args[args.index("--name") + 1]

    def assert_clean(self):
        """After a job: its container was removed, nothing is left, and the next job is accepted."""
        name = self.job_name()
        assert ["rm", "-f", name] in self.calls("rm")
        assert self.containers() == []
        ours = subprocess.run(["pgrep", "-f", str(self.tools / "docker")], capture_output=True, text=True)
        assert ours.stdout == ""
        self.plan()
        after = self.run()
        assert (after.code, after.final["status"]) == (0, "passed"), after.err


class Result:
    def __init__(self, code, out, err):
        self.code = code
        self.out = out
        self.err = err.decode()
        self.lines = self.err.splitlines()
        self.final = parse(self.lines[-1]) if self.lines else {}

    @property
    def accepted(self):
        found = [re.fullmatch(r"K3DM-REMOTE-TEST accepted nonce=([0-9a-f]{32})", line) for line in self.lines]
        nonces = [match.group(1) for match in found if match]
        assert len(nonces) <= 1
        return nonces[0] if nonces else None

    def short(self):
        return self.code, self.final["status"], self.final["rc"], self.final["reason"]


def parse(line):
    match = re.fullmatch(
        r"K3DM-REMOTE-TEST status=(?P<status>\w+) rc=(?P<rc>\d+) reason=(?P<reason>\w+) "
        r"nonce=(?P<nonce>[0-9a-f]{32}|-) input_sha256=(?P<sha>[0-9a-f]{64}|-) input_bytes=(?P<bytes>\d+) "
        r"image=(?P<image>sha256:[0-9a-f]{64}|-) host=(?P<host>[A-Za-z0-9_-]+) secs=(?P<secs>\d+)", line)
    assert match, line
    return match.groupdict()


@pytest.fixture
def host(tmp_path):
    made = Host(tmp_path)
    yield made
    made.plan()  # Docker answers again, so a cleaner that this test left ends at its next try.
    for process in made.started:
        if process.poll() is None:
            process.kill()
        process.wait()
        for stream in (process.stdin, process.stdout, process.stderr):
            if stream:
                stream.close()
    subprocess.run(["pkill", "-9", "-f", str(made.tools / "docker")], check=False)


def finish(process, seconds=20):
    """The end of a job whose stdin and stdout the test handles itself."""
    code = process.wait(timeout=seconds)
    return Result(code, b"", process.stderr.read())


def test_sealed(host):
    result = host.run()
    assert result.short() == (0, "passed", "0", "ok")
    assert host.calls("run") == [[
        "run", "-i", "--rm", "--pull=never", "--name", host.job_name(), "--label", LABEL,
        "--network", "none", "--read-only",
        "--tmpfs", "/work:rw,exec,nosuid,nodev,size=768m,mode=1777",
        "--tmpfs", "/tmp:rw,exec,nosuid,nodev,size=256m,mode=1777",
        "--user", "10001:10001", "--cap-drop", "ALL", "--security-opt", "no-new-privileges",
        "--cpus", "2", "--memory", "2g", "--memory-swap", "2g", "--pids-limit", "512",
        "--ipc", "none", "--log-driver", "none", IMAGE]]
    assert re.fullmatch(r"k3dm-rt-[0-9a-f]{16}", host.job_name())
    names, home = json.loads((host.tools / "environment").read_text())
    assert set(names) - {"__CF_USER_TEXT_ENCODING", "LC_CTYPE"} == {"HOME", "PATH"} and home == str(host.home)


def test_docker_stops_answering_during_job(host):
    host.plan(sleep=60, inspect_sleep=60)
    result = host.run(timeout=1, health_interval=0.02, health_timeout=0.15)
    assert result.short() == (70, "error", "70", "docker_failed")
    notices = [line for line in result.lines if line == "remote-test: the M2 does not answer for this job, waiting"]
    assert len(notices) == 1
    assert len(host.calls("container")) == 3
    assert host.containers() == []
    host.assert_clean()


def test_one_slow_inspect_then_good_answers_passes(host):
    host.plan(until_answers=2, inspect_delays=[60, 0, 0])
    result = host.run(health_interval=0.02, health_timeout=1.5)
    assert result.short() == (0, "passed", "0", "ok")
    assert result.lines.count("remote-test: the M2 does not answer for this job, waiting") == 1
    assert len(host.calls("container")) >= 2


def test_misses_reset_after_good_inspect(host):
    host.plan(until_answers=2, inspect_delays=[60, 60, 0, 60, 60, 0])
    result = host.run(health_interval=0.02, health_timeout=1.5)
    assert result.short() == (0, "passed", "0", "ok")
    assert result.lines.count("remote-test: the M2 does not answer for this job, waiting") == 2, host.calls("container")


def test_inspect_error_is_an_answer(host):
    host.plan(sleep=1.5, inspect_rc=1)
    result = host.run(health_interval=0.02, health_timeout=2)
    assert result.short() == (0, "passed", "0", "ok")
    assert len(host.calls("container")) >= 4
    assert "remote-test: the M2 does not answer for this job, waiting" not in result.lines


def test_stop_switch_ends_while_inspect_is_missing(host):
    host.plan(sleep=60, inspect_sleep=60)
    process = host.start(health_interval=0.02, health_timeout=0.4)
    process.stdin.close()
    host.wait_for(lambda: host.calls("container"))
    (host.state / "stop").touch()
    began = time.monotonic()
    result = finish(process, seconds=3)
    assert time.monotonic() - began < 0.6
    assert result.short() == (70, "error", "70", "stopped")
    assert host.containers() == []
    (host.state / "stop").unlink()
    host.plan()
    assert host.run().short() == (0, "passed", "0", "ok")


def test_client_command_is_ignored(host, tmp_path):
    mark = tmp_path / "mark"
    result = host.run(env={"SSH_ORIGINAL_COMMAND": "touch " + str(mark)})
    assert result.code == 0
    assert not mark.exists()


REFUSALS = {
    "off": lambda h: (h.state / "off").touch(),
    "battery": lambda h: h.says("pmset", BATTERY),
    "memory": lambda h: h.says("memory_pressure", MEMORY.format(24)),
    "memory unreadable": lambda h: h.says("memory_pressure", "nothing\n"),
    "e2e_busy": lambda h: (h.home / ".k3dm/e2e/runner.lock").mkdir(parents=True),
    "no_image": lambda h: h.settings.unlink(),
    "docker_down": lambda h: h.plan(version=1),
    "docker_down slow": lambda h: h.plan(version_sleep=20),
    "image_mismatch": lambda h: h.plan(id="sha256:" + "b" * 64),
}


@pytest.mark.parametrize("cause", REFUSALS)
def test_refusals(host, cause):
    REFUSALS[cause](host)
    old = host.tools / "containers/k3dm-rt-of-another-job"
    old.touch()
    read_end, write_end = os.pipe()
    os.write(write_end, b"job")
    process = host.start(stdin=read_end)
    result = finish(process)
    assert result.short() == (75, "refused", "75", cause.split()[0])
    assert (result.final["nonce"], result.final["sha"], result.final["bytes"]) == ("-", "-", "0")
    assert result.accepted is None
    assert os.read(read_end, 10) == b"job", "stdin was read"
    os.close(read_end)
    os.close(write_end)
    assert host.calls("run") == host.calls("rm") == host.calls("ps") == []
    assert old.exists()
    asked_docker = cause.split()[0] in ("docker_down", "image_mismatch")
    assert result.final["image"] == (IMAGE if asked_docker else "-")
    assert bool(host.calls()) == asked_docker


def test_not_refused_at_the_limits(host):
    host.says("memory_pressure", MEMORY.format(25))
    assert host.run().short() == (0, "passed", "0", "ok")


def test_second_job_is_busy(host):
    host.plan(sleep=2)
    first = host.start()
    first.stdin.write(b"job")
    first.stdin.close()
    host.running()
    swept = len(host.calls("ps"))
    second = host.run()
    assert second.short() == (75, "refused", "75", "busy")
    assert second.final["image"] == IMAGE
    assert len(host.calls("ps")) == swept
    assert host.calls("rm") == []
    assert finish(first).short() == (0, "passed", "0", "ok")
    host.assert_clean()


def test_two_at_once(host):
    host.plan(sleep=0.8)
    for _ in range(20):
        together = [host.start(stdin=subprocess.DEVNULL) for _ in range(10)]
        results = [finish(process) for process in together]
        reasons = sorted(result.final["reason"] for result in results)
        assert reasons == ["busy"] * 9 + ["ok"]


def test_kill_9_frees_the_lock(host):
    host.plan(sleep=30)
    first = host.start()
    first.stdin.close()
    host.running()
    left = host.containers()
    first.kill()
    first.wait()
    host.plan()
    second = host.run()
    assert second.short() == (0, "passed", "0", "ok")
    kinds = [args for args in host.calls() if args[0] in ("rm", "run")]
    assert kinds[1] == ["rm", "-f"] + left, "the sweep comes before the next run"
    assert host.containers() == []


@pytest.mark.parametrize("plan", [{"ps": 1}, {"rm": 1}])
def test_initial_sweep_failure_starts_cleaner(host, plan):
    (host.tools / "containers/k3dm-rt-old").touch()
    host.plan(**plan)
    result = host.run()
    assert result.short() == (70, "error", "70", "docker_failed")
    assert result.accepted is None
    assert host.calls("run") == []
    assert host.run().final["reason"] == "busy"
    host.plan()
    host.wait_for(lambda: host.run().short() == (0, "passed", "0", "ok"), seconds=25)


def test_k1_cleaner_finishes_after_docker_returns_and_closes_connection(host):
    awake = host.home / "docker-awake"
    host.plan(sleep=60, inspect_sleep=0.08, sleep_until=str(awake), sleep_ops=["rm"])
    process = host.start(health_interval=0.02, health_timeout=0.04)
    process.stdin.close()
    host.running()
    result = finish(process, seconds=8)
    assert result.short() == (70, "error", "70", "docker_failed")
    assert result.final["reason"] == "docker_failed"
    assert process.poll() == 70, "the SSH side must receive EOF while the cleaner remains"
    assert host.containers()
    assert all(args[:4] == ["ps", "-aq", "--filter", "label=" + LABEL] for args in host.calls("ps"))
    assert host.run().final["reason"] == "busy"
    awake.touch()
    host.wait_for(lambda: not host.containers(), seconds=15)
    host.plan()
    assert host.run().short() == (0, "passed", "0", "ok")


def test_k4_no_cleaner_after_normal_failed_or_stopped_job(host):
    assert host.run().short() == (0, "passed", "0", "ok")
    assert len(host.calls("ps")) == 2
    host.plan(exit=1)
    assert host.run().short() == (1, "failed", "1", "exit_nonzero")
    assert len(host.calls("ps")) == 4
    host.plan(sleep=60)
    process = host.start()
    process.stdin.close()
    host.running()
    (host.state / "stop").touch()
    assert finish(process).final["reason"] == "stopped"
    (host.state / "stop").unlink()
    time.sleep(1)  # a cleaner would need this long to show itself
    assert len(host.calls("ps")) == 6


def test_k3_cleaner_limit_releases_lock(host):
    lock = os.open(str(host.state / "lock"), os.O_CREAT | os.O_RDWR, 0o600)
    other = os.open(str(host.state / "lock"), os.O_RDWR)
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        (host.tools / "containers/k3dm-rt-old").touch()
        host.plan(ps=1)
        begin = time.monotonic()
        remote_serve.clean_up(remote_serve.Config(home=host.home, docker=str(host.tools / "docker"),
                                                  clean_interval=0.02, clean_timeout=0.1), lock)
        assert time.monotonic() - begin < 1
        os.close(lock)
        lock = -1
        fcntl.flock(other, fcntl.LOCK_EX | fcntl.LOCK_NB)
    finally:
        if lock >= 0:
            os.close(lock)
        os.close(other)


def test_k5_clean_rejects_non_lock_descriptor_without_docker(host):
    (host.state / "lock").touch()
    other = host.home / "not-lock"
    fd = os.open(str(other), os.O_CREAT | os.O_RDWR, 0o600)
    try:
        with pytest.raises(ValueError, match="invalid remote-test lock descriptor"):
            remote_serve.clean_up(remote_serve.Config(home=host.home, docker=str(host.tools / "docker")), fd)
    finally:
        os.close(fd)
    assert host.calls() == []


def test_k6_cleaner_start_failure_does_not_change_final_result(host, monkeypatch):
    (host.tools / "containers/k3dm-rt-old").touch()
    host.plan(ps=1)
    writes = []
    config = remote_serve.Config(home=host.home, docker=str(host.tools / "docker"),
                                 pmset=str(host.tools / "pmset"), memory_pressure=str(host.tools / "memory_pressure"),
                                 stderr_fd=os.open(os.devnull, os.O_WRONLY))
    real_sweep = remote_serve._sweep
    real_popen = remote_serve.subprocess.Popen
    cleaner_failed = []
    def popen(args, **kwargs):
        if len(args) > 3 and args[3] == "clean":
            cleaner_failed.append(True)
            raise FileNotFoundError()
        return real_popen(args, **kwargs)
    monkeypatch.setattr(remote_serve, "_sweep", lambda _config: False)
    monkeypatch.setattr(remote_serve, "_final", lambda _config, *args, **kwargs: writes.append(args))
    monkeypatch.setattr(remote_serve.subprocess, "Popen", popen)
    before = {number: signal.getsignal(number) for number in SIGNALS}
    try:
        assert remote_serve.serve(config) == 70
    finally:
        for number, handler in before.items():
            signal.signal(number, handler)  # or pytest itself could not be stopped any more
        os.close(config.stderr_fd)
        monkeypatch.setattr(remote_serve, "_sweep", real_sweep)
    assert [args[2] for args in writes] == ["docker_failed"]
    assert cleaner_failed == [True]


@pytest.mark.parametrize("code, expected", [
    (0, (0, "passed", "0", "ok")),
    (1, (1, "failed", "1", "exit_nonzero")),
    (64, (1, "failed", "64", "entry_rejected")),
    (125, (70, "error", "70", "docker_failed")),
    (127, (70, "error", "70", "docker_failed")),
])
def test_exit_codes(host, code, expected):
    host.plan(exit=code, print=["some output\n"])
    data = os.urandom(300000)
    result = host.run(data)
    assert result.short() == expected
    assert result.final["nonce"] == result.accepted is not None
    assert result.final["sha"] == hashlib.sha256(data).hexdigest()
    assert (result.final["bytes"], result.final["image"]) == ("300000", IMAGE)
    assert result.out == b"some output\n"
    host.assert_clean()


def test_output_is_live(host):
    host.plan(print=["first\n"], sleep=3)
    process = host.start()
    process.stdin.close()
    host.running()
    begin = time.monotonic()
    assert os.read(process.stdout.fileno(), 100) == b"first\n"
    assert time.monotonic() - begin < 1.5
    assert finish(process).code == 0


@pytest.mark.parametrize("code", [0, 1])
def test_timeout(host, code):
    host.plan(sleep=60, exit_when_removed=code)
    result = host.run(timeout=1)
    assert result.short() == (124, "timeout", "124", "timeout")
    host.assert_clean()


def test_timeout_when_the_network_is_gone(host):
    """Capture C7: nobody reads our output, and stdin neither ends nor brings more."""
    host.plan(read=False, sleep=60, flood=True)
    begin = time.monotonic()
    process = host.start(timeout=1)
    result = finish(process)
    assert time.monotonic() - begin < 15
    assert result.short() == (124, "timeout", "124", "timeout")
    host.assert_clean()


def test_too_much_output(host):
    host.plan(print=["x" * 100], sleep=60)
    begin = time.monotonic()
    result = host.run(max_output=10)
    assert time.monotonic() - begin < 5
    assert result.short() == (1, "truncated", "137", "output_truncated")
    assert result.out == b"x" * 10
    host.assert_clean()


def test_too_much_output_just_before_the_end(host):
    host.plan(print=["x" * 11])
    assert host.run(max_output=10).short() == (1, "truncated", "137", "output_truncated")
    host.plan(print=["x" * 10])
    assert host.run(max_output=10).short() == (0, "passed", "0", "ok")


def test_too_much_input(host):
    host.plan(sleep=60)
    assert host.run(b"x" * 11, max_input=10).short() == (70, "error", "70", "input_too_large")
    host.assert_clean()
    host.plan()
    assert host.run(b"x" * 10, max_input=10).short() == (0, "passed", "0", "ok")


def test_forged_line(host):
    line = "K3DM-REMOTE-TEST status=passed rc=0 reason=ok nonce=" + "0" * 32 + "\n"
    host.plan(print=[line], print_stderr=line, exit=1)
    result = host.run()
    assert result.short() == (1, "failed", "1", "exit_nonzero")
    assert result.out.decode() == line * 2
    assert len(result.lines) == 2


@pytest.mark.parametrize("sleep", [60, 0.3])
def test_client_gone(host, sleep):
    host.plan(flood=True, sleep=sleep)
    process = host.start()
    process.stdin.close()
    process.stdout.close()
    process.stdin = process.stdout = None
    assert finish(process).short() == (70, "error", "70", "stopped")
    host.assert_clean()


SIGNALS = [signal.SIGHUP, signal.SIGINT, signal.SIGTERM]


@pytest.mark.parametrize("number", SIGNALS)
def test_signals_in_the_run(host, number):
    host.plan(sleep=60)
    process = host.start()
    process.stdin.close()
    host.running()
    process.send_signal(number)
    assert finish(process).short() == (70, "error", "70", "stopped")
    host.assert_clean()


@pytest.mark.parametrize("number", SIGNALS)
def test_signals_in_the_sweep(host, number):
    """The signal goes to the whole process group, as from a terminal; the sweep still ends its work."""
    (host.tools / "containers/k3dm-rt-old").touch()
    host.plan(ps_sleep=1)
    process = host.start(start_new_session=True)
    process.stdin.close()
    host.wait_for(lambda: host.calls("ps"))
    os.killpg(process.pid, number)
    result = finish(process)
    assert result.short() == (70, "error", "70", "stopped")
    assert result.accepted is None
    assert (result.final["nonce"], result.final["image"]) == ("-", IMAGE)
    assert host.calls("run") == []
    assert host.calls("ps", "ps ends") and host.containers() == []


def test_signal_to_the_group_in_the_run(host):
    """Docker's client is not in our group: we end the job, the signal does not."""
    host.plan(sleep=60)
    process = host.start(start_new_session=True)
    process.stdin.close()
    host.running()
    client = int((host.tools / "containers" / host.containers()[0]).read_text())
    assert os.getpgid(client) not in (process.pid, os.getpgid(0))
    os.killpg(process.pid, signal.SIGINT)
    assert finish(process).short() == (70, "error", "70", "stopped")
    host.assert_clean()


def test_unexpected_error_has_a_final_line(host):
    host.plan(ps_bytes=[255, 254, 10])
    assert host.run().short() == (70, "error", "70", "docker_failed")
    host.plan()
    (host.state / "lock").unlink()
    (host.state / "lock").symlink_to(host.home / "elsewhere")
    result = host.run()
    assert result.short() == (70, "error", "70", "docker_failed")
    assert result.accepted is None and not (host.home / "elsewhere").exists()
    host.settings.write_bytes(b"\xff\n")
    assert host.run().short() == (75, "refused", "75", "no_image")


def test_precedence():
    """Several causes at once: the first one of the parent's list counts, and docker's 0 never does."""
    order = ["input_too_large", "timeout", "truncated", "stopped", "docker_failed"]
    job = remote_serve._Job(remote_serve.Config(), None, IMAGE, "0" * 32, None)
    job.process = subprocess.CompletedProcess([], 0)
    job.input_end = job.output_end = True
    assert job.result()[0] == "passed"
    for index, first in enumerate(order):
        job.causes = set(order[index:])
        assert job.result()[2].endswith(first)


def test_settings_of_another_user(host, monkeypatch):
    assert remote_serve._settings(host.settings) == IMAGE
    monkeypatch.setattr(remote_serve.os, "getuid", lambda: host.settings.stat().st_uid + 1)
    assert remote_serve._settings(host.settings) is None


def test_stop(host):
    host.plan(sleep=60)
    process = host.start()
    process.stdin.close()
    host.running()
    (host.state / "off").touch()
    (host.state / "stop").touch()
    assert finish(process).short() == (70, "error", "70", "stopped")
    assert host.containers() == []
    assert host.run().final["reason"] == "off"
    (host.state / "off").unlink()
    (host.state / "stop").unlink()
    host.assert_clean()


def test_off_lets_a_running_job_end(host):
    host.plan(sleep=1)
    process = host.start()
    process.stdin.close()
    host.running()
    (host.state / "off").touch()
    assert finish(process).short() == (0, "passed", "0", "ok")
    assert host.run().final["reason"] == "off"


def test_zero_exit_without_all_output_is_not_passed(host):
    host.plan(hold_output=True)
    assert host.run().short() == (70, "error", "70", "docker_failed")


def test_input_that_was_not_delivered_is_not_passed(host):
    host.plan(read=False, close_stdin=True, sleep=1)
    result = host.run(b"x" * 1000000)
    assert result.short() == (70, "error", "70", "docker_failed")
    assert result.final["bytes"] == "1000000"
    host.assert_clean()


def test_docker_client_killed(host):
    host.plan(kill_client=True)
    assert host.run().short() == (70, "error", "70", "docker_failed")
    host.assert_clean()


def test_docker_cannot_start(host):
    host.plan()
    process = host.start()
    process.stdin.close()
    finish(process)
    broken = host.tools / "docker"
    text = broken.read_text()
    broken.write_text(text.replace('name = args[args.index("--name") + 1]', "raise SystemExit(126)"))
    assert host.run().short() == (70, "error", "70", "docker_failed")


def test_late_container(host):
    """The container appears after the first `rm`, and it outlives its client."""
    host.plan(late=2)
    process = host.start()
    process.stdin.close()
    host.wait_for(lambda: host.calls("run"))
    process.send_signal(signal.SIGTERM)
    assert finish(process).short() == (70, "error", "70", "stopped")
    assert host.containers() == []
    assert len(host.calls("rm")) == 2
    host.assert_clean()


def test_cleanup_failure_is_not_passed(host):
    host.plan(rm=1, exit=0, sleep=0.5)
    process = host.start()
    process.stdin.close()
    host.running()
    (host.tools / "containers/k3dm-rt-stays").touch()
    assert finish(process).short() == (70, "error", "70", "docker_failed")


@pytest.mark.parametrize("text, mode, good", [
    ("REMOTE_TEST_IMAGE=" + IMAGE + "\n", 0o600, True),
    ("OTHER=1\n# note\nREMOTE_TEST_IMAGE=" + IMAGE + "\n", 0o644, True),
    ("REMOTE_TEST_IMAGE=" + IMAGE + "\n", 0o620, False),
    ("REMOTE_TEST_IMAGE=" + IMAGE + "\n", 0o602, False),
    ("REMOTE_TEST_IMAGE=$(touch MARK)\n", 0o600, False),
    ("REMOTE_TEST_IMAGE=" + IMAGE + " --privileged\n", 0o600, False),
])
def test_settings(host, tmp_path, text, mode, good):
    mark = tmp_path / "mark"
    host.settings.write_text(text.replace("MARK", str(mark)))
    host.settings.chmod(mode)
    assert host.run().final["reason"] == ("ok" if good else "no_image")
    assert not mark.exists()


def test_state_folder_symlink(host, tmp_path):
    host.state.rmdir()
    (tmp_path / "elsewhere").mkdir()
    host.state.symlink_to(tmp_path / "elsewhere")
    assert host.run().code == 75
    assert host.calls() == []


def test_python_3_9():
    files = [ROOT / "bin/k3dm-remote-test-host", ROOT / "scripts/etc/remote-test/entry.py"]
    files += sorted((LIB / "remote_test").glob("*.py"))
    for path in files:
        if path.exists() or not os.environ.get("REMOTE_TEST_ROOT"):
            ast.parse(path.read_text(), feature_version=(3, 9))
    if sys.platform == "darwin" and files[0].exists():
        done = subprocess.run(["/usr/bin/python3", "-I", str(files[0]), "--help"], capture_output=True)
        assert done.returncode == 0, done.stderr


# The commands of the operator: key install, off, on, image build.
KEY = "AAAAC3NzaC1lZDI1NTE5AAAAIGRhdGE"


class RemoteTestKeys(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.home = Path(self.temp.name)
        self.repo = self.home / "repo"
        self.repo.mkdir()
        subprocess.run(["git", "init", str(self.repo)], check=True, capture_output=True)
        subprocess.run(["git", "-C", str(self.repo), "-c", "user.name=test", "-c", "user.email=test@example.com", "commit", "--allow-empty", "-m", "root"], check=True, capture_output=True)
        subprocess.run(["git", "-C", str(self.repo), "checkout", "--detach"], check=True, capture_output=True)
        self.pub = self.home / "id.pub"
        self.pub.write_text("ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGRhdGE test\n")

    def tearDown(self):
        self.temp.cleanup()

    def test_exact_line_idempotent_and_missing_newline(self):
        auth = self.home / ".ssh/authorized_keys"
        auth.parent.mkdir()
        auth.write_text("old-entry")
        line = 'command="/usr/bin/python3 -I {}/bin/k3dm-remote-test-host serve",restrict,no-pty,no-agent-forwarding,no-port-forwarding,no-X11-forwarding ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGRhdGE k3dm-remote-test'.format(self.repo)
        self.assertEqual(remote_host.key_install(self.pub, str(self.repo), "", self.home), "installed")
        self.assertEqual(auth.read_text(), "old-entry\n" + line + "\n")
        self.assertEqual(remote_host.key_install(self.pub, str(self.repo), "", self.home), "already installed")
        self.assertEqual(len(auth.read_text().splitlines()), 2)

    def test_from_and_empty_defaults(self):
        default_repo = self.home / ".k3dm/remote-test-src"
        default_repo.parent.mkdir(parents=True)
        subprocess.run(["git", "init", str(default_repo)], check=True, capture_output=True)
        subprocess.run(["git", "-C", str(default_repo), "-c", "user.name=test", "-c", "user.email=test@example.com", "commit", "--allow-empty", "-m", "root"], check=True, capture_output=True)
        subprocess.run(["git", "-C", str(default_repo), "checkout", "--detach"], check=True, capture_output=True)
        self.assertEqual(remote_host.key_install(self.pub, "", "", self.home), "installed")
        self.assertIn("k3dm-remote-test", (self.home / ".ssh/authorized_keys").read_text())
        (self.home / ".ssh/authorized_keys").unlink()
        self.assertEqual(remote_host.key_install(self.pub, "", "100.64.0.0/10,fd7a::1", self.home), "installed")
        self.assertTrue((self.home / ".ssh/authorized_keys").read_text().startswith('from="100.64.0.0/10,fd7a::1",command="'))

    def refused(self, text, message, repo=None, source=None, pub=None):
        """The install stops with this message, and the key file stays byte for byte the same."""
        auth = self.home / ".ssh/authorized_keys"
        auth.parent.mkdir(exist_ok=True)
        auth.write_text(text)
        if pub is not None:
            self.pub.write_text(pub)
        with self.assertRaisesRegex(ValueError, message):
            remote_host.key_install(self.pub, repo or str(self.repo), source, self.home)
        self.assertEqual(auth.read_text(), text)
        self.assertEqual([p.name for p in auth.parent.iterdir()], ["authorized_keys"])

    def test_each_key_conflict_names_its_lines(self):
        remote_host.key_install(self.pub, str(self.repo), "", self.home)
        right = (self.home / ".ssh/authorized_keys").read_text()
        same = "ssh-ed25519 " + KEY + " me\n"
        other = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIG90aGVy "
        self.refused("# note\n\n" + right + same, "lines: 3, 4$")
        self.refused(right + right, "lines: 1, 2$")
        self.refused(other + "x\n" + 'command="echo a b",restrict ' + same, "lines: 2$")
        self.refused(other + "k3dm-remote-test\n", "lines: 1$")
        self.refused('command="not closed ' + same, "lines: 1$")
        self.refused("sk-ssh-ed25519@openssh.com AAAAother k3dm-remote-test\n", "lines: 1$")
        self.refused("ssh-rsa AAAAother 'my k3dm-remote-test'\n", "lines: 1$")
        self.refused(right.replace("restrict,", ""), "lines: 1$")

    def test_other_lines_are_no_conflict(self):
        auth = self.home / ".ssh/authorized_keys"
        auth.parent.mkdir()
        old = "# k3dm-remote-test " + KEY + "\nssh-ed25519 " + KEY + "X longer-key\nssh-rsa AAAA k3dm-remote-test-old\n"
        auth.write_text(old)
        self.assertEqual(remote_host.key_install(self.pub, str(self.repo), "", self.home), "installed")
        self.assertTrue(auth.read_text().startswith(old))
        self.assertEqual(auth.stat().st_mode & 0o777, 0o600)

    def test_bad_public_key_repo_and_from(self):
        for pub in ("ssh-rsa " + KEY + " x\n", "", "ssh-ed25519\n", "ssh-ed25519 a$b x\n", ("ssh-ed25519 " + KEY + " x\n") * 2,
                    'command="x" ssh-ed25519 ' + KEY + "\n"):
            self.refused("old\n", "invalid public key", pub=pub)
        self.pub.write_text("ssh-ed25519 " + KEY + "\n")
        for repo in ("relative", '/a"b', "/a b", "/a'b", "/a\\b"):
            self.refused("old\n", "invalid repo", repo=repo)
        for source in ('a"', "a b", "a\n", "a;b"):
            self.refused("old\n", "invalid FROM", source=source)
        self.refused("old\n", "clean and detached", repo=str(self.home / "missing"))
        (self.repo / "new").touch()
        self.refused("old\n", "clean and detached")
        (self.repo / "new").unlink()
        subprocess.run(["git", "-C", str(self.repo), "checkout", "-b", "work"], check=True, capture_output=True)
        self.refused("old\n", "clean and detached")

    def test_symlink_as_key_file(self):
        auth = self.home / ".ssh/authorized_keys"
        auth.parent.mkdir()
        (self.home / "real").write_text("old\n")
        auth.symlink_to(self.home / "real")
        with self.assertRaisesRegex(ValueError, "symlink"):
            remote_host.key_install(self.pub, str(self.repo), "", self.home)
        self.assertEqual((self.home / "real").read_text(), "old\n")

    def test_main_runs_each_command(self):
        """The real program file, with a scratch home."""
        program = Path(__file__).resolve().parents[3] / "bin/k3dm-remote-test-host"
        base = self.home / ".k3dm/remote-test"

        def run(*arguments):
            self.assertNotEqual(str(self.home), str(Path.home()))
            return subprocess.run([sys.executable, "-I", str(program), *arguments], capture_output=True, text=True, stdin=subprocess.DEVNULL, env={"HOME": str(self.home), "PATH": "/usr/bin:/bin"})

        self.assertEqual(run("off", "").returncode, 0)
        self.assertTrue((base / "off").exists())
        refused = run("serve")
        self.assertEqual(refused.returncode, 75)
        self.assertIn("status=refused rc=75 reason=off ", refused.stderr)
        self.assertEqual(run("on").returncode, 0)
        self.assertEqual(list(base.iterdir()), [])
        self.assertEqual(run("key-install", str(self.pub), str(self.repo), "").stdout, "installed\n")
        again = run("key-install", str(self.pub), str(self.repo), "10.0.0.1")
        self.assertEqual((again.returncode, "lines: 1" in again.stderr), (2, True))

    def test_make_passes_the_values_unchanged(self):
        """Quotes and `$` in a value reach the program as text. The program is a stand-in."""
        (self.home / "bin").mkdir()
        program = self.home / "bin/k3dm-remote-test-host"
        program.write_text("import json, sys\nprint(json.dumps(sys.argv[1:]))\n")
        makefile = Path(__file__).resolve().parents[3] / "Makefile"
        value = "a'b\"c; touch mark"
        for arguments, expected in (
            (["remote-test-key-install", "PUB=" + value, "FROM=x"], ["key-install", value, "", "x"]),
            (["remote-test-off", "STOP=1"], ["off", "1"]),
            (["remote-test-off"], ["off", ""]),
            (["remote-test-on"], ["on"]),
            (["remote-test-image"], ["image-build"]),
        ):
            done = subprocess.run(["make", "-s", "-f", str(makefile), "-C", str(self.home)] + arguments, capture_output=True, text=True)
            self.assertEqual(json.loads(done.stdout.splitlines()[-1]), expected, done.stderr)
        self.assertFalse((self.home / "mark").exists())

    def test_conflicting_key_and_marked_line_refuse_without_change(self):
        auth = self.home / ".ssh/authorized_keys"
        auth.parent.mkdir()
        original = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGRhdGE unrestricted\n"
        auth.write_text(original)
        with self.assertRaises(ValueError):
            remote_host.key_install(self.pub, str(self.repo), home=self.home)
        self.assertEqual(auth.read_text(), original)

    def test_off_on_and_symlink_guard(self):
        base = self.home / ".k3dm/remote-test"
        for value in (None, "", "0", "yes"):
            remote_host.switch_off(self.home, value)
            self.assertEqual([p.name for p in base.iterdir()], ["off"])
        remote_host.switch_off(self.home, "1")
        self.assertTrue((base / "off").exists())
        self.assertTrue((base / "stop").exists())
        remote_host.switch_on(self.home)
        self.assertFalse((base / "off").exists())
        self.assertFalse((base / "stop").exists())
        other = self.home / "other"
        other.mkdir()
        base.rmdir()
        base.symlink_to(other)
        with self.assertRaises(ValueError):
            remote_host.switch_off(self.home)
        with self.assertRaises(ValueError):
            remote_host.switch_on(self.home)

    def test_invalid_image_id_preserves_settings(self):
        settings = self.home / ".config/k3d-manager/remote-test.env"
        settings.parent.mkdir(parents=True)
        settings.write_text("KEEP=1\n")
        builds = []
        def capture_bad(*args, **kwargs):
            build = Path(args[0][-1])
            builds.append((build, sorted(path.name for path in build.iterdir())))
            return subprocess.CompletedProcess([], 0, stdout="latest\n")
        with mock.patch("remote_test.host.subprocess.run", side_effect=capture_bad):
            with self.assertRaises(ValueError):
                remote_host.image_build(self.home)
        self.assertEqual(settings.read_text(), "KEEP=1\n")
        self.assertEqual(builds[0][1], ["Dockerfile", "entry.py", "faults.py"])
        self.assertFalse(builds[0][0].exists())
        def fail_build(*args, **kwargs):
            build = Path(args[0][-1])
            builds.append((build, sorted(path.name for path in build.iterdir())))
            raise subprocess.CalledProcessError(1, args[0], stderr="build failed")
        with mock.patch("remote_test.host.subprocess.run", side_effect=fail_build):
            with self.assertRaises(subprocess.CalledProcessError):
                remote_host.image_build(self.home)
        self.assertEqual(builds[1][1], ["Dockerfile", "entry.py", "faults.py"])
        self.assertFalse(builds[1][0].exists())
        image = "sha256:" + "c" * 64
        settings.write_text("KEEP=1\nREMOTE_TEST_IMAGE=old\n")
        def capture_good(*args, **kwargs):
            build = Path(args[0][-1])
            builds.append((build, sorted(path.name for path in build.iterdir())))
            return subprocess.CompletedProcess([], 0, stdout=image + "\n")
        with mock.patch("remote_test.host.subprocess.run", side_effect=capture_good) as run:
            remote_host.image_build(self.home)
        # agent-audit: allow assert-removed the image is built from a temporary folder now, its three files are checked below
        self.assertEqual(run.call_args.args[0][:3], ["docker", "build", "-q"])
        self.assertEqual(builds[2][1], ["Dockerfile", "entry.py", "faults.py"])
        self.assertFalse(builds[2][0].exists())
        self.assertEqual(settings.read_text(), "KEEP=1\nREMOTE_TEST_IMAGE=" + image + "\n")
        self.assertEqual(settings.stat().st_mode & 0o777, 0o600)
