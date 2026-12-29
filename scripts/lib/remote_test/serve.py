"""Forced-command job server for the remote test runner."""
import fcntl
import hashlib
import os
import secrets
import signal
import socket
import stat
import subprocess
import sys
import threading
import time
from dataclasses import dataclass, field
from pathlib import Path

MAX_TIME = 900
MAX_INPUT = 67108864
MAX_OUTPUT = 8388608
MIN_FREE = 25
BLOCK = 65536
LABEL = "k3dm.remote-test=1"
PATH = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"


@dataclass(frozen=True)
class Config:
    home: Path = field(default_factory=Path.home)
    docker: str = "docker"
    pmset: str = "pmset"
    memory_pressure: str = "memory_pressure"
    stdin_fd: int = 0
    stdout_fd: int = 1
    stderr_fd: int = 2
    timeout: float = MAX_TIME
    health_interval: float = 10
    health_timeout: float = 5
    clean_interval: float = 10
    clean_timeout: float = 1800
    max_input: int = MAX_INPUT
    max_output: int = MAX_OUTPUT
    min_free: int = MIN_FREE


def _write_all(fd, data):
    view = memoryview(data)
    while view:
        written = os.write(fd, view)
        view = view[written:]


def _tool(config, args, timeout=10):
    """One call of docker or a macOS tool, in its own session so that a signal to us does not end it."""
    return subprocess.run(args, timeout=timeout, check=False, stdin=subprocess.DEVNULL, capture_output=True,
                          env=_environment(config), start_new_session=True)


def _environment(config):
    return {"PATH": PATH, "HOME": str(config.home)}


def _settings(path):
    try:
        st = path.stat()
        if st.st_uid != os.getuid() or st.st_mode & 0o022:
            return None
        for line in path.read_text().splitlines():
            key, sep, value = line.partition("=")
            if key == "REMOTE_TEST_IMAGE" and sep and len(value) == 71 and value.startswith("sha256:") and all(c in "0123456789abcdef" for c in value[7:]):
                return value
    except (OSError, ValueError):
        return None
    return None


def _status(config, text):
    _write_all(config.stderr_fd, ("K3DM-REMOTE-TEST " + text + "\n").encode())


def _final(config, status, rc, reason, nonce="-", digest="-", count=0, image="-", secs=0):
    host = socket.gethostname().split(".", 1)[0]
    _status(config, "status={} rc={} reason={} nonce={} input_sha256={} input_bytes={} image={} host={} secs={}".format(
        status, rc, reason, nonce, digest, count, image, host, secs))


def _on_ac_power(config):
    try:
        lines = _tool(config, [config.pmset, "-g", "batt"], 5).stdout.decode().splitlines()
        return lines[0] == "Now drawing from 'AC Power'"
    except (OSError, subprocess.SubprocessError, IndexError, ValueError):
        return False


def _enough_memory(config):
    label = "System-wide memory free percentage:"
    try:
        lines = _tool(config, [config.memory_pressure], 5).stdout.decode().splitlines()
        line = next(row for row in lines if row.startswith(label))
        return int(line[len(label):].strip().rstrip("%")) >= config.min_free
    except (OSError, subprocess.SubprocessError, StopIteration, ValueError):
        return False


def _refusals(config, base):
    """The reason to refuse, or None, and the image id."""
    if (base / "off").exists():
        return "off", "-"
    if not _on_ac_power(config):
        return "battery", "-"
    if not _enough_memory(config):
        return "memory", "-"
    if (config.home / ".k3dm/e2e/runner.lock").exists():
        return "e2e_busy", "-"
    image = _settings(config.home / ".config/k3d-manager/remote-test.env")
    if image is None:
        return "no_image", "-"
    try:
        if _tool(config, [config.docker, "version"], 5).returncode:
            return "docker_down", image
        result = _tool(config, [config.docker, "image", "inspect", "--format", "{{.Id}}", image], 5)
        if result.stdout.decode().strip() != image:
            return "image_mismatch", image
    except (OSError, subprocess.SubprocessError, ValueError):
        return "docker_down", image
    return None, image


