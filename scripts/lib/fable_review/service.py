"""Take the orders one at a time, stay inside the limits, and clean up after a crash."""
from __future__ import annotations

import fcntl
import json
import os
import re
import shutil
import signal
import stat
import subprocess
import tempfile
import time
import traceback
from dataclasses import asdict, dataclass
from datetime import datetime, timedelta
from pathlib import Path
from typing import Callable, Optional

from . import call, key, wall
from .errors import Refused
from .orders import Order, read_order
from .record import MIN_RUN, RUN_LIMIT, Record, RecordUnreadable, new_run
from .repos import load_repos
from .state import State
from .tree_copy import make_copy

NUMBER = re.compile(r"\d{8}T\d{6}Z-[0-9a-f]{8}\Z")
TEMPORARY = re.compile(r"\.tmp-[0-9a-f]{16}\Z")
REFUSED_CODES = ("refused", "no-key", "keychain-locked")
OUTCOME = ".outcome.json"
USED = "this number was used before; place a new order"
REMOVED = "removed: it held a key"


class Places:
    """Every path of the service."""

    def __init__(self, home) -> None:
        self.home = Path(home)
        base = self.home / ".local/share/k3d-manager"
        self.root = base / "fable-review"
        self.waiting, self.orders, self.running, self.done, self.failed, self.refused, self.results, self.copies = (
            self.root / name for name in ("waiting", "orders", "running", "done", "failed", "refused", "results", "copies"))
        self.lock = self.root / "lock"
        self.state = self.root / "state.json"
        self.proofs = self.root / "proofs.json"
        self.record = base / "api-reviews.jsonl"
        self.repos = self.home / ".config/k3d-manager/fable-review-repos.list"

    def make_folders(self) -> None:
        for folder in (self.root, self.waiting, self.orders, self.running, self.done, self.failed, self.refused,
                       self.results, self.copies):
            folder.mkdir(mode=0o700, parents=True, exist_ok=True)
            os.chmod(folder, 0o700)

    def folder_of(self, code: str) -> Path:
        return self.done if code == "complete" else self.refused if code in REFUSED_CODES else self.failed

    def write(self, target: Path, text: str) -> None:
        """A whole file with mode 600, or none. What a crash leaves lies in `running`, where the next start looks."""
        temporary = self.running / f".tmp-{os.urandom(8).hex()}"
        handle = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
        try:
            with os.fdopen(handle, "w", encoding="utf-8") as stream:
                os.fchmod(stream.fileno(), 0o600)
                stream.write(text)
                stream.flush()
                os.fsync(stream.fileno())
            os.replace(temporary, target)
        except BaseException:
            temporary.unlink()
            raise
        folder = os.open(target.parent, os.O_RDONLY)
        try:
            os.fsync(folder)
        finally:
            os.close(folder)


@dataclass(frozen=True)
class Tools:
    """What a test replaces; the command line cannot."""
    clock: Callable[[], datetime] = lambda: datetime.now().astimezone()
    sleep: Callable[[float], None] = time.sleep
    program: str = "~/.local/bin/claude"
    read_key: Callable[[], str] = key.read_key
    run_child: Callable[..., call.Outcome] = call.run_child
    review_seconds: float = 1800
    pause_seconds: int = 600


class _End(Exception):
    def __init__(self, code: str, reason: str) -> None:
        super().__init__(code)
        self.code, self.reason = code, reason


def _log(number: str, text: str) -> None:
    print(f"{datetime.now().astimezone().isoformat(timespec='seconds')} {number} {text}", flush=True)


def _stem(name: str) -> str:
    return name[:-len(".json")] if name.endswith(".json") else name


def _shown(name: str) -> str:
    """A name for the log: other names than order numbers can say anything."""
    return _stem(name) if NUMBER.match(_stem(name)) else json.dumps(name)[:80]


def _place(folder: Path, name: str) -> Path:
    """A free path; an outcome file without its order takes the name too."""
    stem, count = _stem(name), 1
    suffix = name[len(stem):]
    while True:
        target = folder / (name if count == 1 else f"{stem}.{count}{suffix}")
        if not os.path.lexists(target) and not os.path.lexists(folder / (_stem(target.name) + OUTCOME)):
            return target
        count += 1


