"""Shared test-run lock. SIGKILL of this wrapper can release the lock while its command runs."""
import fcntl
import json
import os
import re
import shlex
import signal
import subprocess
import sys
import tempfile
import time
from datetime import datetime
from pathlib import Path

class Interrupted(Exception):
    def __init__(self, signum):
        self.signum = signum

class SignalState:
    def __init__(self):
        self.pending = None
        self.spawning = False
        self.cleaning = False
        self.previous = {}

    def handler(self, signum, _frame):
        if self.cleaning:
            return
        self.pending = self.pending or signum
        if not self.spawning:
            raise Interrupted(self.pending)

    def install(self):
        for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            self.previous[sig] = signal.signal(sig, self.handler)

    def restore(self):
        for sig, previous in self.previous.items():
            signal.signal(sig, previous)

def _clean_args(args):
    result = []
    redact_next = False
    flags = ("--password", "--token", "--username")
    for arg in args:
        if redact_next:
            result.append("***")
            redact_next = False
            continue
        if arg in flags:
            result.append(arg)
            redact_next = True
            continue
        if any(arg.startswith(flag + "=") for flag in flags):
            result.append(arg.split("=", 1)[0] + "=***")
            continue
        if re.match(r"^[A-Za-z0-9_]+=", arg):
            result.append(arg.split("=", 1)[0] + "=***")
            continue
        # Shell word starts include separators and quote boundaries. Consume adjacent
        # quoted/unquoted pieces as one value so split secret values are fully hidden.
        # A backslash matches in one way only, and an open quote hides the rest.
        pattern = re.compile(r"""(^|[\s;&|('"\\])((?:--(?:password|token|username)|[A-Za-z0-9_]+)=)((?:'[^']*'|"(?:\\[\s\S]|[^"\\])*(?:"|\\?\Z)|[^\s;&|])+)""")
        arg = pattern.sub(lambda m: m.group(1) + m.group(2) + "***", arg)
        arg = re.sub(r"(^|[\s;&|('\\\"])(--(?:password|token|username))[ \t]+(?:'[^']*'|\"(?:\\[\s\S]|[^\"\\])*(?:\"|\\?\Z)|[^\s;&|])+", r"\1\2 ***", arg)
        result.append(arg)
    return " ".join(shlex.join(result).translate({10: 32, 13: 32, 9: 32}).split())[:200]

def _read_holder(path):
    try:
        value = json.loads(path.read_text())
        if (not isinstance(value, dict) or type(value.get("pid")) is not int or value["pid"] <= 0
                or type(value.get("start")) not in (int, float) or not isinstance(value.get("cmd"), str)):
            return None
        return value
    except (OSError, ValueError, TypeError):
        return None

def _alive(pid):
    try:
        os.kill(pid, 0)
        return True
    except PermissionError:
        return True
    except ProcessLookupError:
        return False

def _log(folder, outcome, wait, cmd):
    try:
        with (folder / "test-lock.jsonl").open("a") as stream:
            stream.write(json.dumps({"ts": time.time(), "wait_seconds": int(wait), "outcome": outcome, "cmd": cmd[:80]}) + "\n")
    except OSError:
        pass

def main(argv):
    if "--" not in argv or argv.index("--") != 0 or len(argv) < 2:
        print("usage: k3dm-test-lock -- CMD [ARGS...]", file=sys.stderr)
        return 2
    wait_raw = os.environ.get("K3DM_TEST_LOCK_WAIT", "1800") or "1800"
    if not re.fullmatch(r"[0-9]+", wait_raw):
        print("test lock: K3DM_TEST_LOCK_WAIT must be digits", file=sys.stderr)
        return 2
    state = SignalState()
    state.install()
    try:
        return _main_valid(argv[1:], int(wait_raw), state)
    except Interrupted as exc:
        return 128 + exc.signum
    finally:
        state.cleaning = True
        state.restore()

