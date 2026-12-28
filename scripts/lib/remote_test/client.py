"""The M4 side of the remote test runner: send a job to the M2, or run it here and say why."""
import argparse
import io
import json
import os
import shutil
import signal
import subprocess
import sys
import tarfile
import tempfile
import threading
import time
from pathlib import Path

from remote_test import faults, protocol

REPO = Path(__file__).resolve().parents[3]
COMMAND = "k3dm-remote-test-v1"
GRACE = 5
IDENTITY_SECONDS = 5
MOST_OTHER = 65536
MOST_LINES = 64
MOST_LINE = 65536


class Stopped(Exception):
    """Ctrl+C, SIGTERM or SIGHUP."""


class Signals:
    """The handler only sets a flag; each wait looks at it. So clean-up always runs."""

    def __init__(self):
        self.stopped = False
        for sig in (signal.SIGHUP, signal.SIGINT, signal.SIGTERM):
            signal.signal(sig, self._stop)

    def _stop(self, *_):
        self.stopped = True

    def check(self):
        if self.stopped:
            raise Stopped

    def wait(self, done, seconds=None):
        """True as soon as `done()` is true, False after `seconds`."""
        end = None if seconds is None else time.monotonic() + seconds
        while True:
            self.check()
            if done():
                return True
            if end is not None and time.monotonic() >= end:
                return False
            time.sleep(0.02)


def end_child(process):
    """Ends the child and all of its process group. Also after a normal end, for what it left behind."""
    if process.poll() is None:
        _signal_group(process, signal.SIGTERM)
        try:
            process.wait(GRACE)
        except subprocess.TimeoutExpired:
            pass
    _signal_group(process, signal.SIGKILL)
    process.wait()


def _signal_group(process, sig):
    try:
        os.killpg(process.pid, sig)
    except OSError:
        pass


def ssh_options(key):
    return ["-T", "-i", key, "-o", "IdentitiesOnly=yes", "-o", "IdentityAgent=none", "-o", "BatchMode=yes",
            "-o", "PreferredAuthentications=publickey", "-o", "ControlMaster=no", "-o", "ControlPath=none",
            "-o", "ConnectTimeout=5", "-o", "ServerAliveInterval=5", "-o", "ServerAliveCountMax=3",
            "-o", "TCPKeepAlive=yes", "-o", "ClearAllForwardings=yes", "-o", "LogLevel=ERROR"]


def identity_problem(signals, key, host):
    """None if ssh offers our key and no other one, else the reason to stay here."""
    if not os.path.isfile(key) or not os.access(key, os.R_OK):
        return "no_key"
    with tempfile.TemporaryFile() as out:
        try:
            process = subprocess.Popen(["ssh", "-G"] + ssh_options(key) + ["--", host], stdin=subprocess.DEVNULL,
                                       stdout=out, stderr=subprocess.DEVNULL, start_new_session=True)
        except OSError:
            return "ssh_identity"
        try:
            signals.wait(lambda: process.poll() is not None, IDENTITY_SECONDS)
        finally:
            end_child(process)
        out.seek(0)
        lines = out.read().decode("utf-8", "replace").splitlines()
    names = [line.split(" ", 1)[1] for line in lines if line.lower().startswith("identityfile ")]
    if process.returncode or len(names) != 1:
        return "ssh_identity"
    same = os.path.realpath(os.path.expanduser(names[0])) == os.path.realpath(key)
    return None if same else "ssh_identity"


