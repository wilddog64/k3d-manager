"""Durable spending record for Fable reviews."""
from __future__ import annotations

import fcntl
import json
import math
import os
import re
import secrets
import stat
import threading
from datetime import datetime
from decimal import Decimal, InvalidOperation
from pathlib import Path

from .errors import Refused as OrderRefused

DAY_LIMIT = Decimal("10.00")
RUN_LIMIT = Decimal("3.00")
MIN_RUN = Decimal("0.50")
RUN_RE = re.compile(r"^[0-9a-f]{16}$")
CODE_SET = {"complete", "refused", "no-key", "keychain-locked", "key-refused", "api-error",
            "price-limit", "time-limit", "incomplete", "wall-not-proven", "key-found", "stopped"}
_LOCK = threading.RLock()


class Refused(OrderRefused, ValueError):
    pass


class RecordUnreadable(ValueError):
    pass


def new_run() -> str:
    return secrets.token_hex(8)


def _money(value):
    if isinstance(value, bool) or value is None:
        return None
    try:
        if isinstance(value, float) and not math.isfinite(value):
            return None
        amount = Decimal(str(value))
    except (InvalidOperation, ValueError, TypeError):
        return None
    return amount if amount.is_finite() and amount >= 0 else None


class Record:
    def __init__(self, path, clock):
        self.path = Path(path)
        self.clock = clock

    def _now(self):
        value = self.clock()
        if not isinstance(value, datetime) or value.tzinfo is None or value.utcoffset() is None:
            raise ValueError("clock must return an aware datetime")
        return value

    def _read(self):
        try:
            fd = os.open(self.path, os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | os.O_NONBLOCK)
        except FileNotFoundError:
            return []
        except OSError as exc:
            raise RecordUnreadable("record cannot be opened") from exc
        try:
            if not stat.S_ISREG(os.fstat(fd).st_mode):
                raise RecordUnreadable("record is not a regular file")
            chunks = []
            while True:
                part = os.read(fd, 65536)
                if not part:
                    break
                chunks.append(part)
            raw = b"".join(chunks)
        finally:
            os.close(fd)
        if raw and not raw.endswith(b"\n"):
            raise RecordUnreadable("record has an unfinished tail")
        rows = []
        starts, ends = set(), set()
        for line in raw.splitlines():
            try:
                row = json.loads(line)
                self._validate_row(row)
                run = row["run"]
                if row["type"] == "start":
                    if run in starts:
                        raise ValueError
                    starts.add(run)
                else:
                    if run not in starts or run in ends:
                        raise ValueError
                    ends.add(run)
                rows.append(row)
            except (ValueError, KeyError, TypeError, json.JSONDecodeError) as exc:
                raise RecordUnreadable("record contains an invalid line") from exc
        return rows

    @staticmethod
    def _validate_row(row):
        if not isinstance(row, dict) or row.get("type") not in {"start", "end"}:
            raise ValueError
        if not isinstance(row.get("run"), str) or not RUN_RE.fullmatch(row["run"]):
            raise ValueError
        datetime.fromisoformat(row["time"])
        if row["type"] == "start":
            expected = {"type", "time", "run", "order", "kind", "repo", "commit", "model", "limit_usd"}
            if set(row) != expected or row["kind"] not in {"review", "check"} or _money(row["limit_usd"]) is None:
                raise ValueError
            if not all(isinstance(row[k], str) for k in ("order", "repo", "commit", "model")):
                raise ValueError
        else:
            expected = {"type", "time", "run", "code", "cost_usd", "tokens", "seconds"}
            if set(row) != expected or row["code"] not in CODE_SET:
                raise ValueError
            if _money(row["cost_usd"]) is None:
                raise ValueError
            t = row["tokens"]
            if t is not None and (not isinstance(t, list) or len(t) != 4 or
                                  any(type(x) is not int or x < 0 for x in t)):
                raise ValueError
            if type(row["seconds"]) not in (int, float) or not math.isfinite(row["seconds"]) or row["seconds"] < 0:
                raise ValueError

    def _append(self, row):
        self.path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        with _LOCK:
            try:
                fd = os.open(self.path, os.O_WRONLY | os.O_APPEND | os.O_CREAT | getattr(os, "O_NOFOLLOW", 0) |
                             os.O_NONBLOCK, 0o600)
            except OSError as exc:
                raise RecordUnreadable("record cannot be opened") from exc
            try:
                if not stat.S_ISREG(os.fstat(fd).st_mode):
                    raise RecordUnreadable("record is not a regular file")
                os.fchmod(fd, 0o600)
                fcntl.flock(fd, fcntl.LOCK_EX)
                payload = (json.dumps(row, separators=(",", ":"), ensure_ascii=False, allow_nan=False) + "\n").encode()
                if os.write(fd, payload) != len(payload):
                    raise OSError("short record write")
                os.fsync(fd)
            finally:
                os.close(fd)

    def start(self, run, order, kind, repo, commit, model, limit_usd):
        if not isinstance(run, str) or not RUN_RE.fullmatch(run):
            raise ValueError("invalid run")
        limit = _money(limit_usd)
        if kind not in {"review", "check"} or limit is None:
            raise ValueError("invalid run start")
        with _LOCK:
            rows = self._read()
            if any(x["run"] == run for x in rows):
                raise RecordUnreadable("run already recorded")
            row = {"type": "start", "time": self._now().isoformat(), "run": run, "order": str(order),
                   "kind": kind, "repo": str(repo), "commit": str(commit), "model": str(model),
                   "limit_usd": str(limit)}
            self._append(row)

    def end(self, run, code, cost_usd, tokens, seconds):
        with _LOCK:
            rows = self._read()
            starts = {x["run"]: x for x in rows if x["type"] == "start"}
            if run not in starts or any(x["type"] == "end" and x["run"] == run for x in rows):
                raise RecordUnreadable("end has no unique start")
            if code not in CODE_SET:
                raise ValueError("invalid end code")
            cost = _money(cost_usd) if isinstance(cost_usd, (int, float, Decimal)) else None
            if cost is None:
                cost = _money(starts[run]["limit_usd"])
            if tokens is not None and (not isinstance(tokens, (tuple, list)) or len(tokens) != 4 or
                                       any(type(x) is not int or x < 0 for x in tokens)):
                tokens = None
            try:
                secs = float(seconds)
            except (TypeError, ValueError):
                secs = 0.0
            if not math.isfinite(secs) or secs < 0:
                secs = 0.0
            row = {"type": "end", "time": self._now().isoformat(), "run": run, "code": code,
                   "cost_usd": str(cost), "tokens": list(tokens) if tokens is not None else None, "seconds": secs}
            self._append(row)

    def _spent(self, rows, day):
        starts = {x["run"]: x for x in rows if x["type"] == "start"}
        ends = {x["run"]: x for x in rows if x["type"] == "end"}
        total = Decimal("0")
        zone = self._now().tzinfo
        for run, start in starts.items():
            began = datetime.fromisoformat(start["time"])
            # The day of the run in its own zone or in the present one: a new time zone gives no second budget.
            if day in (began.date(), began.astimezone(zone).date()):
                total += _money(ends[run]["cost_usd"] if run in ends else start["limit_usd"])
        return total

    def spent_today(self):
        return self._spent(self._read(), self._now().date())

    def left_today(self):
        return max(Decimal("0"), DAY_LIMIT - self.spent_today())

    def allowed(self, order_limit):
        left = self.left_today()
        if left < MIN_RUN:
            raise Refused("price limit of the day")
        limit = _money(order_limit)
        if limit is None:
            raise Refused("invalid order limit")
        return float(min(RUN_LIMIT, limit, left))

    def open_runs(self):
        rows = self._read()
        ended = {x["run"] for x in rows if x["type"] == "end"}
        return [x["run"] for x in rows if x["type"] == "start" and x["run"] not in ended]

    def code_of(self, order):
        rows = self._read()
        starts = {row["run"]: row for row in rows if row["type"] == "start" and
                  row["kind"] == "review" and row["order"] == str(order)}
        for row in reversed(rows):
            if row["type"] == "end" and row["run"] in starts:
                return row["code"]
        return None

    def close_stopped(self, run):
        rows = self._read()
        start = next((x for x in rows if x["type"] == "start" and x["run"] == run), None)
        if start is None:
            raise RecordUnreadable("run has no start")
        self.end(run, "stopped", start["limit_usd"], None, 0)

    def repair_tail(self):
        try:
            fd = os.open(self.path, os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | os.O_NONBLOCK)
        except FileNotFoundError:
            return
        except OSError as exc:
            raise RecordUnreadable("record cannot be opened") from exc
        try:
            if not stat.S_ISREG(os.fstat(fd).st_mode):
                raise RecordUnreadable("record is not a regular file")
            raw = b""
            while True:
                b = os.read(fd, 65536)
                if not b:
                    break
                raw += b
        finally:
            os.close(fd)
        if not raw or raw.endswith(b"\n"):
            self._read()
            return
        boundary = raw.rfind(b"\n") + 1
        prefix = raw[:boundary]
        # Validate all complete lines before making any change.
        self._read_prefix(prefix)
        run = new_run()
        now = self._now().isoformat()
        rows = [
            {"type": "start", "time": now, "run": run, "order": "recovered", "kind": "check",
             "repo": "", "commit": "", "model": "", "limit_usd": "3.00"},
            {"type": "end", "time": now, "run": run, "code": "stopped", "cost_usd": "3.00",
             "tokens": None, "seconds": 0.0},
        ]
        data = prefix + b"".join((json.dumps(x, separators=(",", ":")) + "\n").encode() for x in rows)
        self._replace(data)

    def _read_prefix(self, raw):
        tmp = []
        for line in raw.splitlines():
            try:
                row = json.loads(line)
                self._validate_row(row)
                if row["type"] == "end" and not any(x.get("run") == row["run"] and x.get("type") == "start" for x in tmp):
                    raise ValueError
                if any(x.get("run") == row["run"] and x["type"] == row["type"] for x in tmp):
                    raise ValueError
                tmp.append(row)
            except Exception as exc:
                raise RecordUnreadable("record contains an invalid line") from exc

    def _replace(self, data):
        self.path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        temp = self.path.with_name("." + self.path.name + "." + secrets.token_hex(8))
        try:
            fd = os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0), 0o600)
        except OSError as exc:
            raise RecordUnreadable("record cannot be repaired") from exc
        try:
            try:
                os.fchmod(fd, 0o600)
                if os.write(fd, data) != len(data):
                    raise OSError("short record repair")
                os.fsync(fd)
            finally:
                os.close(fd)
            os.replace(temp, self.path)
            dir_fd = os.open(self.path.parent, os.O_RDONLY)
            try:
                os.fsync(dir_fd)
            finally:
                os.close(dir_fd)
        finally:
            try:
                os.unlink(temp)
            except FileNotFoundError:
                pass