def _main_valid(command, limit, state):
    cmd = _clean_args(command)
    folder = Path(os.environ.get("K3DM_TEST_LOCK_DIR") or (Path.home() / ".local/state/k3d-manager"))
    try:
        folder.mkdir(parents=True, exist_ok=True)
        lock = (folder / "test-lock").open("a+")
    except OSError:
        print("test lock unavailable: " + str(folder), file=sys.stderr)
        return _run(command, None, state)
    try:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            return _run_locked(command, folder, lock, cmd, state)
        except BlockingIOError:
            pass
        except OSError:
            print("test lock unavailable: " + str(folder), file=sys.stderr)
            lock.close()
            return _run(command, None, state)
        held = os.environ.get("K3DM_TEST_LOCK_HELD")
        holder_path = folder / "test-lock.holder"
        holder = _read_holder(holder_path)
        if held and holder and held == str(holder["pid"]) and _alive(holder["pid"]):
            lock.close()
            return _run(command, None, state)
        if holder is None:
            time.sleep(.05)
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                return _run_locked(command, folder, lock, cmd, state)
            except BlockingIOError:
                holder = _read_holder(holder_path)
                if held and holder and held == str(holder["pid"]) and _alive(holder["pid"]):
                    lock.close()
                    return _run(command, None, state)
            except OSError:
                print("test lock unavailable: " + str(folder), file=sys.stderr)
                lock.close()
                return _run(command, None, state)
        def who(value):
            if not value:
                return "an unknown process"
            stamp = datetime.fromtimestamp(value["start"]).astimezone().strftime("%Y-%m-%d %H:%M:%S")
            return "PID %d since %s: %s" % (value["pid"], stamp, value["cmd"])
        print("test lock held by " + who(holder), file=sys.stderr)
        began = time.monotonic()
        while time.monotonic() - began < limit:
            time.sleep(min(.5, max(0, limit - (time.monotonic() - began))))
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                elapsed = time.monotonic() - began
                _log(folder, "waited", elapsed, cmd)
                return _run_locked(command, folder, lock, cmd, state, log=False)
            except BlockingIOError:
                holder = _read_holder(holder_path)
            except OSError:
                print("test lock unavailable: " + str(folder), file=sys.stderr)
                lock.close()
                return _run(command, None, state)
        print("test lock still held after %d s by %s" % (limit, who(holder)), file=sys.stderr)
        _log(folder, "timeout", limit, cmd)
        lock.close()
        return 75
    finally:
        if not lock.closed:
            lock.close()

def _run_locked(command, folder, lock, cmd, state, log=True):
    pid = os.getpid()
    holder = folder / "test-lock.holder"
    name = None
    try:
        fd, name = tempfile.mkstemp(prefix="test-lock.", dir=str(folder))
        with os.fdopen(fd, "w") as stream:
            json.dump({"pid": pid, "cmd": cmd, "start": time.time()}, stream)
        os.replace(name, holder)
        name = None
    except OSError:
        if name:
            try:
                os.unlink(name)
            except OSError:
                pass
        print("test lock: holder file not written", file=sys.stderr)
    if log:
        _log(folder, "free", 0, cmd)
    try:
        return _run(command, str(pid), state)
    finally:
        try:
            value = _read_holder(holder)
            if value and value["pid"] == pid:
                holder.unlink()
        except OSError:
            pass
        lock.close()

def _run(command, pid, state):
    env = os.environ.copy()
    if pid:
        env["K3DM_TEST_LOCK_HELD"] = pid
    state.spawning = True
    try:
        process = subprocess.Popen(command, env=env, preexec_fn=os.setpgrp)
    except FileNotFoundError:
        state.spawning = False
        return 127
    except PermissionError:
        state.spawning = False
        return 126
    state.spawning = False
    if state.pending:
        exc = Interrupted(state.pending)
    else:
        try:
            status = process.wait()
            return 128 + (-status) if status < 0 else status
        except Interrupted as caught:
            exc = caught
    state.cleaning = True
    try:
        try:
            os.killpg(process.pid, exc.signum)
        except (ProcessLookupError, PermissionError):
            pass
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            process.poll()
            if process.returncode is not None:
                try:
                    os.killpg(process.pid, 0)
                except (ProcessLookupError, PermissionError):
                    return 128 + exc.signum
            time.sleep(.05)
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except (ProcessLookupError, PermissionError):
            pass
        deadline = time.monotonic() + 2
        while time.monotonic() < deadline:
            process.poll()
            try:
                os.killpg(process.pid, 0)
            except (ProcessLookupError, PermissionError):
                break
            time.sleep(.05)
        return 128 + exc.signum
    finally:
        state.cleaning = False