class Connection:
    """One ssh. Threads move the bytes, the main thread only waits."""

    def __init__(self, key, host, package):
        self.package = package
        self.lines = []
        self.end_seen = None
        self.other = 0
        self.output_tail = b""
        self.process = subprocess.Popen(["ssh"] + ssh_options(key) + ["--", host, COMMAND], bufsize=0,
                                        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                        start_new_session=True)
        self.output = threading.Thread(target=self._read_output, daemon=True)
        self.status = threading.Thread(target=self._read_status, daemon=True)
        self.writer = threading.Thread(target=self._write_package, daemon=True)
        self.output.start()
        self.status.start()

    def _read_output(self):
        while True:
            data = self.process.stdout.read(MOST_LINE)
            if not data:
                return
            self.output_tail = (self.output_tail + data)[-64:]
            _show(sys.stdout, data)

    def _read_status(self):
        rest, cut = b"", False
        while True:
            data = self.process.stderr.read(MOST_LINE)
            *lines, rest = (rest + data).split(b"\n")
            for line in lines:
                self._line(line + b"\n", cut)
                cut = False
            if not data or len(rest) > MOST_LINE:
                # The rest of a line that was too long must not look like a line of its own.
                self._line(rest, True)
                rest, cut = b"", True
            if not data:
                return

    def _line(self, line, part):
        if not part and line.startswith(protocol.PREFIX.encode()):
            # More protocol lines than a job can have are an error already; no reason to keep them all.
            if len(self.lines) < MOST_LINES:
                self.lines.append(line)
        elif line and self.other < MOST_OTHER:
            line = line[:MOST_OTHER - self.other]
            self.other += len(line)
            _show(sys.stderr, line)

    def _write_package(self):
        try:
            view = memoryview(self.package)
            while view:
                view = view[self.process.stdin.write(view[:MOST_LINE]):]
        except OSError:
            pass  # ssh has ended; its last line or its end says why.
        self._close_input()

    def _close_input(self):
        try:
            self.process.stdin.close()
        except OSError:
            pass

    def ended(self):
        """True after ssh and its last line; something it left behind can hold the pipe open, so not for long."""
        if self.process.poll() is None:
            return False
        self.end_seen = self.end_seen or time.monotonic()
        return not self.status.is_alive() or time.monotonic() - self.end_seen > 1

    def run(self, signals, accept_seconds, seconds):
        """What came back: nonce, final line, malformed, exit code of ssh, timed out."""
        timed_out = False
        try:
            timed_out = not signals.wait(lambda: self.lines or self.ended(), accept_seconds)
            nonce, final, malformed, _ = protocol.parse(list(self.lines))
            if nonce is not None and final is None and not malformed:
                self.writer.start()
                timed_out = not signals.wait(lambda: len(self.lines) > 1 or self.ended(), seconds)
            if self.lines and not timed_out:
                signals.wait(self.ended, GRACE)
        finally:
            if self.writer.ident is None:
                self._close_input()
            end_child(self.process)
            for thread in (self.status, self.output, self.writer):
                if thread.ident is not None:
                    thread.join(GRACE)
        nonce, final, malformed, _ = protocol.parse(list(self.lines))
        return nonce, final, malformed, self.process.returncode, timed_out


def _show(stream, data):
    try:
        stream.buffer.write(data)
        stream.flush()
    except (OSError, ValueError):
        pass  # Nobody reads our output any more; the job goes on.