def _identity(pid: int) -> str:
    """Not the name of the program: that one can change it. Empty when there is no such process."""
    answer = subprocess.run(["/bin/ps", "-o", "lstart=,pgid=,uid=", "-p", str(pid)], stdin=subprocess.DEVNULL,
                            capture_output=True, text=True, timeout=10, env={"LC_ALL": "C", "TZ": "UTC"})
    return " ".join(answer.stdout.split()) if answer.returncode == 0 else ""


def _end_left_group(pid: int) -> None:
    def send(number: int) -> bool:
        try:
            os.killpg(pid, number)
        except ProcessLookupError:
            return False
        except PermissionError:
            pass  # macOS: only dead children that nobody has waited for yet
        return True

    if send(signal.SIGTERM):
        deadline = time.monotonic() + call.GRACE
        while time.monotonic() < deadline:
            if not send(0):
                return
            time.sleep(0.05)
        send(signal.SIGKILL)


def _delete_copy(path: Path, number: str) -> None:
    def again(function, name, _error):
        try:
            os.chmod(os.path.dirname(name), 0o700)
            function(name)
        except OSError:
            pass  # named in the log below

    if os.path.lexists(path):
        shutil.rmtree(path, onerror=again)
        if os.path.lexists(path):
            _log(number, "copy-not-deleted")


class _Service:
    def __init__(self, places: Places, tools: Tools) -> None:
        self.places, self.tools = places, tools
        self.record = Record(places.record, tools.clock)
        self.stopping = False

    def stop(self) -> bool:
        return self.stopping

    # What the last run left

    def end_children(self) -> None:
        for note in sorted(self.places.running.glob("*.child")):
            if NUMBER.match(note.stem) and stat.S_ISREG(note.lstat().st_mode):  # else an entry that is no order
                self._end_child_of(note)
                note.unlink()

    def recover(self) -> None:
        places = self.places
        for name in os.listdir(places.running):
            if TEMPORARY.match(name):
                (places.running / name).unlink()
        for name in sorted(os.listdir(places.copies)):
            path = places.copies / name
            if NUMBER.match(name) and path.is_dir() and not path.is_symlink():
                _delete_copy(path, name)
            else:
                _log("-", "not-a-copy " + _shown(name))
        self.record.repair_tail()
        for run in self.record.open_runs():
            self.record.close_stopped(run)
        for name in sorted(os.listdir(places.running)):
            self._put_away(name)

    def _end_child_of(self, note: Path) -> None:
        try:
            left = json.loads(note.read_text(encoding="utf-8"))
            pid, identity = left["pid"], left["identity"]
        except (OSError, ValueError, KeyError, TypeError):
            return
        if type(pid) is int and pid > 1 and identity and _identity(pid) == identity:
            _end_left_group(pid)

    def _put_away(self, name: str) -> None:
        number = _stem(name)
        for folder in (self.places.done, self.places.failed, self.places.refused):
            if (folder / (number + OUTCOME)).is_file() and not os.path.lexists(folder / name):
                os.rename(self.places.running / name, folder / name)  # only the last step was missing
                return
        if any(os.path.lexists(folder / (number + OUTCOME)) for folder in (self.places.done, self.places.failed, self.places.refused)):
            self._finish(name, "refused", USED)
            return
        code = self.record.code_of(number) if NUMBER.match(number) else None
        self._finish(name, code or "stopped", "the service was ended while this order ran")

    def _finish(self, name: str, code: str, reason: str) -> None:
        """The outcome first: an order in its last folder always has one."""
        target = _place(self.places.folder_of(code), name)
        outcome = {"code": code, "reason": reason, "time": self.tools.clock().isoformat()}
        self.places.write(target.parent / (_stem(target.name) + OUTCOME), json.dumps(outcome) + "\n")
        os.rename(self.places.running / name, target)
        _log(_shown(name), code)

    # The queue

    def work(self) -> None:
        stuck: set[str] = set()
        waited = 0
        while not self.stopping:
            for name in sorted(os.listdir(self.places.orders)):
                if self.stopping:
                    return
                taken = _place(self.places.running, name).name
                try:
                    os.rename(self.places.orders / name, self.places.running / taken)
                except OSError:
                    if name not in stuck:
                        stuck.add(name)
                        _log(_shown(name), "cannot-be-moved")
                    continue
                self._one(taken)
            left = set(os.listdir(self.places.orders))
            if not left or waited >= self.tools.pause_seconds:
                return
            if left <= stuck:  # launchd would start the service again at once, so it stays for a while
                self.tools.sleep(1)
                waited += 1

    def _one(self, name: str) -> None:
        job = _Job(self, name)
        try:
            code, reason = job.work()
        except _End as end:
            code, reason = end.code, end.reason
        except Refused as refusal:
            code, reason = "refused", refusal.reason
        except RecordUnreadable:
            code, reason = "stopped" if job.run else "refused", "the record cannot be read"
        except Exception as error:
            code, reason = "stopped", "an error in the service, see its log"
            self._log_error(name, error)
        try:
            job.close()
        except Exception as error:
            self._log_error(name, error)
        try:
            self._finish(name, code, reason)
        except Exception as error:  # the order stays in `running`, the next start puts it away
            self._log_error(name, error)

    @staticmethod
    def _log_error(name: str, error: Exception) -> None:
        place = traceback.extract_tb(error.__traceback__)[-1]
        _log(_shown(name), f"error {type(error).__name__} {os.path.basename(place.filename)}:{place.lineno}")