def _lock(config, base):
    fd = os.open(str(base / "lock"), os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return fd
    except BlockingIOError:
        os.close(fd)
        return None


def _sweep(config):
    """Remove every container of the runner. Only with the lock held. True if none is left."""
    try:
        result = _tool(config, [config.docker, "ps", "-aq", "--filter", "label=" + LABEL])
        ids = result.stdout.decode().split()
        if result.returncode:
            return False
        return not ids or _tool(config, [config.docker, "rm", "-f"] + ids).returncode == 0
    except (OSError, subprocess.SubprocessError, ValueError):
        return False


def _docker_run(name, image):
    return ["run", "-i", "--rm", "--pull=never", "--name", name, "--label", LABEL,
            "--network", "none", "--read-only",
            "--tmpfs", "/work:rw,exec,nosuid,nodev,size=768m,mode=1777",
            "--tmpfs", "/tmp:rw,exec,nosuid,nodev,size=256m,mode=1777",
            "--user", "10001:10001", "--cap-drop", "ALL", "--security-opt", "no-new-privileges",
            "--cpus", "2", "--memory", "2g", "--memory-swap", "2g", "--pids-limit", "512",
            "--ipc", "none", "--log-driver", "none", image]


class _Job:
    """One accepted job. Two threads move the bytes; the main thread decides when it ends."""

    def __init__(self, config, base, image, nonce, interrupted):
        self.config = config
        self.base = base
        self.image = image
        self.nonce = nonce
        self.interrupted = interrupted
        self.name = "k3dm-rt-" + secrets.token_hex(8)
        self.causes = set()
        self.digest = hashlib.sha256()
        self.count = 0
        self.input_end = False
        self.output_end = False
        self.delivered = True
        self.started = time.monotonic()
        self.process = None
        self.threads = []
        self.left_over = False

    def _read_input(self):
        pipe = self.process.stdin
        try:
            while True:
                block = os.read(self.config.stdin_fd, BLOCK)
                if not block:
                    self.input_end = True
                    return
                self.count += len(block)
                self.digest.update(block)
                if self.count > self.config.max_input:
                    self.causes.add("input_too_large")
                    return
                if self.delivered:
                    try:
                        _write_all(pipe.fileno(), block)
                    except OSError:
                        self.delivered = False
        except OSError:
            self.causes.add("stopped")
        finally:
            try:
                pipe.close()
            except OSError:
                self.delivered = False

    def _write_output(self):
        room = self.config.max_output
        try:
            while True:
                block = os.read(self.process.stdout.fileno(), BLOCK)
                if not block:
                    self.output_end = True
                    return
                _write_all(self.config.stdout_fd, block[:room])
                if len(block) > room:
                    self.causes.add("truncated")
                    return
                room -= len(block)
        except OSError:
            self.causes.add("stopped")

    def _wait(self):
        next_health_check = self.started + self.config.health_interval
        misses = 0
        while self.process.poll() is None and not self.causes:
            if self.interrupted.is_set() or (self.base / "stop").exists():
                self.causes.add("stopped")
            elif time.monotonic() - self.started >= self.config.timeout:
                self.causes.add("timeout")
            elif time.monotonic() >= next_health_check:
                try:
                    _tool(self.config, [self.config.docker, "container", "inspect", "--format",
                                        "{{.State.Status}}", self.name], self.config.health_timeout)
                except (OSError, subprocess.TimeoutExpired):
                    misses += 1
                    if misses == 1:
                        _write_all(self.config.stderr_fd,
                                   b"remote-test: the M2 does not answer for this job, waiting\n")
                    if misses >= 3:
                        self.causes.add("docker_failed")
                    next_health_check = time.monotonic()
                else:
                    misses = 0
                    next_health_check = time.monotonic() + self.config.health_interval
            else:
                time.sleep(0.2)

    def _remove(self):
        try:
            _tool(self.config, [self.config.docker, "rm", "-f", self.name])
        except (OSError, subprocess.SubprocessError):
            pass  # The sweep below tries again and reports a failure.
        if self.process is not None:
            try:
                self.process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                self.process.kill()
                self.process.wait()
        # A container can appear after the first `rm`, and it outlives its client.
        if not _sweep(self.config):
            self.causes.add("docker_failed")
            self.left_over = True
        deadline = time.monotonic() + 5
        for thread in self.threads:
            thread.join(max(0, deadline - time.monotonic()))

    def run(self):
        try:
            self.process = subprocess.Popen(
                [self.config.docker] + _docker_run(self.name, self.image), bufsize=0,
                stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                start_new_session=True, env=_environment(self.config))
            for work in (self._read_input, self._write_output):
                thread = threading.Thread(target=work, daemon=True)
                thread.start()
                self.threads.append(thread)
            self._wait()
        except Exception:
            self.causes.add("docker_failed")
        finally:
            self._remove()
        if self.interrupted.is_set():
            self.causes.add("stopped")

    def result(self):
        """Status, rc, reason and our exit code, in the order of precedence of the plan."""
        for cause, answer in (("input_too_large", ("error", 70, "input_too_large", 70)),
                              ("timeout", ("timeout", 124, "timeout", 124)),
                              ("truncated", ("truncated", 137, "output_truncated", 1)),
                              ("stopped", ("error", 70, "stopped", 70))):
            if cause in self.causes:
                return answer
        code = self.process.returncode if self.process is not None else -1
        complete = self.input_end and self.delivered and self.output_end
        if self.causes or code < 0 or 125 <= code <= 127 or (code == 0 and not complete):
            return "error", 70, "docker_failed", 70
        if code == 64:
            return "failed", 64, "entry_rejected", 1
        if code != 0:
            return "failed", code, "exit_nonzero", 1
        return "passed", 0, "ok", 0

    def finish(self):
        status, rc, reason, code = self.result()
        _final(self.config, status, rc, reason, self.nonce, self.digest.hexdigest(), self.count,
               self.image, int(time.monotonic() - self.started))
        return code


def serve(config=None):
    """The forced command. Always ends with one final line, also after an error nobody expected."""
    config = config or Config()
    known = {}
    try:
        return _serve(config, known)
    except Exception:
        try:
            _final(config, "error", 70, "docker_failed", **known)
        except OSError:
            pass  # Nobody reads our stderr any more.
        return 70


def _serve(config, known):
    base = config.home / ".k3dm/remote-test"
    base.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    if base.is_symlink():
        return 75
    base.mkdir(mode=0o700, exist_ok=True)
    interrupted = threading.Event()
    for sig in (signal.SIGHUP, signal.SIGINT, signal.SIGTERM):
        signal.signal(sig, lambda *_: interrupted.set())
    reason, image = _refusals(config, base)
    if reason:
        _final(config, "refused", 75, reason, image=image if reason in ("docker_down", "image_mismatch") else "-")
        return 75
    known["image"] = image
    lock = _lock(config, base)
    if lock is None:
        _final(config, "refused", 75, "busy", image=image)
        return 75
    try:
        swept = _sweep(config)
        if interrupted.is_set() or not swept:
            _final(config, "error", 70, "stopped" if interrupted.is_set() else "docker_failed", image=image)
            if not swept:
                _start_cleaner(config, lock)
            return 70
        nonce = known["nonce"] = secrets.token_hex(16)
        _status(config, "accepted nonce=" + nonce)
        job = _Job(config, base, image, nonce, interrupted)
        job.run()
        result = job.finish()
        if job.left_over:
            _start_cleaner(config, lock)
        return result
    finally:
        os.close(lock)


def _start_cleaner(config, lock):
    """Hand the lock to a detached cleaner without inheriting the SSH descriptors."""
    program = Path(__file__).resolve().parents[3] / "bin/k3dm-remote-test-host"
    env = _environment(config)
    if os.path.isabs(config.docker):
        env["PATH"] = os.path.dirname(config.docker) + os.pathsep + env["PATH"]
    try:
        with open(os.devnull, "rb") as null_in, open(os.devnull, "wb") as null_out:
            subprocess.Popen([sys.executable, "-I", str(program), "clean", str(lock)],
                             pass_fds=(lock,), start_new_session=True,
                             stdin=null_in, stdout=null_out, stderr=null_out, env=env)
    except OSError:
        pass


def clean_up(config, fd):
    """Sweep under the inherited lock until Docker answers or the awake-time budget expires."""
    lock_path = config.home / ".k3dm/remote-test/lock"
    try:
        held = os.fstat(fd)
        current = os.lstat(lock_path)
        if not stat.S_ISREG(held.st_mode) or (held.st_dev, held.st_ino) != (current.st_dev, current.st_ino):
            raise ValueError("invalid remote-test lock descriptor")
    except OSError as exc:
        raise ValueError("invalid remote-test lock descriptor") from exc
    deadline = time.monotonic() + config.clean_timeout
    while True:
        if _sweep(config):
            return
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            return
        # monotonic time stops while a Mac sleeps, so this budget counts awake time only.
        time.sleep(min(config.clean_interval, remaining))