def find_python(other_home=False):
    """With other_home, pytest must also be found when HOME is not the person's own folder."""
    env = {**os.environ, "HOME": os.devnull} if other_home else None
    for python in (shutil.which("python3"), os.path.expanduser("~/.pyenv/shims/python3"),
                   os.path.expanduser("~/.local/share/k3d-manager/pytest-venv/bin/python")):
        if python and os.access(python, os.X_OK):
            if subprocess.run([python, "-m", "pytest", "--version"], env=env, check=False, stdin=subprocess.DEVNULL,
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0:
                return python
    raise ValueError("no python3 with pytest found; run: make install-pytest-venv")


def run_here(signals, package, files):
    """Runs the job of the package in a folder of its own. True if the tests passed."""
    file_kind = protocol.kind(files)
    bats = shutil.which("bats") if file_kind == "bats" else None
    if file_kind == "bats" and not bats:
        raise ValueError("no bats found")
    with tarfile.open(fileobj=io.BytesIO(package), mode="r:gz") as tar:
        parts = {member.name: tar.extractfile(member).read() for member in tar.getmembers()}
    planted = json.loads(parts["job.json"])["version"] == 3
    python = None if file_kind == "bats" else find_python(other_home=planted)
    if planted:
        guard = str(REPO / "scripts/tests/tripwire.sh")
        watch = str(Path.home() / "Library/LaunchAgents")
        def command(tree, home, tmp, names):
            if file_kind == "bats":
                return ["nice", "-n", "15", guard, bats, "--formatter", "tap"] + names
            return ["nice", "-n", "15", guard, python, "-m", "pytest", "-p", "no:cacheprovider", "-q", "-rfE", "--tb=no"] + names
        def unpack(data, target):
            target.mkdir(parents=True, exist_ok=True)
            subprocess.run(["tar", "-xf", "-", "-C", str(target)], input=data, check=True)
        return faults.run(parts["src.tar"], parts.get("patch.diff"), parts["faults.json"], files, file_kind, unpack,
                          command, signals.check, extra_env={"K3DM_TRIPWIRE_WATCH_DIR": watch})[1] == 0
    folder = tempfile.mkdtemp(prefix="k3dm-remote-test-")
    try:
        tree = os.path.join(folder, "src")
        os.mkdir(tree)
        subprocess.run(["tar", "-xf", "-", "-C", tree], input=parts["src.tar"], check=True)
        if "patch.diff" in parts:
            # Without the ceiling, git would look for a repository above and could skip the files.
            result = subprocess.run(["git", "apply", "-"], cwd=tree, input=parts["patch.diff"], check=False,
                                    env={**os.environ, "GIT_CEILING_DIRECTORIES": os.path.realpath(folder)})
            if result.returncode:
                raise ValueError("the patch does not apply")
        signals.check()
        # The guard comes from this repo: the tree of the job is not trusted to bring its own.
        guard = str(REPO / "scripts/tests/tripwire.sh")
        command = (["nice", "-n", "15", guard, bats, "--formatter", "tap"] + files if file_kind == "bats" else
                   ["nice", "-n", "15", guard, python, "-m", "pytest", "-p", "no:cacheprovider", "-q", "--"] + files)
        process = subprocess.Popen(command, cwd=tree, stdin=subprocess.DEVNULL, start_new_session=True)
        try:
            signals.wait(lambda: process.poll() is not None)
        finally:
            end_child(process)
        return process.returncode == 0
    finally:
        shutil.rmtree(folder, ignore_errors=True)


def run_there(signals, settings, package, digest, file_kind, has_faults=False):
    """Status, reason, run it here, and True if the M2 had accepted the job."""
    key = os.path.expanduser(settings["REMOTE_TEST_KEY"])
    host = settings["REMOTE_TEST_HOST"]
    problem = identity_problem(signals, key, host)
    if problem:
        return "error", problem, True, False
    signals.check()
    connection = Connection(key, host, package)
    nonce, final, malformed, code, timed_out = connection.run(
        signals, settings["REMOTE_TEST_ACCEPT_SECS"], settings["REMOTE_TEST_TIMEOUT"] + 60)
    sent = {"sha256": digest, "bytes": len(package)}
    result = protocol.decide(nonce, final, malformed, sent, code, timed_out)
    if ((file_kind == "bats" or has_faults) and result[:2] == ("failed", "entry_rejected") and
            (connection.output_tail.endswith(b"entry: job\n") or
             connection.output_tail.endswith(b"entry: members\n"))):
        print("remote-test: the image on the M2 is older than this client; build it again there", file=sys.stderr)
    return result + (nonce is not None,)


def run(arguments, signals):
    local_only = protocol.eligible(arguments.files)
    settings = protocol.settings(os.path.expanduser("~/.config/k3d-manager/remote-test.env"))
    package, digest, commit, patch = protocol.build(REPO, arguments.ref, arguments.patch, arguments.files, arguments.faults)
    signals.check()
    where, status, reason, here = "m4", "error", "local", True
    if not arguments.local and local_only:
        reason = "local_only"
        print("remote-test: only on the M4: " + " ".join(local_only), file=sys.stderr)
    elif not arguments.local:
        status, reason, here, accepted = run_there(signals, settings, package, digest,
                                                   protocol.kind(arguments.files), bool(arguments.faults))
        where = "m2" if accepted else "m4"
        if here:
            print("remote-test: the M2 gave no result ({}), the tests run here".format(reason), file=sys.stderr)
            where = "m2,m4" if accepted else "m4"
    if here:
        sys.stdout.flush()
        status = "passed" if run_here(signals, package, arguments.files) else "failed"
    print("remote-test: where={} status={} commit={} patch={} reason={}".format(
        where, status, commit, patch or "none", reason), flush=True)
    return 0 if status == "passed" else 1


def main(argv=None):
    parser = argparse.ArgumentParser(prog="k3dm-remote-test", allow_abbrev=False)
    parser.add_argument("--ref", default="HEAD")
    parser.add_argument("--patch")
    parser.add_argument("--faults")
    parser.add_argument("--local", action="store_true")
    parser.add_argument("files", nargs="*")
    arguments = parser.parse_args(argv)
    if os.environ.get("K3DM_LAND"):
        print("remote-test: not during land; land runs its own tests", file=sys.stderr)
        return 2
    signals = Signals()
    try:
        return run(arguments, signals)
    except Stopped:
        print("remote-test: stopped", file=sys.stderr)
        return 130
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        if signals.stopped:
            return 130
        print("remote-test: {}".format(error), file=sys.stderr)
        return 2