class _Job:
    """One order. `run` names the run that has a start line and no end line."""

    def __init__(self, service: _Service, name: str) -> None:
        self.service, self.name = service, name
        self.places, self.tools, self.record = service.places, service.tools, service.record
        self.state, self.proofs = State(self.places.state), wall.Proofs(str(self.places.proofs))
        self.order: Optional[Order] = None
        self.run = ""

    def work(self) -> tuple[str, str]:
        repos = load_repos(self.places.repos)
        order = read_order(self.places.running / self.name, repos)
        for folder in (self.places.done, self.places.failed, self.places.refused):
            if os.path.lexists(folder / (order.number + OUTCOME)):
                raise Refused(USED)
        self.order = order
        self.folder = self.places.copies / order.number
        self.note = self.places.running / (order.number + ".child")
        self._limit()
        try:
            program = wall.resolve_program(os.path.expanduser(self.tools.program))
        except ValueError as error:
            raise Refused(str(error)) from None
        pause = self.state.blocked(self.tools.clock(), program.sha256)
        if pause:
            raise Refused("the service has a pause: " + pause)
        prompt = self._copy(repos[order.repo])
        secret = self._key()
        if key.contains_key(prompt, secret):
            self._key_found()
            raise _End("key-found", "the order or a file name holds a key")
        self._check(program, secret)
        return self._review(program, prompt, secret)

    def close(self) -> None:
        """Nothing of the order stays but its file."""
        try:
            if self.run:
                run, self.run = self.run, ""
                self.record.end(run, "stopped", None, None, 0)
        finally:
            if self.order:
                self.note.unlink(missing_ok=True)
                _delete_copy(self.folder, self.order.number)

    def _limit(self) -> float:
        return self.record.allowed(self.order.max_usd or RUN_LIMIT)

    def _go_on(self) -> None:
        if self.service.stopping:
            raise _End("stopped", "the service was stopped")

    def _copy(self, repo: Path) -> bytes:
        order = self.order
        for path in (self.folder, self.folder / "tmp", self.folder / "home"):
            path.mkdir(mode=0o700)
        before, tempfile.tempdir = tempfile.tempdir, str(self.folder / "tmp")
        try:
            made = make_copy(repo, order.commit, order.base, list(order.leave_out), self.folder / "copy")
        finally:
            tempfile.tempdir = before
        return call.build_prompt(order.brief, list(made.files), list(made.submodules), made.has_diff)

    def _key(self) -> str:
        try:
            return self.tools.read_key()
        except key.KeyMissing:
            raise _End("no-key", "the API key is not in the Keychain") from None
        except key.KeychainLocked:
            raise _End("keychain-locked", "the Keychain is locked") from None

    def _start(self, kind: str, version: str, limit: float) -> None:
        self._go_on()
        run = new_run()
        self.record.start(run, self.order.number, kind, self.order.repo, self.order.commit, version, limit)
        self.run = run

    def _end(self, code: str, outcome: call.Outcome) -> None:
        self.record.end(self.run, code, outcome.cost_usd, outcome.tokens, outcome.seconds)
        self.run = ""

    def _child(self, program, cwd, home, prompt, limit, secret, seconds, _stop, *, version) -> call.Outcome:
        def note(pid: int) -> None:
            identity = _identity(pid)
            if not identity:
                raise OSError("the new process has no start time")
            self.places.write(self.note, json.dumps({"pid": pid, "identity": identity}))

        outcome = self.tools.run_child(program, cwd, home, prompt, limit, secret, seconds, self.service.stop,
                                       version=version, on_start=note)
        self.note.unlink(missing_ok=True)
        return outcome

    # Each pause is written before the end line, so a crash between the two leaves one too many and never one too few.

    def _pause(self, kind: str, reason: str, until: Optional[datetime] = None) -> None:
        try:
            self.state.pause(kind, reason, until)
        except ValueError:
            _log(self.order.number, "state-unreadable")  # this alone refuses the next order

    def _pause_for_today(self, code: str) -> None:
        now = self.tools.clock()
        self._pause("api-error", code, now.replace(hour=0, minute=0, second=0, microsecond=0) + timedelta(days=1))

    def _key_found(self) -> None:
        self.places.write(self.places.running / self.name, json.dumps({**asdict(self.order), "brief": REMOVED}) + "\n")
        self._pause("key-found", "a key was found in an order or in an answer")

    def _check(self, program: wall.Program, secret: str) -> None:
        if self.proofs.proven(program, call.flags_hash()):
            return
        for attempt in (1, 2):
            self._start("check", program.version, wall.CHECK_LIMIT_USD)
            result = wall.check_wall(program, str(self.folder / f"wall-{attempt}"), secret, self._child)
            code = result.outcome.code
            if code == "key-found":
                self._key_found()
            elif result.verdict == "passed":
                code = "complete"
                self.proofs.record(program, call.flags_hash())
            elif result.verdict == "error":
                if code != "stopped":
                    self._pause_for_today(code)
            else:
                code = "wall-not-proven"
                if result.verdict == "not-proven" and attempt == 1 and self.record.left_today() >= MIN_RUN:
                    self._end(code, result.outcome)
                    continue
                self._pause("wall", program.sha256)
            self._end(code, result.outcome)
            if code != "complete":
                raise _End(code, "the check of the wall ended with " + code)
            return

    def _review(self, program: wall.Program, prompt: bytes, secret: str) -> tuple[str, str]:
        limit = self._limit()
        self._start("review", program.version, limit)
        outcome = self._child(program.path, str(self.folder / "copy"), str(self.folder / "home"), prompt, limit,
                              secret, self.tools.review_seconds, None, version=program.version)
        code, text = outcome.code, self._result(outcome, limit)
        if code == "key-found" or key.contains_key(text, secret):
            code = "key-found"
            self._key_found()
        elif code in ("api-error", "key-refused"):
            self._pause_for_today(code)
        elif code == "wall-not-proven":
            self.proofs.forget(program)
            self._pause("wall", program.sha256)
        if outcome.answer.strip() and code != "key-found":
            end = ".md" if code == "complete" else ".incomplete.md"
            self.places.write(self.places.results / (self.order.number + end), text)
        self._end(code, outcome)
        return code, "the review ended with " + code

    def _result(self, outcome: call.Outcome, limit: float) -> str:
        order = self.order
        cost = f"${limit:.2f} (not told; the limit counts)" if outcome.cost_usd is None else f"${outcome.cost_usd:.4f}"
        tokens = "not told" if outcome.tokens is None else "input {}, output {}, cache written {}, cache read {}".format(*outcome.tokens)
        return (f"# Review {order.number}\n\n- Repository: {order.repo}\n- Commit: {order.commit}\n"
                f"- Base: {order.base or 'none'}\n- Code: {outcome.code}\n- Verdict: {outcome.verdict}\n- Cost: {cost}\n"
                f"- Tokens: {tokens}\n- Seconds: {outcome.seconds:.0f}\n\n{outcome.answer}\n")


def serve(places: Places, tools: Tools = Tools()) -> int:
    places.make_folders()
    lock = os.open(places.lock, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600)
    try:
        if not stat.S_ISREG(os.fstat(lock).st_mode):
            raise OSError("the lock is no file")
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return 0
        service = _Service(places, tools)

        def stop(_number, _frame) -> None:
            service.stopping = True

        before = {number: signal.signal(number, stop) for number in (signal.SIGTERM, signal.SIGINT)}
        try:
            try:
                service.end_children()
            except Exception as error:  # a review may still run, and never two at a time
                service._log_error("-", error)
                return 1
            try:
                service.recover()
            except Exception as error:
                service._log_error("-", error)  # without a record each order is refused by its first question
            service.work()
        finally:
            for number, handler in before.items():
                signal.signal(number, handler)
        return 0
    finally:
        os.close(lock)
